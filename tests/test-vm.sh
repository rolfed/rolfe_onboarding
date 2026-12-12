#!/bin/bash
# Clean-machine test: runs the bootstrap twice in a fresh Tart VM and asserts
# that the second run changed nothing. Design: docs/BOOTSTRAP.md section 7.2.
#
# Needs: tart (brew install openai/tools/tart), the image already pulled,
# rsync and ssh. Deletes only the VM it created, by name, unless KEEP_VM=1.
set -euo pipefail

TART_IMAGE=${TART_IMAGE:-ghcr.io/cirruslabs/macos-sequoia-base:latest}
VM_NAME=${VM_NAME:-rolfe-test}
KEEP_VM=${KEEP_VM:-0}
TEST_DOTFILES=${TEST_DOTFILES:-github}   # or "local": rsync ~/rolfed_dotfiles in
SKIP_PHASES=${SKIP_PHASES:-secrets,repos}
BOOTSTRAP_ARGS=${BOOTSTRAP_ARGS:-}       # extra flags for both runs, e.g. "--only stow"
BOOT_TIMEOUT=${BOOT_TIMEOUT:-600}
RESULTS_DIR=${RESULTS_DIR:-$HOME/Library/Logs/rolfed-bootstrap-vm}   # one <ts>/ per run under it
DOTFILES_DIR=${DOTFILES_DIR:-$HOME/rolfed_dotfiles}

VM_USER="admin"
VM_PASSWORD="admin"
REPO=$(cd "$(dirname "$0")/.." && pwd)
STAMP=$(date '+%Y%m%dT%H%M%S')
RESULTS=$RESULTS_DIR/$STAMP
WORKDIR=""
VM_CREATED=0
RUN_PID=""
VM_IP=""
STEP_START=$(date +%s)

say()  { printf '==> %s\n' "$*"; }
fail() { printf 'FAILED: %s\n' "$*" >&2; exit 1; }

elapsed() {
  local now
  now=$(date +%s)
  printf '    (%ds)\n' "$((now - STEP_START))"
  STEP_START=$now
}

cleanup() {
  local rc=$?
  if [[ -n "$RUN_PID" ]]; then
    tart stop "$VM_NAME" >/dev/null 2>&1 || true
    wait "$RUN_PID" 2>/dev/null || true
  fi
  if [[ "$KEEP_VM" == 1 && $VM_CREATED -eq 1 ]]; then
    printf 'VM %s kept. Start it with: tart run --no-graphics %s &\n' "$VM_NAME" "$VM_NAME"
    # The $(tart ip ...) is meant literally: it is the command the user pastes.
    # shellcheck disable=SC2016
    printf 'Then: ssh -i %s/key -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null %s@$(tart ip %s)\n' \
      "$WORKDIR" "$VM_USER" "$VM_NAME"
  else
    if [[ $VM_CREATED -eq 1 ]]; then
      tart delete "$VM_NAME" >/dev/null 2>&1 || true
    fi
    [[ -n "$WORKDIR" ]] && rm -rf "$WORKDIR"
  fi
  # A run that stopped before anything was collected leaves no results.
  # rmdir fails on a populated directory, and that failure must not
  # become the script's exit status under set -e.
  rmdir "$RESULTS" 2>/dev/null || true
  exit "$rc"
}

ssh_opts() {
  printf '%s ' -i "$WORKDIR/key" -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null \
    -o LogLevel=ERROR -o BatchMode=yes -o ConnectTimeout=10
}

vm_ssh() {
  # Arguments are the remote command and expand here on purpose.
  # shellcheck disable=SC2046,SC2029
  ssh $(ssh_opts) "$VM_USER@$VM_IP" "$@"
}

vm_rsync() {
  rsync -a --delete -e "ssh $(ssh_opts)" "$@"
}

say "preconditions"
for tool in tart rsync ssh ssh-keygen; do
  command -v "$tool" >/dev/null 2>&1 || fail "$tool not found"
done
listing=$(tart list 2>/dev/null)
grep -Fq "$TART_IMAGE" <<<"$listing" \
  || fail "image not pulled; run: tart pull $TART_IMAGE"
if grep -qx "$VM_NAME" < <(awk '$1 == "local" { print $2 }' <<<"$listing"); then
  fail "a VM named $VM_NAME already exists; tart delete it or set VM_NAME"
fi
[[ -f "$REPO/bootstrap.sh" ]] || fail "no bootstrap.sh under $REPO"
if [[ "$TEST_DOTFILES" == local ]]; then
  [[ -e "$DOTFILES_DIR/.git" ]] || fail "TEST_DOTFILES=local but $DOTFILES_DIR is not a clone"
fi
mkdir -p "$RESULTS"
# macOS mktemp honours TMPDIR only when given a template.
WORKDIR=$(mktemp -d "${TMPDIR:-/tmp}/rolfe-test.XXXXXX")
trap cleanup EXIT
ssh-keygen -q -t ed25519 -N '' -f "$WORKDIR/key"
printf '#!/bin/sh\nprintf "%%s\\n" "%s"\n' "$VM_PASSWORD" > "$WORKDIR/askpass"
chmod 700 "$WORKDIR/askpass"
printf 'image %s, vm %s, results %s\n' "$TART_IMAGE" "$VM_NAME" "$RESULTS"
elapsed

say "clone and boot"
tart clone "$TART_IMAGE" "$VM_NAME"
VM_CREATED=1
tart run --no-graphics "$VM_NAME" >"$RESULTS/tart-run.log" 2>&1 &
RUN_PID=$!
deadline=$(( $(date +%s) + BOOT_TIMEOUT ))
until VM_IP=$(tart ip "$VM_NAME" 2>/dev/null) && [[ -n "$VM_IP" ]]; do
  [[ $(date +%s) -lt $deadline ]] || fail "no IP after ${BOOT_TIMEOUT}s; see $RESULTS/tart-run.log"
  kill -0 "$RUN_PID" 2>/dev/null || fail "tart run exited; see $RESULTS/tart-run.log"
  sleep 5
done
printf 'vm ip %s\n' "$VM_IP"
elapsed

say "push ssh key (password login once, via SSH_ASKPASS)"
# ssh exits 255 both while sshd is still coming up and when the password
# is refused, so stderr is kept to tell a refusal from a VM that is not
# ready yet; only the latter is worth waiting for.
until err=$(SSH_ASKPASS="$WORKDIR/askpass" SSH_ASKPASS_REQUIRE=force DISPLAY=: \
      ssh -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o LogLevel=ERROR \
          -o ConnectTimeout=10 -o PreferredAuthentications=password -o PubkeyAuthentication=no \
          "$VM_USER@$VM_IP" \
          'mkdir -p .ssh && chmod 700 .ssh && cat >> .ssh/authorized_keys && chmod 600 .ssh/authorized_keys' \
          < "$WORKDIR/key.pub" 2>&1); do
  # sshd's refusal names the methods it tried, "Permission denied
  # (publickey,password,...)"; a remote command failing on a file
  # permission says "Permission denied" without the parenthesis.
  case $err in
    *"Permission denied ("*) fail "password login as $VM_USER was refused by $TART_IMAGE; this test expects the Cirrus images' admin/admin" ;;
  esac
  [[ $(date +%s) -lt $deadline ]] || fail "ssh not reachable after ${BOOT_TIMEOUT}s: $err"
  kill -0 "$RUN_PID" 2>/dev/null || fail "tart run exited; see $RESULTS/tart-run.log"
  sleep 5
done
vm_ssh true || fail "key login failed"
vm_ssh 'sudo -n true' \
  || fail "passwordless sudo is not available for $VM_USER in $TART_IMAGE; non-interactive preflight needs it"
printf 'guest: %s\n' "$(vm_ssh 'sw_vers -productVersion; uname -m' | tr '\n' ' ')"
elapsed

say "copy the working tree in"
vm_ssh 'mkdir -p repos'
vm_rsync "$REPO/" "$VM_USER@$VM_IP:repos/rolfe_onboarding/"
if [[ "$TEST_DOTFILES" == local ]]; then
  vm_rsync "$DOTFILES_DIR/" "$VM_USER@$VM_IP:rolfed_dotfiles/"
fi
# Uncommitted changes make phase 3 warn on every run, and a warn line
# fails the idempotency assertion. The VM copy is a throwaway, so the
# working tree is committed there; the log then names a hash that is
# exactly what ran, which exists only in the VM. The host tree is never
# touched. The script expands on the guest, so its $1 and $(...) are
# meant to stay literal here.
# shellcheck disable=SC2016
snapshot='cd "$1" && if [ -n "$(git status --porcelain)" ]; then
  git -c user.name=test-vm -c user.email=test-vm@example.invalid add -A &&
  git -c user.name=test-vm -c user.email=test-vm@example.invalid commit -q -m "working tree under test" &&
  echo "committed the uncommitted changes in the VM copy of $1 as $(git rev-parse --short HEAD)"; fi'
vm_ssh "sh -c '$snapshot' snapshot repos/rolfe_onboarding"
if [[ "$TEST_DOTFILES" == local ]]; then
  vm_ssh "sh -c '$snapshot' snapshot rolfed_dotfiles"
fi
elapsed

remote_cmd="cd repos/rolfe_onboarding && ${DOTFILES_REF:+DOTFILES_REF=$DOTFILES_REF }BOOTSTRAP_NONINTERACTIVE=1 ./bootstrap.sh --skip $SKIP_PHASES $BOOTSTRAP_ARGS"
run_rc=()
run_log=()
for run in 1 2; do
  say "bootstrap run $run"
  rc=0
  vm_ssh "$remote_cmd" 2>&1 | tee "$RESULTS/run$run.out" || rc=$?
  run_rc[run]=$rc
  # Each run names its own log, which is surer than sorting file names.
  run_log[run]=$(sed -n 's/^bootstrap started .*, log //p' "$RESULTS/run$run.out" | tail -1)
  printf 'run %d exit %d\n' "$run" "$rc"
  elapsed
done

say "collect logs"
# The guest's logs go in their own directory so the VM console log and
# the run transcripts next to it survive rsync's --delete.
if vm_ssh 'test -d Library/Logs/rolfed-bootstrap'; then
  vm_rsync "$VM_USER@$VM_IP:Library/Logs/rolfed-bootstrap/" "$RESULTS/bootstrap/"
else
  echo "the guest has no bootstrap log directory"
fi
logs=()
while IFS= read -r f; do logs+=("$f"); done < <(find "$RESULTS/bootstrap" -maxdepth 1 -name '*.log' 2>/dev/null | sort)
printf 'logs: %s\n' "${logs[*]:-none}"
elapsed

[[ ${run_rc[1]} -eq 0 ]] || fail "run 1 exited ${run_rc[1]}; see $RESULTS"
[[ ${run_rc[2]} -eq 0 ]] || fail "run 2 exited ${run_rc[2]}; see $RESULTS"
[[ ${#logs[@]} -eq 2 ]] || fail "expected two logs in the VM, found ${#logs[@]}; see $RESULTS"
[[ -n "${run_log[2]}" ]] || fail "run 2 did not name its log; see $RESULTS/run2.out"
log2=$RESULTS/bootstrap/$(basename "${run_log[2]}")
[[ -f "$log2" ]] || fail "run 2's log $log2 was not collected; see $RESULTS"

say "assert run 2 changed nothing"
"$REPO/tests/assert-idempotent.sh" "$log2"
printf 'pass: results in %s\n' "$RESULTS"
