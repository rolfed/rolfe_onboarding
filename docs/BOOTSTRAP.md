# Bootstrap Architecture

Status: implementation in progress. The commit plan in
section 10 does the implementation, across two repos: this one
(`rolfe_onboarding`) and `rolfed_dotfiles`, which the bootstrap
clones. Once the scripts exist, they are the source of truth: if they
disagree with this doc, fix the doc.

## 1. Goal

On a freshly set-up Mac (admin user created), one command builds the
working environment. Running the same command again on a machine that
is already set up changes nothing and reports what is correct.

```bash
bash -c "$(curl -fsSL https://raw.githubusercontent.com/rolfed/rolfe_onboarding/main/bootstrap.sh)"
```

The repo is published at `github.com/rolfed/rolfe_onboarding` as a
public repo (confirmed 2026-12-11). The command uses `bash -c "$(curl ...)"` rather
than `curl | bash` because the script pauses for input (sudo,
1Password sign-in, Bluetooth pairing), and a piped script has no stdin
to read from. Both repos are public, so fetching and cloning over
HTTPS needs no credentials. Once the SSH key is restored, both clones'
remotes switch to `git@github.com:rolfed/<repo>.git`.

A fresh Mac is done when:

- Every Brewfile entry is installed and `brew bundle check` passes.
- All stow packages are linked and no real files shadow them.
- Opening Ghostty lands in tmux session `main` with the starship
  prompt. Ctrl-F opens sesh. Shell startup prints no warnings.
- `nvim` opens with plugins at the versions in `lazy-lock.json`.
- `gpg -K` shows the key. Any `pass` entry decrypts via pinentry-mac.
  `ssh -T git@github.com` authenticates.
- Caps Lock acts as Control. The Glove80 is paired and typed as ANSI.
  Key repeat is set if the opt-in block is enabled (section 4.9).
- Hammerspoon runs at login with its bindings.
- `make doctor` passes, and the script has printed the short manual
  checklist (section 3, phase 11).

### Non-goals

- Not Nix, not Ansible. Brew + Stow + bash is declarative enough, and
  debuggable with tools already on the machine.
- No secret, key or passphrase ever goes into either repo or the
  password-store repo. The only secret-related things committed are
  `op://` references and the public key fingerprint.
- Drift is never synced automatically. `make brew-drift` reports it,
  and a person decides what goes into the Brewfile.
- 1Password is the only app it signs in to. Slack, Chrome, Docker,
  Insomnia and gcloud sign-ins are on the manual checklist.
- No Linux, no Intel Macs. Not a backup system.
- WezTerm stays stowed, but Ghostty is the primary terminal.

## 2. Repo layout

Two repos. The ownership rule: **if stow links it, it lives in
`rolfed_dotfiles`; everything else lives here.**

```
~/repos/rolfe_onboarding/            # this repo; all new
  bootstrap.sh            # entry point; the only owner of phase logic
  macos.sh                # macOS defaults; idempotent; called by bootstrap
  Makefile                # thin aliases over bootstrap.sh, plus check/doctor/test-vm
  Brewfile                # formulae, casks, taps (no mas entries)
  Brewfile.mas            # App Store apps (Xcode); a phase whose failure is only a warning
  bootstrap/
    secrets.env           # op:// references and the GPG fingerprint; no secrets
    repos.txt             # "owner/repo  ~/repos/name" lines to clone
    checklist.txt         # manual steps printed at the end
    templates/gnupg/gpg-agent.conf   # copied (not stowed) into ~/.gnupg
    templates/gnupg/gpg.conf         # copied (not stowed)
  tests/
    check.sh              # make check; section 7
    assert-idempotent.sh  # section 7
    test-vm.sh            # section 7
    unit/                 # make test; bats files, one per script under test
  docs/BOOTSTRAP.md       # this file
  .github/workflows/
    check.yml             # make check and make test on a hosted Mac; section 7.3
    vm.yml                # make test-vm on a self-hosted Mac; section 7.3
  AGENTS.md CLAUDE.md GLOSSARY.md README.md   # maintained separately

~/rolfed_dotfiles/                   # existing repo; cloned, not restructured
  <stow packages>         # unchanged, plus:
  ssh/.ssh/config         # new stow package: config only, never keys
```

`rolfed_dotfiles` gets only dotfile-level changes: the pre-work in
section 6, the `ssh/` package, and the Ghostty `command` line.

**Who owns the logic:** `bootstrap.sh` holds all of it. Each phase is a
function `phase_<name>` with two parts: one checks current state, the
other applies changes. `make <target>` just calls
`./bootstrap.sh --only <phase>`. The Makefile has no install logic of
its own, so each phase has exactly one place to fix.

The stow package list also lives in one place, the `PACKAGES` variable
at the top of `bootstrap.sh`, next to the two variables that locate the
dotfiles:

```
DOTFILES_DIR=${DOTFILES_DIR:-$HOME/rolfed_dotfiles}
DOTFILES_REF=${DOTFILES_REF:-main}
PACKAGES="nvim wezterm tmux zsh scripts starship hammerspoon obsidian tmuxinator ghostty ssh"
```

Every stow call is `stow -d "$DOTFILES_DIR" -t ~ <pkg>`. The dotfiles
README and CLAUDE.md stop listing packages and point to
`make -C ~/repos/rolfe_onboarding stow` instead.

**Version skew between the repos.** `bootstrap.sh` assumes things
about the dotfiles (package names, the `ssh/` package, the Ghostty
config path), and nothing catches drift at commit time. The mitigation:
fresh clones check out `DOTFILES_REF` (default `main`; set a tag to
pin, since `git clone --branch` takes a branch or tag, not a commit);
an existing clone is never moved, and if it isn't on `DOTFILES_REF`
phase 3 warns; `make doctor` prints both repos' commit and branch, so
any log says exactly what combination ran; `make check` verifies every
`PACKAGES` entry exists in the dotfiles checkout; and a
dotfiles change always lands before the onboarding change that needs
it. This is a mitigation, not a solution: nothing stops onboarding
`main` from depending on a dotfiles commit that isn't on
`DOTFILES_REF`. Doctor makes it visible after the fact; it doesn't
prevent it.

**Why gnupg config is copied rather than stowed** (and so lives here):
gpg wants `~/.gnupg` at 700 and warns about unsafe config files, and
`gpg-agent.conf` has a machine-specific pinentry path. `install -m 600`
avoids both; `make doctor` diffs the copies against the templates.

Changes to existing packages (all in `rolfed_dotfiles`):

| Package     | Change |
|-------------|--------|
| ghostty     | the package gets committed; add a `command` line (section 4.6) |
| zsh         | cleanup (section 6); no structural change |
| nvim        | `lazy-lock.json` is properly tracked (its gitignore line is removed); Java/JDTLS config removed |
| tmux        | none |
| hammerspoon | none; the app gets installed and set to launch at login |
| ssh         | new package: `ssh/.ssh/config` only |
| others      | none |

## 3. Phases

`bootstrap.sh` runs these phases in order. Flags: `--only <phase>`,
`--from <phase>`, `--skip <a,b>`. `repo` (phase 3: this repo and the
dotfiles) and `repos` (phase 8: project repos) are different phases.
Each phase checks the machine's actual state, never a marker file,
which goes stale after a manual fix or a half-finished run.

**Output.** Each phase prints a header line `==> [n/11] name`. For each
item it then prints `ok: <what was already true>`,
`do: <what it is changing>`, or `skip: <what and why>` (skipped by
flag or by non-interactive mode). It ends with `done` or
`FAILED: <reason>; rerun: <the exact command to rerun from this phase>`. All output is
also tee'd to `~/Library/Logs/rolfed-bootstrap/<ts>-<pid>.log`.

| # | Phase | Why it runs here | How it checks before acting |
|---|-------|------------------|-----------------------------|
| 1 | preflight | Fail before touching anything | Checks: macOS, arm64, not root, user is admin. Asks for sudo once and keeps it alive for the whole run. |
| 2 | homebrew | Everything else needs brew. Its installer also installs Xcode CLT, which provides git and make | Skips if `/opt/homebrew/bin/brew` exists. Installs with `NONINTERACTIVE=1`, then runs `eval "$(/opt/homebrew/bin/brew shellenv)"` for the rest of the run. |
| 3 | repo | Needs git (from CLT). The curl'd script has no repo around it, so this phase gives it one, then fetches the dotfiles that phase 5 links | (a) If the script isn't running from a clone of `rolfe_onboarding`, clones it over HTTPS to `~/repos/rolfe_onboarding` (or uses that clone if present) and re-execs itself from there with `--from repo` (or `--only repo`) plus any `--skip` list, since preflight and homebrew already ran; `BOOTSTRAP_REEXEC=1` prevents a loop and makes the clone print `bootstrap continuing` instead of a second `started` line. (b) `ok` if `$DOTFILES_DIR/.git` exists; otherwise `git clone --branch "$DOTFILES_REF"` over HTTPS. An existing clone of either repo is never pulled, reset or checked out; dirty or off-ref is a warning. |
| 4 | brew | Stow, gpg, op, tmux, sesh etc. must exist before later phases | Skips if `brew bundle check --file=Brewfile` passes; otherwise runs `brew bundle install --file=Brewfile`. If one cask fails, the rest still install and the phase fails at the end. |
| 5 | stow | Shell, ssh and tool configs must be linked before plugins install | Creates real directories first (see 4.2). Runs `stow -n -v` (a dry run) per package and moves any conflicting files to `~/.dotfiles-backup/<ts>/`, listing them. Then runs `stow -R`, which is safe to repeat. All calls use `-d "$DOTFILES_DIR" -t ~`. |
| 6 | shell | Needs zsh config linked (5) and git | Clones `~/.oh-my-zsh` and `~/.tmux/plugins/tpm` if missing. Runs TPM's `bin/install_plugins`. Runs `n install lts` if `n ls` is empty. |
| 7 | secrets | Needs `op`, `gpg`, `pass`, `pinentry-mac` (4) and `~/.ssh` as a real directory (5). Must run before anything clones private repos | Checks each step separately (section 5). Holds the one interactive 1Password pause. Ends by switching both repos' remotes to SSH. |
| 8 | repos | Needs SSH (7) for private repos. Insomnia workspaces live in these repos | Clones each `repos.txt` line whose target directory doesn't exist. Never touches existing directories. |
| 9 | editor | Needs the network and the nvim config (5) | Runs `nvim --headless "+Lazy! restore" +qa`, which installs the locked versions and is always safe to rerun. Mason and treesitter install on the first interactive launch. |
| 10 | macos | Runs late because it restarts Dock and Finder, and Hammerspoon must already be installed (4) | Runs `macos.sh` (section 4.10). `defaults write` is safe to repeat. Glove80 pairing is a step inside this phase and pauses for input. |
| 11 | finish | Runs last so it reports on the whole run | Runs `make doctor`, then prints `bootstrap/checklist.txt`. |

**The `mas` phase** doesn't run by default: `mas` can't sign in to the
App Store on current macOS, and a 12 GB Xcode download should never
block setup. After signing in, `make mas` runs
`brew bundle --file=Brewfile.mas`; failure is only a warning.

### Interactive pauses (the only ones)

1. Phase 1: sudo password.
2. Phase 7: "Open 1Password, sign in, enable Settings > Developer >
   Integrate with 1Password CLI, then press Enter." The script keeps
   asking until `op vault list` succeeds. Typing `s` skips the secrets
   phase and phase 8.
3. Phase 10: "Put the Glove80 in pairing mode, press Enter (s to skip)."

**Non-interactive mode** (`BOOTSTRAP_NONINTERACTIVE=1`, used by the VM
test) never reads stdin. Sudo must already work without a password
(`sudo -n true`), or preflight fails. The Glove80 step prints
`skip: glove80 pairing (non-interactive)`. Phase 7 fails fast unless it
is skipped with `--skip secrets` or `OP_SERVICE_ACCOUNT_TOKEN` is set
(section 7).

### Final printed checklist (`bootstrap/checklist.txt`)

```
[ ] Grant Hammerspoon Accessibility (System Settings > Privacy & Security)
[ ] Log out and back in (applies modifier map, keyboard type, key repeat if enabled)
[ ] Open Ghostty: tmux session "main" appears and prefix C-a works
[ ] Open nvim once and let Mason finish installing
[ ] Sign in to the App Store, then: make mas  (Xcode); then
    sudo xcodebuild -license accept && xcodebuild -runFirstLaunch
[ ] Insomnia: sign in, open each project from ~/repos via Git Sync,
    recreate private environments using values from pass
[ ] Sign in: Docker Desktop, Slack, Chrome, gh auth login, gcloud auth login
[ ] Dock: add Ghostty, Insomnia, Simulator
```

## 4. Layer design

### 4.1 Packages

- The first `Brewfile` is `brew bundle dump --describe` from this
  machine, committed unchanged; prune in later, separate commits.
- Then add `sesh` (check `brew info sesh` for a tap), `blueutil`,
  `mas`, `lua` (for `luac -p`), and the casks `hammerspoon`,
  `1password` and `1password-cli`.
- No JDK. Java isn't used, so no `openjdk`; if the dump has one, prune it.
- `node`, `node@22` and `n` stay as they are; `n` is the node manager.
  Removing brew's node is a later cleanup.
- `make brew-drift` runs `brew bundle cleanup` without `--force` (lists
  only) and diffs against a fresh dump. It never uninstalls anything.

### 4.2 Dotfiles (stow)

Stow "folds" directories: if `~/.config` doesn't exist, it becomes a
symlink into the dotfiles repo, and every app writes into the repo. A
folded `~/.ssh` would put the restored private key in the working tree.
So phase 5 first creates these as real directories:

```
~/.config  ~/.local/bin  ~/.local/share  ~/.local/state
~/.ssh (700)  ~/.gnupg (700)  ~/.local/share/tmux/resurrect
```

Folding stays on below them (`~/.config/nvim` stays a directory
symlink, which lets Lazy write `lazy-lock.json` back). Conflicting
files are moved to `~/.dotfiles-backup/<ts>/`, never deleted. As a
second safeguard the dotfiles `.gitignore` gains `ssh/.ssh/id_*`,
`ssh/.ssh/known_hosts*` and `*.asc`, this repo's gains `*.asc` and
`*.rev`, and `make check` enforces the same rule on both.

### 4.3 zsh

**Decision: keep oh-my-zsh, but install it with `git clone` instead of
the curl installer.** Only the `git` plugin's aliases are really used,
but dropping it would remove habits (`gst`, `gco`) for reasons
unrelated to bootstrapping. The installer is the problem: it writes or
backs up `~/.zshrc`, which fights stow. A shallow clone doesn't:

```
[ -d ~/.oh-my-zsh ] || git clone --depth 1 https://github.com/ohmyzsh/ohmyzsh ~/.oh-my-zsh
```

Replacing oh-my-zsh with a few aliases plus `compinit` is a sensible
follow-up, not part of this work. The login shell is already
`/bin/zsh`, so no `chsh`.

### 4.4 Neovim

LazyVim, with `lazy-lock.json` tracked. Phase 9's `Lazy! restore`
installs exactly the locked commits. Mason servers and treesitter
parsers install on first interactive launch; scripting that needs
mason-tool-installer, which is beyond this work. Updating plugins means
`:Lazy update`, then committing the lock file in the dotfiles.

### 4.5 tmux

Phase 6 clones TPM and runs its `bin/install_plugins`. Continuum saves
to `~/.local/share/tmux/resurrect`, which isn't synced, so a new machine
starts with an empty `main` session.

### 4.6 Ghostty auto-attach (persistence after reboot)

After a reboot nothing starts the tmux server, so continuum's restore
doesn't happen until someone runs tmux. The fix is one line in
`ghostty/.config/ghostty/config` in `rolfed_dotfiles`:

```
command = /opt/homebrew/bin/tmux new-session -A -s main
```

The first Ghostty window starts the server, continuum restores the
saved sessions, and the window attaches to `main`. Trade-offs we accept:

- Every window attaches to the same `main`; use more tmux sessions
  (sesh, Ctrl-F), not more windows.
- A broken tmux config breaks every Ghostty window. The escape hatch is
  Terminal.app (section 8).
- The path is absolute because Ghostty doesn't get a login PATH.

In the clean-machine test, check that restore plus `new-session -A`
doesn't leave a duplicate or empty session.

### 4.7 Sessions

sesh (Ctrl-F in zsh, prefix `s` in tmux) is broken today only because
it isn't installed; the Brewfile fixes that, and the guarded binding
(section 6) leaves the key unbound if it's missing. tmuxinator and
`scripts/.local/bin` stay as they are.

### 4.8 Keybindings (Hammerspoon)

Phase 4 installs the cask; the config is already stowed at the default
path. Phase 10 adds a login item via `osascript` (System Events), if
missing. Accessibility can't be granted by script (TCC), so it's on the
checklist.

### 4.9 Glove80 keyboard

The keymap lives in the ZMK firmware. The Mac itself needs only three
settings, all written by `macos.sh`:

1. **Keyboard type.** Write it ahead of time (ANSI = 40) so the Keyboard
   Setup Assistant doesn't pop up:
   `sudo defaults write /Library/Preferences/com.apple.keyboardtype keyboardtype -dict-add "10203-5824-0" -int 40`
2. **Modifier map.** Copy every `com.apple.keyboard.modifiermapping.*`
   key from `defaults -currentHost read -g` on this machine into
   `macos.sh`. Today that's one key, `0-0-0`: Caps Lock `0x700000039`
   to Control `0x7000000E4`. Applies after logout or reconnect.
3. **Key repeat (opt-in, off by default; decided 2026-12-11).**
   `KeyRepeat -int 2`, `InitialKeyRepeat -int 15`,
   `ApplePressAndHoldEnabled -bool false`. These are new values, not
   copied from this machine, so `macos.sh` keeps them in a labelled
   block that runs only when `BOOTSTRAP_KEY_REPEAT=1`. Unset, it prints
   `skip: key repeat (opt-in)`, writes nothing, and doctor doesn't check
   them. The owner chose to leave it off; flip the default in one
   commit if that changes.

**Pairing.** Only the left half pairs. Skipped if `blueutil --paired`
lists `Glove80`; otherwise it pauses, finds the address with
`blueutil --inquiry 10`, and runs `blueutil --pair <addr>`. Failure is
a warning; pairing by hand takes thirty seconds.

### 4.10 macOS defaults

`macos.sh` contains only settings someone deliberately chose, not a
copied list of "best defaults". It starts with the keyboard settings
above plus a small set:

- Finder shows file extensions and the path bar.
- Screenshots go to `~/Pictures/Screenshots`.
- No `.DS_Store` files on network volumes.

Each write is echoed as `domain key value`, so it can be reversed with
`defaults delete`. The script ends by restarting Finder, Dock and
SystemUIServer.

To add a setting: `defaults read` before and after changing it in
System Settings, diff the two, and add the changed key to `macos.sh`.

### 4.11 Insomnia

Only the cask is installed. Workspaces live in the project repos
(phase 8) via Git Sync. Private environments aren't synced; their
values live in `pass` under `insomnia/<workspace>/<env>` and are
re-entered by hand (checklist).

### 4.12 Xcode and mas

CLT (from the Homebrew installer) covers git, make and clang. Full
Xcode, for Simulator, CocoaPods and Flutter iOS, is the only
`Brewfile.mas` entry and is on the checklist.

## 5. Secrets

The root of trust lives in 1Password. Day-to-day secrets stay in
`pass`. The 1Password items (confirmed names `Private/GPG pass key`
and `Private/SSH github`, plus the companions created in 5.0) are
fixed, and their references go in `bootstrap/secrets.env`:

```
GPG_FPR=<40-hex fingerprint>                      # public, safe to commit
OP_VAULT=${OP_VAULT:-Private}                     # overridden only by the VM test
OP_GPG_PRIVATE="op://$OP_VAULT/GPG pass key/private.asc"
OP_GPG_PASSPHRASE="op://$OP_VAULT/GPG pass key passphrase/password"
OP_GPG_REVOCATION="op://$OP_VAULT/GPG pass key revocation/revocation.rev"
OP_SSH_KEY="op://$OP_VAULT/SSH github/id_ed25519"
OP_SSH_PUB="op://$OP_VAULT/SSH github public/id_ed25519.pub"
PASS_REMOTE=git@github.com:rolfed/ojjlab-secrets.git
```

### 5.0 One-time: seed 1Password

Done once, on the current Mac, before the bootstrap can be tested.
Secrets move only through pipes or straight from their existing files
on disk; nothing is written to a temp file, and no secret appears as a
command-line argument.

A Document item holds one file, so each file gets its own item. The
passphrase and fingerprint go on a companion Password item, not on
`GPG pass key`: adding a field with `op item edit` takes the value as
an argument (visible in `ps` and history), while `op item create`
reads the whole item as JSON from stdin.

| Item (vault `Private`)         | Kind     | Contents |
|--------------------------------|----------|----------|
| `GPG pass key`                 | Document | `private.asc` (armored secret key) |
| `GPG pass key public`          | Document | `public.asc` |
| `GPG pass key revocation`      | Document | `revocation.rev` |
| `GPG pass key passphrase`      | Password | `password` (passphrase), `fingerprint` (text) |
| `SSH github`                   | Document | `id_ed25519` |
| `SSH github public`            | Document | `id_ed25519.pub` |

a. Install: `brew install --cask 1password 1password-cli`.

b. Open 1Password, sign in, enable Settings > Developer > Integrate
   with 1Password CLI. `op vault list` must show `Private`.

c. GPG key material:

```
FPR=$(gpg -K --with-colons | awk -F: '/^fpr/{print $10; exit}')
gpg --export-secret-keys --armor "$FPR" \
  | op document create - --vault Private --title "GPG pass key" --file-name private.asc
gpg --export --armor "$FPR" \
  | op document create - --vault Private --title "GPG pass key public" --file-name public.asc
op document create ~/.gnupg/openpgp-revocs.d/"$FPR".rev \
  --vault Private --title "GPG pass key revocation" --file-name revocation.rev
```

d. Passphrase and fingerprint (`read -s` keeps it off screen; `printf`
   is a shell builtin, so it never appears in `ps`):

```
read -rs PP
printf '%s' "$PP" | jq -Rs --arg fpr "$FPR" '{title: "GPG pass key passphrase",
  category: "PASSWORD", fields: [
    {id: "password", type: "CONCEALED", purpose: "PASSWORD", label: "password", value: .},
    {id: "fingerprint", type: "STRING", label: "fingerprint", value: $fpr}]}' \
  | op item create --vault Private
unset PP
```

e. SSH key:

```
op document create ~/.ssh/id_ed25519 --vault Private --title "SSH github"
op document create ~/.ssh/id_ed25519.pub --vault Private --title "SSH github public"
```

f. Verify by round trip. Each line must print the fingerprint, or
   nothing for `cmp`:

```
op read "op://Private/GPG pass key/private.asc" | gpg --show-keys --with-colons \
  | awk -F: '/^fpr/{print $10; exit}'
op read "op://Private/GPG pass key passphrase/fingerprint"
gpgconf --reload gpg-agent   # drop the cached passphrase so the next line really tests it
echo t | gpg --batch --pinentry-mode loopback --local-user "$FPR" --sign \
  --passphrase-file <(op read "op://Private/GPG pass key passphrase/password") >/dev/null
op read "op://Private/SSH github/id_ed25519" | cmp - ~/.ssh/id_ed25519
op read "op://Private/SSH github public/id_ed25519.pub" | cmp - ~/.ssh/id_ed25519.pub
```

   If `op read` rejects a Document reference, run
   `op item get "<item>" --vault Private --format json` to see the
   file's exact name, and fix `secrets.env` to match.

g. Delete or shred nothing. The local keys stay until a clean-machine
   run that includes phase 7 (the new-user-account test, section 7)
   restores both keys from 1Password and `make doctor` passes.

### 5.1 Phase 7 sequence

```
op vault list ok? --no--> pause "sign in to 1Password" (retry / s=skip)
      |yes
write ~/.gnupg/{gpg.conf,gpg-agent.conf} (700/600); gpgconf --kill gpg-agent
      |
key $GPG_FPR in gpg -K? --yes--> ok
      |no
op read $OP_GPG_PRIVATE | gpg --batch --pinentry-mode loopback
    --passphrase-file <(op read $OP_GPG_PASSPHRASE) --import
echo "$GPG_FPR:6:" | gpg --import-ownertrust
      |
~/.ssh/id_ed25519 exists? --yes--> compare its public key to $OP_SSH_PUB;
      |no                           mismatch = WARN, never overwrite
(umask 077) op read $OP_SSH_KEY > ~/.ssh/id_ed25519
ssh-keygen -y -f ~/.ssh/id_ed25519 > ~/.ssh/id_ed25519.pub
ssh-add --apple-use-keychain ~/.ssh/id_ed25519
      |
ssh -T git@github.com says "successfully authenticated"? else FAIL
      |
git -C $DOTFILES_DIR remote set-url origin git@github.com:rolfed/rolfed_dotfiles.git
git -C ~/repos/rolfe_onboarding remote set-url origin git@github.com:rolfed/rolfe_onboarding.git
~/.password-store missing? --yes--> git clone $PASS_REMOTE ~/.password-store
      |
pass ls succeeds -> done
```

**If the SSH item is missing in 1Password**, the script never silently
creates a key. It asks first, then runs `ssh-keygen -t ed25519`,
`gh auth login` and `gh ssh-key add`, and tells the user to save the
new key in 1Password (5.0 step e).

### 5.2 Rotation

Re-exporting a file means piping it into
`op document edit "<item>" - --vault Private`, as in 5.0.

- **Change the passphrase:** `gpg --passwd $FPR`, re-export the private
  key, and change the passphrase on `GPG pass key passphrase` in the
  1Password app (keeps it off the command line). Other machines keep
  their own copy until re-bootstrapped.
- **Extend expiry:** `gpg --quick-set-expire $FPR 2y`, then re-export.
  The fingerprint doesn't change, so nothing else needs updating.
- **Replace the GPG key:**
  1. Generate the new key.
  2. `pass init <new-fpr>` re-encrypts every entry. Commit and push the
     store.
  3. Replace the four GPG items in 1Password (5.0 steps c and d).
  4. Update `GPG_FPR` in `secrets.env` and commit it in this repo.
  5. Re-import on every machine, then revoke and publish the old key.

  The store's history stays encrypted to the old key; after a
  compromise, rotate the secrets themselves too.
- **Replace the SSH key:** `ssh-keygen -t ed25519`, `gh ssh-key add`,
  replace both `SSH github` items, then `gh ssh-key delete <old id>`. On
  other machines phase 7 reports the mismatch; delete the local key and
  rerun `make secrets`.

## 6. Pre-work (must land before any automation)

Each repo item is its own commit (section 10). Every item is labelled
with where it lands: **[dotfiles]** is `rolfed_dotfiles`, **[onboarding]** is this
repo, **[1Password]** is no repo at all.

- [ ] **[dotfiles]** Commit the dirty tree in logical pieces: the nvim `rest.lua`
      removal, `obsidian.lua`, `lazy-lock.json`, the zsh edits, and the
      `ghostty/` package. Read `scripts/claude-account.sh` for tokens
      or account IDs before committing it.
- [ ] **[dotfiles]** Remove the stray top-level `.config/ghostty/config` after diffing
      it against `ghostty/.config/ghostty/config`.
- [ ] **[dotfiles]** Delete the `./nvim/.config/nvim/lazy-lock.json` line from
      `.gitignore`. It never worked (no `./` prefixes in gitignore,
      and the file is tracked), but it states the opposite of intent.
- [ ] **[dotfiles]** Remove Java. The JDTLS setup, `ftplugin/java.lua`
      and any other Java-only nvim config are dead, as are the Java
      sections of the dotfiles CLAUDE.md. One commit.
- [ ] **[dotfiles]** zsh cleanup:
  - [ ] Use one `plugins=(git docker docker-compose)` before
        `source $ZSH/oh-my-zsh.sh` (today the docker plugins never load).
  - [ ] Remove the nvm, sdkman (including the "must be at the end"
        block) and pyenv blocks. None of them exist on this machine.
  - [ ] Replace `/Users/drolfe/.bun` with `$HOME/.bun`. Keep only the
        PATH line for globally installed bun binaries (bun itself comes
        from brew).
  - [ ] Remove both zoxide inits (`zsh_config/13_zoxide.sh` and
        `zsh_config/eval.sh`). Put `eval "$(zoxide init zsh)"` as the
        last line of `.zshrc`, after pnpm and the claude functions.
  - [ ] Bind the sesh key only if `command -v sesh` succeeds.
  - [ ] Make sure exactly one `brew shellenv` line exists, in
        `.zprofile` or `.zshenv` (whichever already has it).
  - [ ] Verify: `zsh -i -c exit 2>&1` prints nothing except the
        intentional "Loaded my zsh config".
- [ ] **[dotfiles]** Add the `ssh/` stow package (`ssh/.ssh/config`
      only) and the `.gitignore` safeguards from 4.2.
- [ ] **[dotfiles]** Update CLAUDE.md: change the stow command to
      `make -C ~/repos/rolfe_onboarding stow` and drop "Pyenv
      integration". Update README to point at `rolfe_onboarding` for
      setup. This one lands last (section 10), once the targets exist.
- [ ] **[1Password]** Seed the items (section 5.0). Then
      **[onboarding]** fill in `bootstrap/secrets.env`. The bootstrap's
      secrets phase can't be tested until both are done.

## 7. Testing

A bootstrap that hasn't been tested is a guess. It isn't done until it
has run on a machine other than this one.

**`make check`** (checks the files in both repos, takes seconds, run
before every commit in either repo; dotfiles paths are under
`$DOTFILES_DIR`):

- `shellcheck bootstrap.sh macos.sh tests/*.sh tests/unit/*.bats
  tests/unit/*.bash` and the dotfiles' `scripts/.local/bin/*.sh`
- `zsh -n` on the dotfiles' `zsh/.zshrc`, `zsh/.zshenv`,
  `zsh/.my_zsh_setup.sh` and `zsh/zsh_config/*.sh` (shellcheck doesn't
  understand zsh)
- `luac -p` on all lua under `nvim/`, `hammerspoon/` and `wezterm/`
- The tmux config parses: `tmux -L check -f /dev/null start-server \;
  source-file tmux/.tmux.conf \; kill-server`
- `stow -n -v -d "$DOTFILES_DIR" -t ~` reports no conflicts
- `lazy-lock.json` is tracked in the dotfiles
- In both repos, no tracked file matches
  `id_ed25519|id_rsa|\.asc$|\.rev$|secring`, and none contains
  `BEGIN .*PRIVATE KEY`
- Every `PACKAGES` entry is a directory in the dotfiles checkout

**`make test`** (unit tests, takes seconds, changes nothing outside the
repo): `bats tests/unit`. bats-core is a Homebrew formula written in
bash, so it adds no language to the repo; it is in the Brewfile next to
shellcheck. One `.bats` file per script under test. Every test runs the
script as its own process, never sourced into the bats shell, because
bats runs under the first `bash` on PATH while the scripts target
`/bin/bash` 3.2, and that is the interpreter whose quirks the tests
exist to catch. Tests that run `bootstrap.sh` start it with `env -i`
and a scratch `HOME`, so a test can never touch the real home directory
or the real dotfiles clone. To call one function, a test sources
`bootstrap.sh` in a fresh `/bin/bash` with `BOOTSTRAP_SOURCE_ONLY=1`,
which makes the script return before it parses arguments; nothing else
sets that variable. What is covered:

- `tests/assert-idempotent.sh`: every line prefix it judges, the
  two-runs and incomplete-log cases, CRLF and carriage-return progress
  lines, a non-UTF-8 byte, and its usage errors.
- `bootstrap.sh`: argument parsing, the rerun hint in both the clone
  and curl forms, clone detection through a symlink, and the repo phase
  end to end against `file://` clones, including the clone-then-re-exec
  path that the VM test never takes (it rsyncs a clone in). Phases
  that need sudo or the network are left to the VM test.
- `tests/check.sh`: the key-material scan passes a clean fixture repo,
  fails one with a tracked key file or a tracked key block, and ignores
  an untracked key file, because only tracked files are scanned. The
  stow dry run passes a clean fixture, fails on a file that already
  exists in the home directory and on an absolute symlink in a package,
  and fails on any other non-zero stow exit, such as a missing package.
- `tests/test-vm.sh`: its preconditions, against a stub `tart`. Nothing
  boots.

**`make doctor`** (checks the machine; run by phase 11):

- Prints the commit and branch of both repos, and warns if the dotfiles
  HEAD isn't `DOTFILES_REF` (section 2).
- `brew bundle check` passes and every package is stowed.
- Secrets: `gpg -K $GPG_FPR` shows the key, the gpg-agent config
  matches its template, `ssh -T git@github.com` authenticates, and
  `pass ls` works.
- Apps: sesh, Hammerspoon and op are installed, and Hammerspoon is
  running.
- `zsh -i -c exit` writes nothing to stderr.
- The modifier map keys are present.
- Checks for skipped phases print `skip:` rather than failing; the
  finish phase passes the run's `--skip` list through to doctor.

**Pass criterion for every clean-machine run:** run the bootstrap a
second time. The second log must contain no `do:` lines and no
`FAILED`; every item line is `ok:` or `skip:`. If the second run
changes anything, the script isn't idempotent and that's a bug.

### 7.1 Quick: a new macOS user account

An admin account on this Mac. It tests stow, shell, secrets (with the
real 1Password), repos, editor and macos from an empty home directory,
which makes it the run that clears 5.0 step g. It can't test the
Homebrew install, because `/opt/homebrew` is shared and owned by the
main user, so run with `--skip homebrew,brew`. It also changes the
shared keyboard settings in `/Library`. Delete the account afterwards.

### 7.2 Full: `make test-vm` with Tart

Tart runs macOS VMs on Apple Silicon and is free for personal use. It
moved to OpenAI's tap in 2026: `brew trust --formula openai/tools/tart
openai/tools/softnet`, then `brew install openai/tools/tart`. Its
softnet dependency needs macOS 26; on an older host install with
`--ignore-dependencies` (softnet only serves isolated networking, which
this test does not use) and expect `brew upgrade` to ask again. Images
still come from `ghcr.io/cirruslabs/`. The VM gets a clean home
directory and a clean `/opt/homebrew`, and is thrown away afterwards.

- `tests/test-vm.sh` (`make test-vm`): clones a VM, copies this
  working tree in, runs the bootstrap twice over ssh, and asserts on
  the second log. Both runs must exit 0 and the VM must hold exactly
  two logs, so a run 1 that dies part way cannot pass. Deletes only
  the VM it created, by name, unless `KEEP_VM=1`; that happens from
  the EXIT trap, so an INT or TERM delivered to the script itself
  cleans up too and it still exits non-zero (`tart run` is a background
  job, and the trap's `tart stop` ends it whether or not the Ctrl-C
  reached it); a signal that only reaches a parent, as a CI cancel
  does, is another matter (7.3). Results land
  in `<RESULTS_DIR>/<ts>/` on the host, by default
  `~/Library/Logs/rolfed-bootstrap-vm/`, a sibling of the bootstrap's
  own log dir so nothing mistakes one for the other:
  `tart-run.log` (the VM console), `run1.out` and `run2.out` (each
  run's transcript) and `bootstrap/` (the guest's own logs). Run 2's
  log is found by the path its transcript names, not by sorting. Knobs:
  `TART_IMAGE`, `VM_NAME`, `KEEP_VM`, `BOOT_TIMEOUT`, `RESULTS_DIR`
  (CI points it at a per-job directory for upload), `TEST_DOTFILES`,
  `SKIP_PHASES` (default `secrets,repos`), `BOOTSTRAP_ARGS` (extra flags
  for both runs, e.g. `--only stow`) and `DOTFILES_REF`, which is
  forwarded to the guest.
- `tests/assert-idempotent.sh`: reads a bootstrap log and exits
  non-zero, listing the offending lines, if it finds any `do:` or
  `FAILED` line or an item line that isn't `ok:`/`skip:`.

```
IMAGE=${TART_IMAGE:-ghcr.io/cirruslabs/macos-sequoia-base:latest}
tart clone "$IMAGE" rolfe-test                # fails first if rolfe-test exists
tart run --no-graphics rolfe-test &           # trap EXIT stops and deletes it
until ip=$(tart ip rolfe-test 2>/dev/null); do sleep 5; done   # BOOT_TIMEOUT (600 s) spans this and ssh coming up
# Cirrus images ship admin/admin. One password login, driven by
# SSH_ASKPASS (SSH_ASKPASS_REQUIRE=force), appends a throwaway key to
# authorized_keys; everything after uses the key. Then `sudo -n true`
# is probed and the test stops with a clear message if it fails.
rsync -a ./ admin@"$ip":repos/rolfe_onboarding/   # includes .git, so phase 3 sees a clone
ssh admin@"$ip" 'cd ~/repos/rolfe_onboarding &&
  BOOTSTRAP_NONINTERACTIVE=1 ./bootstrap.sh --skip secrets,repos'   # run 1
ssh admin@"$ip" '... same command ...'                               # run 2
rsync -a admin@"$ip":Library/Logs/rolfed-bootstrap/ ~/Library/Logs/rolfed-bootstrap-vm/<ts>/bootstrap/
tests/assert-idempotent.sh <second log>
tart stop rolfe-test; tart delete rolfe-test
```

- **What is under test.** The local working tree of this repo (rsync,
  not GitHub), and the dotfiles cloned from GitHub at `DOTFILES_REF`.
  Uncommitted changes are committed inside the VM copy before run 1,
  because phase 3 warns about a dirty clone on every run and a `warn:`
  line fails the second-run assertion; the host tree is never touched,
  and the log's hash then names exactly the snapshot that ran. That
  commit exists only in the VM, so it is inspectable only with
  `KEEP_VM=1`; its hash is printed on the terminal and recorded in each
  bootstrap log's `ok: onboarding clone at` line.
  `TEST_DOTFILES=local` rsyncs the local dotfiles checkout instead, to
  test unpushed dotfiles changes. Testing the real curl one-liner needs
  a pushed `main`; it's a final check, not the inner loop.
- **Skipped phases.** `secrets` because the VM must never see the real
  vault, and `repos` because private clones need the SSH key. The
  Glove80 step skips itself in non-interactive mode, and `mas` doesn't
  run by default. Non-interactive preflight needs passwordless sudo
  for `admin`; the script probes it and stops with a message naming
  the image if it is missing, rather than enabling it itself.
- **Homebrew is already in the base image**, so phase 2 prints `ok:`
  there and isn't exercised. To exercise it, use the vanilla image
  (`TART_IMAGE=ghcr.io/cirruslabs/macos-sequoia-vanilla:latest`), which
  has no Homebrew. A new user account (7.1) does not exercise phase 2
  either; only the vanilla image or a truly fresh Mac does. Run vanilla
  before calling v1 done and after any change to phases 1-4.
- **Disk.** The base image measured 33 GB on disk under `~/.tart/cache`
  (a 50 GB virtual disk); expect the vanilla image to be similar, so
  both together need about 70 GB, plus whatever `brew bundle` writes
  into a clone. Clones are APFS copy-on-write and start cheap.
  `tart prune` reclaims old images.
- **Runtime**, measured on the first run (2026-12-11, phases 4 to 11
  still stubs): image pull about two hours on this connection, with
  several "network connection was lost" retries that recovered on their
  own; clone and boot to an IP 10 s; password login, key push and sudo
  probe 5 s; rsync 1 s; run 1 2 s and run 2 6 s; the whole target
  about 25 s.
  Run 1 will grow to 30-60 minutes once the brew phase exists, nearly
  all of it `brew bundle`. Replace these numbers after that lands.
- **Limits.** No Bluetooth, no App Store sign-in, no TCC grants, and
  macOS licensing allows at most two macOS VMs per host at once.

**Optional: exercising secrets in the VM.** Not implemented yet; the
design below is what it will do when a test vault exists. Uses a
1Password service account token (`OP_SERVICE_ACCOUNT_TOKEN`) scoped to
a test vault (e.g. `bootstrap-test`) holding a throwaway GPG key and
SSH key under the same item names. `test-vm.sh` sends the token over
the ssh session's stdin (never as an argument or file), sets
`OP_VAULT=bootstrap-test`, and drops `secrets` from `--skip`. `ssh -T`
passes only if the throwaway key is a read-only deploy key somewhere;
leave `PASS_REMOTE` unset.

> **Never the real vault.** The token must only ever grant the test
> vault. 1Password service accounts can't be granted the built-in
> Private vault, which helps, but don't rely on that alone: don't put
> real keys in the test vault, and don't reuse the token elsewhere.

### 7.3 Continuous integration

Workflows live under `.github/workflows/`, one file per job, because
the jobs have different triggers, trust models and runners, and a diff
to the one that reaches a real Mac should stand out in review. YAML is
the one file format here beyond bash, make and markdown: GitHub
Actions requires it, and the workflows hold no logic of their own.
Every step is one make target, so a failure reproduces locally with
the same command.

- **`check.yml`**, on every push and pull request. A GitHub-hosted
  `macos-15` runner checks out this repo and the dotfiles beside it,
  installs the lint tools with `brew install`, and runs `make check`
  and `make test`. Both repos are public, so no token is needed. It is
  not a clean-machine test and does not run the bootstrap: hosted
  images ship Homebrew and most of the Brewfile, so every phase would
  print `ok:` without doing the work. Third-party actions are pinned
  by commit, and the job's token is read-only.
- **`vm.yml`**, dispatched by hand (`workflow_dispatch`) until a runner
  is registered; the push trigger is O25. It runs `make test-vm` on a
  self-hosted runner labelled `self-hosted`, `macOS` and `tart`, with
  `RESULTS_DIR` under the runner's per-job temp directory, and uploads
  that directory as the artifact `vm-results-<attempt>` for 14 days
  whatever the outcome. The job token is read-only and is not written
  into the checkout, because the working tree, `.git` included, is
  rsynced into the VM. `KEEP_VM` is set to 0 in the step, so a runner's
  environment file cannot keep VMs. One run at a time, and a started
  run is never cancelled. A cancel or timeout sends SIGINT and then
  SIGTERM to the step's shell alone, not to the tree below it: the
  shell is waiting on `make` and dies without passing anything on, the
  script and its `tart run` are orphaned with the EXIT trap never
  run, and the runner's end-of-job sweep then SIGKILLs every process
  it started. The VM is left on disk, stopped, and the next run fails
  with "a VM named rolfe-test already exists". The fix is on the
  runner: `tart delete rolfe-test`. The partial results are still
  uploaded, because the upload step runs on cancel too. The
  150-minute timeout is a backstop against a hang, not a budget; it
  gets revisited when the phases are real and the run is measured.
  The VM test cannot run on GitHub-hosted runners: Apple's
  Virtualization framework does not nest, GitHub documents that
  limitation for its macOS runners, and the tracking issue
  (actions/runner-images 13505) was closed in January 2026 as not
  planned, with the maintainers saying the feature is unavailable to
  them.

**The runner.** Registering it is the owner's step, following GitHub's
self-hosted runner documentation; the registration token is used once
and stored nowhere. Everything below is a prerequisite or a choice
that is the owner's, listed so the registration is done with eyes
open.

- **Threat model first.** A pull request from a fork can add its own
  workflow file with `runs-on: [self-hosted, macOS, tart]`, and
  `pull_request` runs use the pull request's workflow files, so
  `vm.yml` not listening to `pull_request` protects nothing by itself.
  The repository setting "Require approval for all external
  contributors" gates every workflow run a fork pull request would
  start, including ones the pull request adds itself, so it is the
  main control, not a nicety, and the rule is: never approve a fork
  pull request run that touches `.github/`. Never use
  `pull_request_target` here.
- **A dedicated, non-admin macOS user account** for the runner, with
  nothing of the owner's in it: no keychain items, no `~/.ssh`, no
  1Password. Tart does not need admin.
- **An unlocked login keychain.** On macOS 15 and later Tart needs the
  account's `login.keychain` unlocked, which a logged-in GUI session
  gives for free: the runner is then a LaunchAgent in that account.
  Automatic login is unavailable with FileVault on, so on an encrypted
  Mac the account stays logged in behind fast user switching and the
  runner is down after a reboot until someone logs in again. Tart's
  FAQ describes unlocking the keychain from a terminal instead, for a
  headless setup, with the warning that it may stop working.
- **Tart and the image in that account.** `~/.tart` is per user, so
  this is a second 33 GB copy of the image unless both accounts share
  `TART_HOME`, which loosens the separation above. About 60 GB free.
  macOS allows two VMs per host across all users, so a `make test-vm`
  by hand or a kept VM in the owner's account plus a CI run uses both.
- **PATH.** `./config.sh` records the configuring shell's PATH in the
  runner's `.path` file, so configure from a login shell in which
  `brew shellenv` has run; otherwise the test stops at `FAILED: tart
  not found`, which is at least clear.
- **Artifacts** on a public repository can be downloaded by any
  signed-in GitHub user. They hold the VM console log, both transcripts
  and the guest's bootstrap logs; nothing secret, since the secrets
  phase is skipped.
- **Unpinned inputs.** The dotfiles come from GitHub `main` (at
  `DOTFILES_REF`) and the image from the `:latest` tag, so either can
  turn this workflow red without an onboarding commit. The log names
  the dotfiles ref, not its commit.

## 8. Failure modes and recovery

Every phase checks the real state before acting, so it is always safe
to rerun. The default recovery is to fix the cause, then run
`./bootstrap.sh --from <phase>`. The failure message prints that exact
command and the log path.

| Failure | Recovery |
|---------|----------|
| Homebrew install fails (network, CLT) | Rerun; the installer picks up where it stopped. If the CLT install stalls, run `xcode-select --install` by hand. |
| One cask fails in `brew bundle` | The rest still install. Fix the cause (often a pending macOS permission or a sudo timeout) and rerun `make brew`. If the cask is genuinely broken upstream, comment it out in a commit. |
| Stow conflict | The real files are in `~/.dotfiles-backup/<ts>/`. To undo: `stow -D <pkg>` and move them back. |
| Shell broken after stow | Open Terminal.app, run `/bin/bash`, then `git -C ~/rolfed_dotfiles checkout HEAD~1 -- zsh/...` per GITFLOW. |
| Repos out of step (a phase expects a dotfiles change that isn't there) | `make doctor` shows both commits. Update the dotfiles clone by hand, or set `DOTFILES_REF`, then rerun from the failed phase. |
| VM test left a VM behind | `tart list`, then `tart delete rolfe-test`. |
| Can't sign in to 1Password (no network, lost device) | Press `s` to skip phases 7-8; everything else finishes. Recovering the account itself uses 1Password's Emergency Kit. |
| GPG imported, SSH failed | Rerun `make secrets`. The import is skipped and SSH is retried. |
| SSH key mismatch | Never fixed automatically. Decide which key is current (see Rotation in section 5), delete the stale one, rerun. |
| Bad macOS default | `defaults delete <domain> <key>` (`macos.sh` echoes each key it writes), then log out. |
| Ghostty opens into a broken tmux | From Terminal.app, comment out `command` in the Ghostty config, fix tmux, then restore the line. |
| tmux restore misbehaves | Move `~/.local/share/tmux/resurrect/last` aside, and tmux starts clean. |
| Want everything gone | `make unstow` removes all links; brew packages stay. |

The script never does any of these destructive things:

- `git reset`
- `git pull` on a dirty tree
- delete user files (stow conflicts are moved, not deleted)
- overwrite an existing key
- `brew bundle cleanup --force`

## 9. Open questions

None. The three questions this section held were settled on 2026-12-11:

- Key repeat stays opt-in behind `BOOTSTRAP_KEY_REPEAT=1` (section 4.9).
- `repos.txt` starts with `ecocoach-api` only. Add lines as needed; the
  phase never touches directories that already exist.
- The public URL is `github.com/rolfed/rolfe_onboarding`.

## 10. Implementation order

Two commit lists, one per repo. **Cross-repo ordering:** dotfiles
pre-work (D1-D12) lands first, then onboarding scaffolding (O1-O8),
then unit tests and continuous integration (O9-O14), then the
onboarding phases (O15-O24). D13 and D14 are the exceptions: they land
after O24, because they point at targets and behavior that
must already exist and be tested.

`rolfed_dotfiles` commits follow its GITFLOW.md (`type(scope):
description`, with `Manual test:` and `Rollback:` lines) and go
straight to main. `rolfe_onboarding` commits follow this repo's
AGENTS.md; the summaries below are descriptions, not final subjects.

**`rolfed_dotfiles`:**

- D1 `config(nvim): remove rest.lua plugin`
- D2 `config(nvim): update obsidian plugin config`
- D3 `fix(nvim): track lazy-lock.json and drop its gitignore entry`
- D4 `refactor(nvim): remove dead java and jdtls config` (also the
  Java sections of CLAUDE.md)
- D5 `config(zsh): commit pending zshrc, zshenv and terminal changes`
- D6 `feat(ghostty): add ghostty stow package`
- D7 `refactor(ghostty): remove stray top-level .config duplicate`
- D8 `feat(scripts): add claude-account.sh` (after checking it for secrets)
- D9 `fix(zsh): load git and docker plugins in one assignment`
- D10 `fix(zsh): remove stale nvm, sdkman, pyenv and old-user paths`
- D11 `fix(zsh): initialize zoxide once at end of zshrc and guard sesh`
- D12 `feat(ssh): add ssh stow package and key gitignore safeguards`
- D13 `feat(ghostty): attach to tmux main session on launch` (after O24)
- D14 `docs: point README and CLAUDE.md at rolfe_onboarding` (after O24)

**`rolfe_onboarding`:**

- O1 Add the bootstrap architecture doc
- O2 Add a Brewfile captured from the current machine
- O3 Add the Makefile with the check target
- O4 Add sesh, hammerspoon, 1password, blueutil, mas and lua to the Brewfile
- O5 Add the phase runner, logging, flags, non-interactive mode,
  preflight and homebrew phases
- O6 Add the idempotency assertion script
- O7 Add the repo phase (self-clone, re-exec, dotfiles at
  `DOTFILES_REF`) and the brew phase
- O8 Add the Tart VM test and `make test-vm`, with unit tests for its
  preconditions
- O9 Add bats, `make test` and the unit tests for the idempotency
  assertion
- O10 Make `bootstrap.sh` sourceable behind an opt-in and unit test its
  functions and the repo phase, in both the clone and curl forms
- O11 Unit test the key-material scan in `tests/check.sh`
- O12 Add the hosted GitHub Actions workflow that runs `make check` and
  `make test`
- O13 Make the VM test's results directory overridable, for CI, and
  test that its cleanup runs on TERM
- O14 Add the VM test workflow for a self-hosted Mac runner, dispatch
  only, and document the runner (only after O8 has passed by hand)
- O15 Add the stow phase with real-dir creation and backups
- O16 Add the shell phase for oh-my-zsh, tpm and node
- O17 Add the gnupg templates, `secrets.env` and the secrets phase
- O18 Add the repos and editor phases
- O19 Add `macos.sh` with keyboard and Finder defaults and the opt-in
  key-repeat block
- O20 Add Glove80 pairing and the Hammerspoon login item
- O21 Add the doctor, brew-drift, unstow and mas targets
- O22 Add the finish phase and the manual checklist
- O23 Fixes from the new-user-account run (7.1), one commit per fix
- O24 Fixes from the vanilla-image VM run (7.2), one commit per fix
- O25 Trigger `vm.yml` on pushes to `main`, with `paths-ignore` for docs
  and `check.yml`, once the runner is registered and a dispatched run
  has passed on it

**Verification per commit.** D1-D12 predate `make check`, so each is
verified by its `Manual test:` line, and every zsh commit also by
`zsh -i -c exit 2>&1` printing nothing unexpected. Once O3 lands, run
`make check` over both repos and fix anything it finds in a dotfiles
commit before O15. From O3 on, `make check` must pass before every
commit in either repo, and from O9 on so must `make test`.

To test each phase commit, run that phase alone
(`./bootstrap.sh --only <phase>`) twice on this machine and pass the
second log to `tests/assert-idempotent.sh`. From O8 on, also run
`make test-vm` after each phase commit, so a failure points at one
commit. If the hour-long first run gets in the way, keep a post-brew
VM (`KEEP_VM=1`, then `tart clone rolfe-test rolfe-brewed`) and start
later runs from it with `TART_IMAGE=rolfe-brewed`; still do a full
vanilla run before O24.
