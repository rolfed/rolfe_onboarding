#!/usr/bin/env bats
# tests/test-vm.sh: only its preconditions. A stub tart answers `tart list`
# from a file and rejects every other subcommand, so nothing can boot.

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
