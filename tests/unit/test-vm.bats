#!/usr/bin/env bats
# tests/test-vm.sh: its preconditions, early exits and cleanup. A stub tart
# answers `tart list` from a file and rejects every other subcommand, so
# nothing can boot; one test swaps in a stub that pretends to.

load helper

setup() {
  scratch_home
  STUB_BIN=$BATS_TEST_TMPDIR/bin
  mkdir -p "$STUB_BIN"
  cat > "$STUB_BIN/tart" <<'EOF'
#!/bin/sh
case "$1" in
  list) cat "$TART_LIST" ;;
  *) echo "stub tart: unexpected $*" >&2; exit 99 ;;
esac
EOF
  chmod +x "$STUB_BIN/tart"
  TART_LIST=$BATS_TEST_TMPDIR/tart-list
  IMAGE=ghcr.io/cirruslabs/macos-sequoia-base:latest
  printf 'Source Name Disk Size State\n' > "$TART_LIST"
}

run_test_vm() {
  run env -i HOME="$HOME_DIR" PATH="$STUB_BIN:$SAFE_PATH" TART_LIST="$TART_LIST" "$@" \
    /bin/bash "$REPO/tests/test-vm.sh"
}

@test "stops when tart is not installed" {
  run env -i HOME="$HOME_DIR" PATH="$SAFE_PATH" /bin/bash "$REPO/tests/test-vm.sh"
  [ "$status" -eq 1 ]
  [[ "$output" == *"FAILED: tart not found"* ]]
}

@test "stops when the image has not been pulled and says how to pull it" {
  run_test_vm
  [ "$status" -eq 1 ]
  [[ "$output" == *"FAILED: image not pulled; run: tart pull $IMAGE"* ]]
}

@test "stops when a VM of the same name already exists" {
  printf 'OCI %s 50 20 stopped\nlocal rolfe-test 50 20 stopped\n' "$IMAGE" >> "$TART_LIST"
  run_test_vm
  [ "$status" -eq 1 ]
  [[ "$output" == *"FAILED: a VM named rolfe-test already exists"* ]]
}

@test "a VM whose name merely contains the test name does not count" {
  printf 'OCI %s 50 20 stopped\nlocal rolfe-test-old 50 20 stopped\n' "$IMAGE" >> "$TART_LIST"
  run_test_vm
  # Preconditions pass, so the script reaches tart clone, which the stub refuses.
  [ "$status" -eq 99 ]
  [[ "$output" != *"already exists"* ]]
  [[ "$output" == *"==> clone and boot"* ]]
  [[ "$output" == *"stub tart: unexpected clone $IMAGE rolfe-test"* ]]
}

@test "VM_NAME and TART_IMAGE are honoured in the preconditions" {
  printf 'OCI other:latest 50 20 stopped\nlocal mine 50 20 stopped\n' >> "$TART_LIST"
  run_test_vm TART_IMAGE=other:latest VM_NAME=mine
  [ "$status" -eq 1 ]
  [[ "$output" == *"FAILED: a VM named mine already exists"* ]]
}

@test "TEST_DOTFILES=local needs a dotfiles clone" {
  printf 'OCI %s 50 20 stopped\n' "$IMAGE" >> "$TART_LIST"
  run_test_vm TEST_DOTFILES=local DOTFILES_DIR="$HOME_DIR/rolfed_dotfiles"
  [ "$status" -eq 1 ]
  [[ "$output" == *"FAILED: TEST_DOTFILES=local but $HOME_DIR/rolfed_dotfiles is not a clone"* ]]
}

@test "KEEP_VM=1 does not claim a VM was kept when none was created, and leaves nothing behind" {
  printf 'OCI %s 50 20 stopped\n' "$IMAGE" >> "$TART_LIST"
  mkdir "$BATS_TEST_TMPDIR/tmp"
  run_test_vm KEEP_VM=1 TMPDIR="$BATS_TEST_TMPDIR/tmp"
  [ "$status" -eq 99 ]
  [[ "$output" != *"kept"* ]]
  [ -z "$(ls -A "$BATS_TEST_TMPDIR/tmp")" ]
}

@test "a run that stops before collecting anything leaves no results directory" {
  printf 'OCI %s 50 20 stopped\n' "$IMAGE" >> "$TART_LIST"
  run_test_vm
  [ "$status" -eq 99 ]
  [ -z "$(ls -A "$HOME_DIR/Library/Logs/rolfed-bootstrap-vm" 2>/dev/null)" ]
}

@test "RESULTS_DIR moves the results out of the home directory" {
  printf 'OCI %s 50 20 stopped\n' "$IMAGE" >> "$TART_LIST"
  run_test_vm RESULTS_DIR="$BATS_TEST_TMPDIR/results"
  [ "$status" -eq 99 ]
  [[ "$output" == *"results $BATS_TEST_TMPDIR/results/"* ]]
  [ -d "$BATS_TEST_TMPDIR/results" ]
  [ -z "$(ls -A "$BATS_TEST_TMPDIR/results")" ]
  [ ! -d "$HOME_DIR/Library" ]
}

# Polls a condition at 0.1 s for up to 20 s.
wait_for() {
  local tries=0
  until "$@" 2>/dev/null; do
    [ "$((tries += 1))" -lt 200 ] || return 1
    sleep 0.1
  done
}

gone() { ! kill -0 "$1" 2>/dev/null; }

# Ends the script when a test gives up on it and shows what it printed.
give_up() {
  kill -KILL "$1" 2>/dev/null || true
  cat "$BATS_TEST_TMPDIR/out"
}

# The stub's fake VM outlives a failed test unless something ends it.
teardown() {
  if [ -n "${TART_STATE:-}" ] && [ -f "$TART_STATE/run.pid" ]; then
    kill -KILL "$(cat "$TART_STATE/run.pid")" 2>/dev/null || true
  fi
}

# A tart that gets as far as booting: clone succeeds, run blocks like a
# running VM, ip never answers, and stop and delete are recorded. stop
# ends run, as the real one does, or cleanup's wait on it would hang.
install_booting_tart() {
  cat > "$STUB_BIN/tart" <<'EOF'
#!/bin/sh
case "$1" in
  list) cat "$TART_LIST" ;;
  clone) exit 0 ;;
  run) echo $$ > "$TART_STATE/run.pid"; exec sleep 600 ;;
  ip) exit 1 ;;
  stop) echo "stop $2" >> "$TART_STATE/calls"; kill "$(cat "$TART_STATE/run.pid")" 2>/dev/null; exit 0 ;;
  delete) echo "delete $2" >> "$TART_STATE/calls" ;;
  *) echo "stub tart: unexpected $*" >&2; exit 99 ;;
esac
EOF
}

@test "TERM during the boot wait stops and deletes the VM, keeps its console log and exits non-zero" {
  printf 'OCI %s 50 20 stopped\n' "$IMAGE" >> "$TART_LIST"
  install_booting_tart
  TART_STATE=$BATS_TEST_TMPDIR/state
  mkdir "$TART_STATE" "$BATS_TEST_TMPDIR/tmp"
  # fd 3 is how bats collects output and it waits for every holder of
  # it to exit, so the script must not inherit it: an orphaned sleep
  # would stall the suite.
  env -i HOME="$HOME_DIR" PATH="$STUB_BIN:$SAFE_PATH" TART_LIST="$TART_LIST" TART_STATE="$TART_STATE" \
    TMPDIR="$BATS_TEST_TMPDIR/tmp" RESULTS_DIR="$BATS_TEST_TMPDIR/results" \
    /bin/bash "$REPO/tests/test-vm.sh" > "$BATS_TEST_TMPDIR/out" 2>&1 3>&- &
  local pid=$!
  # run.pid appears once the stub's tart run is up; the script records
  # RUN_PID right after starting it, so a short pause covers that gap.
  wait_for test -f "$TART_STATE/run.pid" || { give_up "$pid"; return 1; }
  sleep 0.5
  kill -TERM "$pid"
  # A cleanup that forgot tart stop would wait on the fake VM for ten
  # minutes; a deadline turns that into a failure with the output shown.
  wait_for gone "$pid" || { give_up "$pid"; return 1; }
  local status=0
  wait "$pid" || status=$?
  [ "$status" -ne 0 ]
  [ "$(cat "$TART_STATE/calls")" = $'stop rolfe-test\ndelete rolfe-test' ]
  ls "$BATS_TEST_TMPDIR"/results/*/tart-run.log >/dev/null
  [ -z "$(ls -A "$BATS_TEST_TMPDIR/tmp")" ]
  [[ "$(cat "$BATS_TEST_TMPDIR/out")" != *"kept"* ]]
}
