#!/bin/bash
# Sets up a Mac in ordered, idempotent phases. Design: docs/BOOTSTRAP.md.
#
# Runs under /bin/bash 3.2 because a fresh Mac has nothing newer: no
# associative arrays, no mapfile, and "${arr[@]}" on an empty array is an
# unbound-variable error under set -u.
set -euo pipefail
set -o errtrace

DOTFILES_DIR=${DOTFILES_DIR:-$HOME/rolfed_dotfiles}
DOTFILES_REF=${DOTFILES_REF:-main}
# Read by tests/check.sh with sed and by the stow phase; keep it on one line.
# shellcheck disable=SC2034
PACKAGES="nvim wezterm tmux zsh scripts starship hammerspoon obsidian tmuxinator ghostty ssh"

ONBOARDING_RAW=https://raw.githubusercontent.com/rolfed/rolfe_onboarding/main/bootstrap.sh
ONBOARDING_DIR=${ONBOARDING_DIR:-$HOME/repos/rolfe_onboarding}
LOG_DIR=$HOME/Library/Logs/rolfed-bootstrap
BREW=/opt/homebrew/bin/brew

PHASES=(preflight homebrew repo brew stow shell secrets repos editor macos finish)

NONINTERACTIVE=${BOOTSTRAP_NONINTERACTIVE:-0}
ONLY=""
FROM=""
SKIP=""
CURRENT_PHASE=""
SUDO_KEEPALIVE_PID=""

ok()    { printf 'ok: %s\n' "$*"; }
do_()   { printf 'do: %s\n' "$*"; }
skip()  { printf 'skip: %s\n' "$*"; }
warn()  { printf 'warn: %s\n' "$*"; }

usage() {
  cat <<EOF
Usage: bootstrap.sh [--only <phase>] [--from <phase>] [--skip <a,b>]

Phases, in order: ${PHASES[*]}

  --only <phase>   run one phase
  --from <phase>   start at a phase and run the rest
  --skip <a,b>     skip the named phases
  --help           this text

Environment:
  BOOTSTRAP_NONINTERACTIVE=1   never read stdin; sudo must already work
  DOTFILES_DIR, DOTFILES_REF   where the dotfiles are and which ref to clone
EOF
}

# The exact command that resumes this run from the current phase. The curl
# form passes the literal name "bootstrap" as $0, which is never a file here.
rerun_hint() {
  local cmd env=""
  [[ "$NONINTERACTIVE" == 1 ]] && env="BOOTSTRAP_NONINTERACTIVE=1 "
  if [[ "$0" != bootstrap && -f "$0" ]]; then
    cmd=$0
    [[ "$cmd" == */* ]] || cmd=./$cmd
  else
    # The $(curl ...) is meant literally: it is the command the user pastes.
    # shellcheck disable=SC2016
    cmd=$(printf 'bash -c "$(curl -fsSL %s)" bootstrap' "$ONBOARDING_RAW")
  fi
  printf '%s%s --from %s' "$env" "$cmd" "$CURRENT_PHASE"
  [[ -n "$SKIP" ]] && printf ' --skip %s' "$SKIP"
  return 0
}

# Expected failures: one line, then stop. Unexpected ones go through on_err.
fail() {
  printf 'FAILED: %s; rerun: %s\n' "$*" "$(rerun_hint)"
  printf 'log: %s\n' "$LOG"
  exit 1
}

# bash 3.2 reports a wrong $LINENO inside an ERR trap, so only the command is named.
on_err() {
  local cmd=$1
  printf "FAILED: '%s' exited non-zero in phase %s; rerun: %s\n" "$cmd" "$CURRENT_PHASE" "$(rerun_hint)"
  printf 'log: %s\n' "$LOG"
  exit 1
}

# Called explicitly at the end of main as well as from the EXIT trap: bash 3.2
# skips the EXIT trap when a function inside a pipeline returns normally.
on_exit() {
  if [[ -n "${SUDO_KEEPALIVE_PID:-}" ]]; then
    kill "$SUDO_KEEPALIVE_PID" 2>/dev/null || true
    SUDO_KEEPALIVE_PID=""
  fi
}

is_phase() {
  local p
  for p in "${PHASES[@]}"; do
    [[ "$p" == "$1" ]] && return 0
  done
  return 1
}

is_skipped() {
  case ",$SKIP," in
    *",$1,"*) return 0 ;;
    *) return 1 ;;
  esac
}

parse_args() {
  while (($#)); do
    case $1 in
      --only|--from|--skip)
        [[ $# -ge 2 ]] || { printf '%s needs a value\n' "$1" >&2; exit 2; }
        case $1 in
          --only) ONLY=$2 ;;
          --from) FROM=$2 ;;
          --skip) SKIP=$2 ;;
        esac
        shift 2 ;;
      --help|-h) usage; exit 0 ;;
      *) usage >&2; printf '\nunknown argument: %s\n' "$1" >&2; exit 2 ;;
    esac
  done
  local p
  for p in $ONLY $FROM ${SKIP//,/ }; do
    is_phase "$p" || { printf 'unknown phase: %s\n' "$p" >&2; exit 2; }
  done
  if [[ -n "$ONLY" && -n "$FROM" ]]; then
    printf -- '--only and --from cannot be combined\n' >&2
    exit 2
  fi
}

phase_preflight() {
  [[ "$(uname -s)" == Darwin ]] || fail "this is for macOS, not $(uname -s)"
  ok "macOS $(sw_vers -productVersion)"

  [[ "$(uname -m)" == arm64 ]] || fail "Apple Silicon only; this is $(uname -m)"
  ok "arm64"

  [[ $EUID -ne 0 ]] || fail "run as your own user, not root"
  ok "not root"

  local user
  user=$(id -un)
  dseditgroup -o checkmember -m "$user" admin >/dev/null 2>&1 || fail "$user is not an admin"
  ok "$user is an admin"

  if [[ "$NONINTERACTIVE" == 1 ]]; then
    sudo -n true 2>/dev/null || fail "non-interactive mode needs passwordless sudo (sudo -n true)"
    ok "sudo works without a password"
  else
    sudo -v || fail "sudo"
    ok "sudo cached"
  fi
  # Refresh the sudo timestamp for the rest of the run. The subshell drops the
  # ERR trap so a lost ticket ends the loop quietly instead of printing FAILED.
  # Its stdio goes to /dev/null so it never holds the log pipe open, and the
  # PID is exported so a re-exec'd script (phase 3) can still stop it.
  (
    trap - ERR
    while kill -0 "$$" 2>/dev/null; do
      sudo -n true 2>/dev/null || exit
      sleep 50
    done
  ) </dev/null >/dev/null 2>&1 &
  SUDO_KEEPALIVE_PID=$!
  export SUDO_KEEPALIVE_PID
}

phase_homebrew() {
  if [[ -x "$BREW" ]]; then
    ok "Homebrew at $BREW"
  else
    do_ "install Homebrew (also installs the Xcode command line tools)"
    local installer
    installer=$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh) \
      || fail "could not download the Homebrew installer; is the network up?"
    NONINTERACTIVE=1 /bin/bash -c "$installer"
    [[ -x "$BREW" ]] || fail "Homebrew installer finished but $BREW is missing"
  fi
  eval "$("$BREW" shellenv)"
  ok "brew $(brew --version | head -1 | awk '{print $2}') on PATH for this run"

  local clt
  if clt=$(xcode-select -p 2>/dev/null); then
    ok "developer tools at $clt"
  else
    warn "xcode-select -p found no developer tools; run xcode-select --install"
  fi
}

phase_repo()    { skip "repo (not implemented yet)"; }
phase_brew()    { skip "brew (not implemented yet)"; }
phase_stow()    { skip "stow (not implemented yet)"; }
phase_shell()   { skip "shell (not implemented yet)"; }
phase_secrets() { skip "secrets (not implemented yet)"; }
phase_repos()   { skip "repos (not implemented yet)"; }
phase_editor()  { skip "editor (not implemented yet)"; }
phase_macos()   { skip "macos (not implemented yet)"; }
phase_finish()  { skip "finish (not implemented yet)"; }

run_phases() {
  local total=${#PHASES[@]} n=0 started=0 name
  [[ -z "$FROM" ]] && started=1
  for name in "${PHASES[@]}"; do
    n=$((n + 1))
    [[ "$name" == "$FROM" ]] && started=1
    if [[ -n "$ONLY" && "$name" != "$ONLY" ]]; then continue; fi
    if [[ -z "$ONLY" && $started -eq 0 ]]; then continue; fi
    CURRENT_PHASE=$name
    printf '==> [%d/%d] %s\n' "$n" "$total" "$name"
    if is_skipped "$name"; then
      skip "$name (--skip)"
      continue
    fi
    "phase_$name"
    echo "done"
  done
  CURRENT_PHASE=""
}

main() {
  trap 'on_err "$BASH_COMMAND"' ERR
  trap on_exit EXIT
  printf 'bootstrap started %s, log %s\n' "$(date '+%Y-%m-%d %H:%M:%S')" "$LOG"
  run_phases
  on_exit
  printf 'bootstrap finished, log %s\n' "$LOG"
}

# Arguments are parsed before the log exists so --help and bad flags leave
# nothing behind. One log per run: a re-exec from phase 3 inherits LOG and
# the tee, so it must not wrap itself a second time.
parse_args "$@"
if [[ "${BOOTSTRAP_REEXEC:-0}" == 1 ]]; then
  : "${LOG:?BOOTSTRAP_REEXEC=1 is set by phase 3 and needs LOG in the environment}"
  main
else
  mkdir -p "$LOG_DIR"
  LOG=$LOG_DIR/$(date '+%Y%m%dT%H%M%S').log
  export LOG
  main 2>&1 | tee -a "$LOG"
fi
