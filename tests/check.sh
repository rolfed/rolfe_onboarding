#!/usr/bin/env bash
# Lints this repo and the dotfiles checkout. Changes nothing on the machine.
# Every check prints one line: "ok: ...", "skip: ...", or "FAILED: ...".
# Exits non-zero if any check failed. Design: docs/BOOTSTRAP.md section 7.
set -euo pipefail

cd "$(dirname "$0")/.."
DOTFILES_DIR=${DOTFILES_DIR:-$HOME/rolfed_dotfiles}
failures=0

ok()     { printf 'ok: %s\n' "$*"; }
skip()   { printf 'skip: %s\n' "$*"; }
failed() { printf 'FAILED: %s\n' "$*"; failures=$((failures + 1)); }

check_tools() {
  local missing=()
  local tool
  for tool in shellcheck luac stow tmux zsh git; do
    command -v "$tool" >/dev/null 2>&1 || missing+=("$tool")
  done
  if ((${#missing[@]})); then
    failed "missing tools: ${missing[*]} (brew bundle install --file=Brewfile)"
    return 1
  fi
  ok "lint tools present"
}

check_dotfiles_present() {
  if [[ ! -d "$DOTFILES_DIR/.git" ]]; then
    failed "dotfiles checkout not found at $DOTFILES_DIR"
    return 1
  fi
  ok "dotfiles checkout at $DOTFILES_DIR"
}

check_shellcheck() {
  local files=()
  local f
  for f in bootstrap.sh macos.sh tests/*.sh tests/unit/*.bats tests/unit/*.bash \
           "$DOTFILES_DIR"/scripts/.local/bin/*.sh; do
    [[ -f "$f" ]] && files+=("$f")
  done
  if shellcheck "${files[@]}"; then
    ok "shellcheck on ${#files[@]} scripts"
  else
    failed "shellcheck"
  fi
}

check_zsh_syntax() {
  local bad=0 f
  for f in "$DOTFILES_DIR"/zsh/.zshrc "$DOTFILES_DIR"/zsh/.zshenv \
           "$DOTFILES_DIR"/zsh/.my_zsh_setup.sh "$DOTFILES_DIR"/zsh/zsh_config/*.sh; do
    [[ -f "$f" ]] || continue
    zsh -n "$f" || { echo "  $f"; bad=1; }
  done
  if ((bad)); then failed "zsh -n"; else ok "zsh syntax"; fi
}

check_lua_syntax() {
  local count=0 bad=0 f
  while IFS= read -r -d '' f; do
    count=$((count + 1))
    luac -p "$f" || bad=1
  done < <(find "$DOTFILES_DIR"/nvim "$DOTFILES_DIR"/hammerspoon "$DOTFILES_DIR"/wezterm \
             -name '*.lua' -print0 2>/dev/null)
  if ((bad)); then failed "luac -p"; else ok "lua syntax on $count files"; fi
}

check_tmux_config() {
  local conf="$DOTFILES_DIR/tmux/.tmux.conf"
  if tmux -L check -f /dev/null start-server \; source-file "$conf" \; kill-server 2>&1; then
    ok "tmux config parses"
  else
    failed "tmux config"
  fi
}

# PACKAGES is defined once, in bootstrap.sh. Until that file exists the
# checks that depend on it are skipped rather than duplicating the list here.
read_packages() {
  [[ -f bootstrap.sh ]] || return 1
  sed -n 's/^PACKAGES="\(.*\)"$/\1/p' bootstrap.sh
}

check_packages_exist() {
  local packages pkg bad=0
  if ! packages=$(read_packages) || [[ -z "$packages" ]]; then
    skip "PACKAGES check (bootstrap.sh not present yet)"
    return 0
  fi
  for pkg in $packages; do
    [[ -d "$DOTFILES_DIR/$pkg" ]] || { echo "  missing package dir: $pkg"; bad=1; }
  done
  if ((bad)); then failed "PACKAGES entries"; else ok "every PACKAGES entry is a dotfiles directory"; fi
}

check_stow_dry_run() {
  local packages report rc=0
  if ! packages=$(read_packages) || [[ -z "$packages" ]]; then
    skip "stow dry run (bootstrap.sh not present yet)"
    return 0
  fi
  # stow exits non-zero on a conflict, and under pipefail that status
  # would win over a matching grep at the end of a pipeline, so the
  # report is captured first. A conflict is named as such; any other
  # non-zero exit (a missing package, a broken stow) fails too, rather
  # than passing for lack of the word.
  # shellcheck disable=SC2086
  report=$(stow -n -d "$DOTFILES_DIR" -t "$HOME" $packages 2>&1) || rc=$?
  if grep -qi conflict <<<"$report"; then
    printf '%s\n' "$report" | sed 's/^/  /'
    failed "stow reports conflicts"
  elif ((rc)); then
    printf '%s\n' "$report" | sed 's/^/  /'
    failed "stow dry run exited $rc"
  else
    ok "stow dry run has no conflicts"
  fi
}

check_lock_tracked() {
  if git -C "$DOTFILES_DIR" ls-files --error-unmatch nvim/.config/nvim/lazy-lock.json >/dev/null 2>&1; then
    ok "lazy-lock.json is tracked in dotfiles"
  else
    failed "lazy-lock.json is not tracked in dotfiles"
  fi
}

check_no_key_material() {
  local repo bad=0
  for repo in . "$DOTFILES_DIR"; do
    if git -C "$repo" ls-files | grep -E 'id_ed25519|id_rsa|\.asc$|\.rev$|secring'; then
      echo "  key-like filename tracked in $repo"; bad=1
    fi
    # docs and this script mention the pattern; neither can hold a key.
    if git -C "$repo" grep -lE 'BEGIN .*PRIVATE KEY' -- . ':!docs/*' ':!tests/check.sh' 2>/dev/null; then
      echo "  private key block found in $repo"; bad=1
    fi
  done
  if ((bad)); then failed "key material scan"; else ok "no key material tracked in either repo"; fi
}

check_tools || exit 1
check_dotfiles_present || exit 1
check_shellcheck
check_zsh_syntax
check_lua_syntax
check_tmux_config
check_packages_exist
check_stow_dry_run
check_lock_tracked
check_no_key_material

if ((failures)); then
  printf 'FAILED: %d check(s)\n' "$failures"
  exit 1
fi
echo "done: all checks passed"
