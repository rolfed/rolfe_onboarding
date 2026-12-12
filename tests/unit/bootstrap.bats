#!/usr/bin/env bats
# bootstrap.sh: argument parsing, the helpers that shape its messages, and
# the repo phase end to end against file:// clones. Phases that need sudo
# or the network are covered by make test-vm, not here.

load helper

setup() {
  scratch_home
}

# Argument parsing. Each of these must leave no log behind.

@test "--help exits 0 with the usage text and writes no log" {
  run run_bootstrap file --help
  [ "$status" -eq 0 ]
  [[ "${lines[0]}" == "Usage: bootstrap.sh"* ]]
  [ ! -e "$HOME_DIR/Library" ]
}

@test "the curl one-liner form runs: bash -c with \$0 set to bootstrap" {
  run run_bootstrap curl --help
  [ "$status" -eq 0 ]
  [[ "${lines[0]}" == "Usage: bootstrap.sh"* ]]
}

@test "an unknown argument exits 2 and names it" {
  run run_bootstrap file --bogus
  [ "$status" -eq 2 ]
  [[ "$output" == *"unknown argument: --bogus"* ]]
  [ ! -e "$HOME_DIR/Library" ]
}

@test "an unknown phase exits 2 and names it" {
  run run_bootstrap file --only nope
  [ "$status" -eq 2 ]
  [ "$output" = "unknown phase: nope" ]
  run run_bootstrap file --skip stow,nope
  [ "$status" -eq 2 ]
  [ "$output" = "unknown phase: nope" ]
}

@test "--only and --from cannot be combined" {
  run run_bootstrap file --only stow --from shell
  [ "$status" -eq 2 ]
  [ "$output" = "--only and --from cannot be combined" ]
}

@test "a flag without its value exits 2" {
  run run_bootstrap file --skip
  [ "$status" -eq 2 ]
  [ "$output" = "--skip needs a value" ]
  run run_bootstrap file --only
  [ "$status" -eq 2 ]
  [ "$output" = "--only needs a value" ]
}

@test "--skip takes a comma list and matches whole names only" {
  run bootstrap_fn ./bootstrap.sh -- eval \
    'parse_args --skip brew,stow; is_skipped brew && is_skipped stow && ! is_skipped shell && echo yes'
  [ "$status" -eq 0 ]
  [ "$output" = "yes" ]
  run bootstrap_fn ./bootstrap.sh -- eval 'SKIP=homebrew; ! is_skipped brew && echo no'
  [ "$status" -eq 0 ]
  [ "$output" = "no" ]
}

# rerun_hint: the command a failure message tells the user to paste.

@test "rerun hint from a clone names the script with a ./ prefix" {
  cd "$REPO"
  run bootstrap_fn bootstrap.sh -- eval 'CURRENT_PHASE=stow; rerun_hint'
  [ "$status" -eq 0 ]
  [ "$output" = "./bootstrap.sh --from stow" ]
}

@test "rerun hint keeps an absolute path as given" {
  run bootstrap_fn "$REPO/bootstrap.sh" -- eval 'CURRENT_PHASE=stow; rerun_hint'
  [ "$status" -eq 0 ]
  [ "$output" = "$REPO/bootstrap.sh --from stow" ]
}

@test "rerun hint from the curl form repeats the curl command" {
  run bootstrap_fn bootstrap -- eval 'CURRENT_PHASE=secrets; rerun_hint'
  [ "$status" -eq 0 ]
  # The literal $(curl ...) is the command the user is told to paste.
  # shellcheck disable=SC2016
  [ "$output" = 'bash -c "$(curl -fsSL https://raw.githubusercontent.com/rolfed/rolfe_onboarding/main/bootstrap.sh)" bootstrap --from secrets' ]
}

@test "rerun hint uses the curl form even when a file named bootstrap is in the directory" {
  cd "$BATS_TEST_TMPDIR"
  : > bootstrap
  run bootstrap_fn bootstrap -- eval 'CURRENT_PHASE=stow; rerun_hint'
  [ "$status" -eq 0 ]
  # The literal $(curl ...) is the command the user is told to paste.
  # shellcheck disable=SC2016
  [[ "$output" == 'bash -c "$(curl -fsSL '* ]]
}

@test "rerun hint carries the non-interactive flag and the skip list" {
  run bootstrap_fn "$REPO/bootstrap.sh" BOOTSTRAP_NONINTERACTIVE=1 -- \
    eval 'CURRENT_PHASE=stow; SKIP=secrets,repos; rerun_hint'
  [ "$status" -eq 0 ]
  [ "$output" = "BOOTSTRAP_NONINTERACTIVE=1 $REPO/bootstrap.sh --from stow --skip secrets,repos" ]
}

@test "fail prints the message, the rerun hint and the log path, and exits 1" {
  run bootstrap_fn "$REPO/bootstrap.sh" -- eval 'CURRENT_PHASE=brew; fail "no such thing"'
  [ "$status" -eq 1 ]
  [ "${lines[0]}" = "FAILED: no such thing; rerun: $REPO/bootstrap.sh --from brew" ]
  [ "${lines[1]}" = "log: /dev/null" ]
}

# script_clone_dir: where the running script came from, if that is a clone.

@test "script_clone_dir finds the clone the script runs from" {
  run bootstrap_fn "$REPO/bootstrap.sh" -- script_clone_dir
  [ "$status" -eq 0 ]
  [ "$output" = "$REPO" ]
}

@test "script_clone_dir follows absolute and relative symlinks" {
  ln -s "$REPO/bootstrap.sh" "$BATS_TEST_TMPDIR/absolute"
  run bootstrap_fn "$BATS_TEST_TMPDIR/absolute" -- script_clone_dir
  [ "$status" -eq 0 ]
  [ "$output" = "$REPO" ]
  ln -s absolute "$BATS_TEST_TMPDIR/relative"
  run bootstrap_fn "$BATS_TEST_TMPDIR/relative" -- script_clone_dir
  [ "$status" -eq 0 ]
  [ "$output" = "$REPO" ]
}

@test "script_clone_dir rejects a bare copy and the curl form" {
  mkdir "$BATS_TEST_TMPDIR/copy"
  cp "$REPO/bootstrap.sh" "$BATS_TEST_TMPDIR/copy/"
  run bootstrap_fn "$BATS_TEST_TMPDIR/copy/bootstrap.sh" -- script_clone_dir
  [ "$status" -eq 1 ]
  [ -z "$output" ]
  run bootstrap_fn bootstrap -- script_clone_dir
  [ "$status" -eq 1 ]
  [ -z "$output" ]
}

# describe_clone: what an existing clone looks like in the log.

@test "describe_clone prints the short hash and never touches the clone" {
  make_repo "$BATS_TEST_TMPDIR/repo"
  local hash
  hash=$(git -C "$BATS_TEST_TMPDIR/repo" rev-parse --short HEAD)
  run bootstrap_fn bootstrap -- describe_clone "$BATS_TEST_TMPDIR/repo" dotfiles
  [ "$status" -eq 0 ]
  [ "$output" = "ok: dotfiles clone at $BATS_TEST_TMPDIR/repo ($hash)" ]
}

@test "describe_clone warns about uncommitted changes" {
  make_repo "$BATS_TEST_TMPDIR/repo"
  printf 'edited\n' >> "$BATS_TEST_TMPDIR/repo/README"
  run bootstrap_fn bootstrap -- describe_clone "$BATS_TEST_TMPDIR/repo" dotfiles
  [ "$status" -eq 0 ]
  [[ "${lines[0]}" == "ok: dotfiles clone at"* ]]
  [ "${lines[1]}" = "warn: dotfiles clone has uncommitted changes; it is used as-is, never pulled or reset" ]
}

@test "describe_clone fails on a repository with no commits" {
  fixture_git -C "$BATS_TEST_TMPDIR" init -q -b main empty
  run bootstrap_fn bootstrap -- describe_clone "$BATS_TEST_TMPDIR/empty" onboarding
  [ "$status" -eq 1 ]
  [[ "${lines[0]}" == "FAILED: $BATS_TEST_TMPDIR/empty has a .git but no readable HEAD"* ]]
}

# The repo phase, end to end. Two scratch repositories stand in for
# GitHub: "onboarding" holds the bootstrap.sh under test, so a re-exec
# runs this code and not a committed copy, and "dotfiles" has a main
# branch because DOTFILES_REF defaults to main.

setup_remotes() {
  SRC=$BATS_TEST_TMPDIR/src
  make_repo "$SRC/onboarding"
  cp "$REPO/bootstrap.sh" "$SRC/onboarding/bootstrap.sh"
  fixture_git -C "$SRC/onboarding" add bootstrap.sh
  fixture_git -C "$SRC/onboarding" commit -q -m "add bootstrap.sh"
  make_repo "$SRC/dotfiles"
  ONBOARDING=$HOME_DIR/repos/rolfe_onboarding
  DOTFILES=$HOME_DIR/rolfed_dotfiles
  URLS=(ONBOARDING_URL="file://$SRC/onboarding" DOTFILES_URL="file://$SRC/dotfiles")
}

# The fresh-Mac path: nothing on disk, the script came in as text or as a
# bare copy, so it clones itself and continues from the clone.
assert_cloned_and_continued() {
  [ "$status" -eq 0 ]
  [[ "$output" == *"do: clone file://$SRC/onboarding to $ONBOARDING"* ]]
  [[ "$output" == *"ok: continuing from $ONBOARDING/bootstrap.sh --only repo"* ]]
  [[ "$output" == *"bootstrap continuing from $ONBOARDING/bootstrap.sh"* ]]
  [[ "$output" == *"ok: onboarding clone at $ONBOARDING ("* ]]
  [[ "$output" == *"do: clone file://$SRC/dotfiles (main) to $DOTFILES"* ]]
  [[ "$output" == *"bootstrap finished"* ]]
  [ -e "$ONBOARDING/.git" ]
  [ -e "$DOTFILES/.git" ]
  [ "$(bootstrap_logs | wc -l | tr -d ' ')" -eq 1 ]
  local log
  log=$(bootstrap_logs)
  [ "$(grep -c '^bootstrap started ' "$log")" -eq 1 ]
  [ "$(grep -c '^bootstrap finished' "$log")" -eq 1 ]
  # The phase header is printed by both processes: once before the
  # re-exec, once by the clone that finishes the phase.
  [ "$(grep -c '^==> \[3/11\] repo' "$log")" -eq 2 ]
}

@test "repo phase from the curl form clones itself and continues in one log" {
  setup_remotes
  run run_bootstrap curl "${URLS[@]}" --only repo
  assert_cloned_and_continued
}

@test "repo phase from a bare copy of the script does the same" {
  setup_remotes
  mkdir "$BATS_TEST_TMPDIR/bare"
  cp "$REPO/bootstrap.sh" "$BATS_TEST_TMPDIR/bare/"
  run env -i HOME="$HOME_DIR" PATH="$SAFE_PATH" "${URLS[@]}" \
    /bin/bash "$BATS_TEST_TMPDIR/bare/bootstrap.sh" --only repo
  assert_cloned_and_continued
}

@test "the re-exec carries --from and the skip list through" {
  setup_remotes
  run run_bootstrap curl "${URLS[@]}" --from repo --skip secrets,repos
  [ "$status" -eq 0 ]
  [[ "$output" == *"ok: continuing from $ONBOARDING/bootstrap.sh --from repo --skip secrets,repos"* ]]
  # The lines below must come from the re-exec'd clone, not from the
  # original process carrying on with its own arguments.
  [[ "$output" == *"bootstrap continuing from $ONBOARDING/bootstrap.sh"* ]]
  [[ "$output" == *"ok: onboarding clone at $ONBOARDING ("* ]]
  [[ "$output" == *"skip: secrets (--skip)"* ]]
  [[ "$output" == *"skip: repos (--skip)"* ]]
  [[ "$output" == *"==> [11/11] finish"* ]]
  [[ "$output" != *"==> [1/11] preflight"* ]]
}

@test "a second run from the clone changes nothing" {
  setup_remotes
  fixture_git clone -q "file://$SRC/onboarding" "$ONBOARDING"
  run env -i HOME="$HOME_DIR" PATH="$SAFE_PATH" "${URLS[@]}" \
    /bin/bash "$ONBOARDING/bootstrap.sh" --only repo
  [ "$status" -eq 0 ]
  [[ "$output" == *"do: clone file://$SRC/dotfiles (main) to $DOTFILES"* ]]
  [[ "$output" != *"continuing"* ]]
  run env -i HOME="$HOME_DIR" PATH="$SAFE_PATH" "${URLS[@]}" \
    /bin/bash "$ONBOARDING/bootstrap.sh" --only repo
  [ "$status" -eq 0 ]
  [[ "$output" == *"ok: onboarding clone at $ONBOARDING ("* ]]
  [[ "$output" == *"ok: dotfiles are at DOTFILES_REF main"* ]]
  [ "$(bootstrap_logs | wc -l | tr -d ' ')" -eq 2 ]
  local log2
  log2=$(sed -n 's/^bootstrap started .*, log //p' <<<"$output")
  run "$REPO/tests/assert-idempotent.sh" "$log2"
  [ "$status" -eq 0 ]
}

@test "existing clones are described, never pulled, and an odd ref only warns" {
  setup_remotes
  fixture_git clone -q "file://$SRC/onboarding" "$ONBOARDING"
  fixture_git clone -q "file://$SRC/dotfiles" "$DOTFILES"
  fixture_git -C "$DOTFILES" checkout -q -b experiment
  printf 'local\n' >> "$DOTFILES/README"
  local before
  before=$(git -C "$DOTFILES" rev-parse HEAD)
  run env -i HOME="$HOME_DIR" PATH="$SAFE_PATH" "${URLS[@]}" \
    /bin/bash "$ONBOARDING/bootstrap.sh" --only repo
  [ "$status" -eq 0 ]
  [[ "$output" == *"warn: dotfiles clone has uncommitted changes"* ]]
  [[ "$output" == *"ok: dotfiles are at DOTFILES_REF main"* ]]
  [ "$(git -C "$DOTFILES" rev-parse HEAD)" = "$before" ]
  [ "$(git -C "$DOTFILES" rev-parse --abbrev-ref HEAD)" = experiment ]
  fixture_git -C "$DOTFILES" commit -q -am "local change"
  run env -i HOME="$HOME_DIR" PATH="$SAFE_PATH" "${URLS[@]}" \
    /bin/bash "$ONBOARDING/bootstrap.sh" --only repo
  [ "$status" -eq 0 ]
  [[ "$output" == *"warn: dotfiles HEAD is not DOTFILES_REF main; the clone is used as-is"* ]]
  run env -i HOME="$HOME_DIR" PATH="$SAFE_PATH" "${URLS[@]}" DOTFILES_REF=v9 \
    /bin/bash "$ONBOARDING/bootstrap.sh" --only repo
  [ "$status" -eq 0 ]
  [[ "$output" == *"warn: DOTFILES_REF v9 is not known in the dotfiles clone; it is used as-is"* ]]
}

@test "a directory that is not a clone fails with the rerun command" {
  setup_remotes
  mkdir -p "$ONBOARDING"
  run run_bootstrap curl "${URLS[@]}" --only repo
  [ "$status" -eq 1 ]
  [[ "$output" == *"FAILED: $ONBOARDING exists but is not a git clone; move it aside; rerun: bash -c \"\$(curl -fsSL "*" bootstrap --from repo"* ]]
  rmdir "$ONBOARDING"
  mkdir -p "$DOTFILES"
  run run_bootstrap curl "${URLS[@]}" --only repo
  [ "$status" -eq 1 ]
  [[ "$output" == *"FAILED: $DOTFILES exists but is not a git clone; move it aside; rerun: "* ]]
}

@test "a clone that fails stops with a message, not a git stack" {
  setup_remotes
  run run_bootstrap curl ONBOARDING_URL="file://$SRC/missing" DOTFILES_URL="file://$SRC/dotfiles" --only repo
  [ "$status" -eq 1 ]
  [[ "$output" == *"FAILED: could not clone file://$SRC/missing; is the network up?; rerun: "* ]]
  [ ! -e "$ONBOARDING/.git" ]
  run run_bootstrap curl "${URLS[@]}" DOTFILES_REF=v9 --only repo
  [ "$status" -eq 1 ]
  [[ "$output" == *"FAILED: could not clone file://$SRC/dotfiles at v9; check the network and that the ref exists; rerun: "* ]]
  [ ! -e "$DOTFILES" ]
}

@test "a failed run still names its log on the last line" {
  setup_remotes
  mkdir -p "$ONBOARDING"
  run run_bootstrap curl "${URLS[@]}" --only repo
  [ "$status" -eq 1 ]
  [[ "${lines[${#lines[@]}-1]}" == "log: $HOME_DIR/Library/Logs/rolfed-bootstrap/"*.log ]]
}
