#!/usr/bin/env bats
# tests/check.sh: the key-material scan is the one check AGENTS.md says
# must never be weakened, and the stow dry run is the one that guards a
# real home directory, so those two have tests. check.sh keeps going
# after a failed check, so a fixture dotfiles repo with little in it is
# enough; the other checks fail and are ignored, and so is the exit
# status, which is 1 on this fixture either way.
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

# One directory per PACKAGES entry, so the stow dry run has packages to
# simulate rather than failing on missing ones. The tests below also
# rely on zsh and scripts being among them.
make_packages() {
  local packages pkg
  packages=$(sed -n 's/^PACKAGES="\(.*\)"$/\1/p' "$REPO/bootstrap.sh")
  [[ -n "$packages" ]] || { echo "PACKAGES line not found in bootstrap.sh" >&2; return 1; }
  for pkg in $packages; do
    mkdir -p "$FIXTURE/$pkg"
  done
  [[ -d "$FIXTURE/zsh" && -d "$FIXTURE/scripts" ]] \
    || { echo "these tests expect zsh and scripts in PACKAGES" >&2; return 1; }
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

@test "the stow dry run passes a clean fixture" {
  make_packages
  printf 'managed\n' > "$FIXTURE/zsh/.zshrc"
  run_check
  [[ "$output" == *"ok: stow dry run has no conflicts"* ]]
}

@test "a package file that already exists as a plain file in HOME is a stow conflict" {
  make_packages
  printf 'managed\n' > "$FIXTURE/zsh/.zshrc"
  printf 'pre-existing\n' > "$HOME_DIR/.zshrc"
  run_check
  [[ "$output" == *"would cause conflicts"* ]]
  [[ "$output" == *"FAILED: stow reports conflicts"* ]]
  [[ "$output" != *"ok: stow dry run has no conflicts"* ]]
}

@test "an absolute symlink inside a package is a stow conflict" {
  make_packages
  # ~/.local/bin must already exist: otherwise stow folds .local into one
  # link and never looks at the symlink inside the package.
  mkdir -p "$FIXTURE/scripts/.local/bin" "$HOME_DIR/.local/bin"
  ln -s /nonexistent/elsewhere "$FIXTURE/scripts/.local/bin/tool"
  run_check
  [[ "$output" == *"absolute symlink"* ]]
  [[ "$output" == *"FAILED: stow reports conflicts"* ]]
}

@test "a PACKAGES entry with no directory fails the stow dry run" {
  make_packages
  rmdir "$FIXTURE/ssh"
  run_check
  [[ "$output" == *"does not contain package ssh"* ]]
  [[ "$output" == *"FAILED: stow dry run exited 2"* ]]
  [[ "$output" != *"ok: stow dry run has no conflicts"* ]]
}

@test "a stow that fails without mentioning a conflict still fails the dry run" {
  make_packages
  local stubs=$BATS_TEST_TMPDIR/bin
  mkdir -p "$stubs"
  printf '#!/bin/sh\necho "stow: ERROR: something else went wrong" >&2\nexit 3\n' > "$stubs/stow"
  chmod +x "$stubs/stow"
  run env PATH="$stubs:$PATH" HOME="$HOME_DIR" DOTFILES_DIR="$FIXTURE" "$REPO/tests/check.sh"
  [[ "$output" == *"  stow: ERROR: something else went wrong"* ]]
  [[ "$output" == *"FAILED: stow dry run exited 3"* ]]
  [[ "$output" != *"ok: stow dry run has no conflicts"* ]]
}
