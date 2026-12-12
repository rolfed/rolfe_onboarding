# shellcheck shell=bash
# Loaded by every file in this directory with `load helper`.
#
# The scripts under test are written for /bin/bash 3.2 (see bootstrap.sh),
# while bats itself runs under whatever bash is first on PATH. Every test
# therefore runs the script as a separate process so the shebang picks
# the interpreter, and never sources it into the bats shell.
#
# bootstrap.sh is always started with `env -i` and a scratch HOME, so a
# test cannot read the caller's DOTFILES_DIR (the Makefile exports it),
# LOG or BOOTSTRAP_REEXEC, and cannot write under the real home directory.

REPO=$(cd "$(dirname "$BATS_TEST_FILENAME")/../.." && pwd)
export REPO
# Fixture repositories are built with plain git commands in the bats
# shell; an exported GIT_DIR would send their commits elsewhere.
unset GIT_DIR GIT_WORK_TREE
SAFE_PATH=/usr/bin:/bin:/usr/sbin:/sbin

# Creates the scratch HOME for one test. Call it from setup().
scratch_home() {
  HOME_DIR=$BATS_TEST_TMPDIR/home
  [[ "$HOME_DIR" != "$HOME" && "$HOME_DIR" != "$HOME"/* ]] \
    || { echo "scratch HOME $HOME_DIR is inside the real home" >&2; return 1; }
  mkdir -p "$HOME_DIR"
}

# Runs bootstrap.sh as the user would. The form is "file", which runs the
# script by path, or "curl", which feeds its text to bash -c with $0 set
# to the word bootstrap, exactly as the one-liner does. Leading VAR=value
# words go into the environment; everything after is passed as arguments.
run_bootstrap() {
  local form=$1
  shift
  local -a envs=()
  while [[ $# -gt 0 && $1 == *=* ]]; do
    envs+=("$1")
    shift
  done
  case $form in
    file) env -i HOME="$HOME_DIR" PATH="$SAFE_PATH" ${envs[@]+"${envs[@]}"} \
            /bin/bash "$REPO/bootstrap.sh" "$@" ;;
    curl) env -i HOME="$HOME_DIR" PATH="$SAFE_PATH" ${envs[@]+"${envs[@]}"} \
            /bin/bash -c "$(cat "$REPO/bootstrap.sh")" bootstrap "$@" ;;
    *)    echo "run_bootstrap: unknown form $form" >&2; return 1 ;;
  esac
}

# Sources bootstrap.sh under /bin/bash 3.2 with $0 set to the first word,
# then runs the remaining words as a command. $0 matters because
# rerun_hint and script_clone_dir branch on it. Leading VAR=value words
# go into the environment. LOG is set because fail() prints it.
#   bootstrap_fn ./bootstrap.sh -- rerun_hint
#   bootstrap_fn bootstrap SKIP=a -- eval 'CURRENT_PHASE=stow; rerun_hint'
bootstrap_fn() {
  local argv0=$1
  shift
  local -a envs=()
  while [[ $# -gt 0 && $1 != -- ]]; do
    envs+=("$1")
    shift
  done
  shift
  env -i HOME="$HOME_DIR" PATH="$SAFE_PATH" LOG=/dev/null BOOTSTRAP_FILE="$REPO/bootstrap.sh" \
      ${envs[@]+"${envs[@]}"} \
    /bin/bash -c 'BOOTSTRAP_SOURCE_ONLY=1; source "$BOOTSTRAP_FILE"; "$@"' "$argv0" "$@"
}

# git for building fixtures in the bats shell. The caller's global and
# system config are shut out (commit signing, hooks paths, protocol.file
# and the like would otherwise change what the fixtures do), and the
# identity is fixed so commits need no config at all.
fixture_git() {
  env GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1 \
    git -c user.name=fixture -c user.email=fixture@example.invalid "$@"
}

# A one-commit git repository on the given branch, for file:// clones.
make_repo() {
  local dir=$1 branch=${2:-main}
  mkdir -p "$dir"
  fixture_git -C "$dir" init -q -b "$branch"
  printf 'fixture\n' > "$dir/README"
  fixture_git -C "$dir" add README
  fixture_git -C "$dir" commit -q -m "first"
}

# The bootstrap logs a scratch HOME holds, oldest first, one per line.
bootstrap_logs() {
  find "$HOME_DIR/Library/Logs/rolfed-bootstrap" -maxdepth 1 -name '*.log' 2>/dev/null | sort
}
