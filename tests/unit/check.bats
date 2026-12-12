#!/usr/bin/env bats
# tests/check.sh: the key-material scan is the one check AGENTS.md says
# must never be weakened, so it is the one check with tests. check.sh
# keeps going after a failed check, so a fixture dotfiles repo with
# nothing else in it is enough; the other checks fail and are ignored,
# and so is the exit status, which is 1 on this fixture either way.
#
# The scan covers this repo as well as DOTFILES_DIR, so a key tracked
# here fails the clean and untracked tests too; make check then names
# the repository, which these tests do not.

load helper

setup() {
  scratch_home
  local tool
  for tool in shellcheck luac stow tmux zsh git; do
    command -v "$tool" >/dev/null 2>&1 || skip "$tool not installed"
  done
  FIXTURE=$BATS_TEST_TMPDIR/dotfiles
  make_repo "$FIXTURE"
}

commit_fixture() {
  fixture_git -C "$FIXTURE" add -A
  fixture_git -C "$FIXTURE" commit -q -m "$1"
}

run_check() {
  run env HOME="$HOME_DIR" DOTFILES_DIR="$FIXTURE" "$REPO/tests/check.sh"
}

@test "a clean fixture passes the key-material scan" {
  run_check
  [[ "$output" == *"ok: no key material tracked in either repo"* ]]
  [[ "$output" != *"FAILED: key material scan"* ]]
}

@test "a tracked file named like a key fails the scan" {
  printf 'not really a key\n' > "$FIXTURE/id_rsa"
  commit_fixture "add key file"
  run_check
  [[ "$output" == *"  key-like filename tracked in $FIXTURE"* ]]
  [[ "$output" == *"FAILED: key material scan"* ]]
}

@test "a tracked file holding a private key block fails the scan" {
  # Assembled at run time so this test file never contains the marker
  # that the scan looks for.
  local k=KEY
  printf -- '-----BEGIN OPENSSH PRIVATE %s-----\nnothing\n' "$k" > "$FIXTURE/notes.txt"
  commit_fixture "add notes"
  run_check
  [[ "$output" == *"  private key block found in $FIXTURE"* ]]
  [[ "$output" == *"FAILED: key material scan"* ]]
}

@test "an untracked key file is not reported, only tracked files are" {
  printf 'not really a key\n' > "$FIXTURE/id_rsa"
  run_check
  [[ "$output" != *"key-like filename tracked in $FIXTURE"* ]]
  [[ "$output" == *"ok: no key material tracked in either repo"* ]]
}
