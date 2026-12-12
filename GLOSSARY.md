# Glossary

Terms used across this repository and `docs/BOOTSTRAP.md`. Keep entries
short and alphabetical. Add a term when it appears in two or more files.

**1Password** The vault that holds the root of trust: the GPG private
key, its passphrase, and the SSH key. It holds nothing else for this
project. See *pass*.

**bats** The Bash Automated Testing System (Homebrew formula
`bats-core`). `make test` runs the `.bats` files under `tests/unit`.
Written in bash, so it adds no language to the repo.

**Bootstrap** The whole run of `bootstrap.sh` from a bare Mac to a
working machine. Also the script itself.

**Brewfile** The declarative list of Homebrew formulae, casks, and fonts
that `brew bundle` installs. `Brewfile.mas` is the optional App Store
list.

**brew bundle** The Homebrew subcommand that installs a Brewfile and, with
`check`, reports whether the machine matches it.

**Cask** A Homebrew package for a GUI application or font. A *formula* is
a command-line package.

**Clean-machine test** Running the bootstrap on a Mac that has never seen
it: a Tart VM or a fresh macOS user account. The only test that proves
the bootstrap works. An untested bootstrap is a guess.

**Continuum** The tmux plugin that saves session state every fifteen
minutes and restores it when the tmux server starts. Depends on
*resurrect*.

**Doctor** `make doctor`. Reports the state of the current machine
against what the bootstrap expects. Changes nothing.

**Dotfiles repo** `~/rolfed_dotfiles`, the GNU Stow repository of shell,
editor, and terminal configuration. Cloned by the bootstrap, never
owned by it. See *ownership rule*.

**DOTFILES_REF** The branch or tag of the dotfiles repo the bootstrap
checks out. Defaults to `main`. The mitigation for version skew between
the two repos.

**Folding** Stow's habit of replacing an entire directory with a single
symlink when it owns every file inside it. Dangerous for `~/.ssh` and
`~/.gnupg`, so the bootstrap creates those as real directories first.

**Ghostty auto-attach** The Ghostty config line that starts tmux on
launch so *continuum* can restore sessions after a reboot.

**GitHub Actions** GitHub's CI service. `check.yml` runs `make check`
and `make test` on a hosted Mac on every push; `vm.yml` runs
`make test-vm` on a *self-hosted runner*, because hosted runners cannot
nest virtual machines.

**Glove80** The MoErgo split keyboard, running ZMK firmware over
Bluetooth. Its keymap lives in the firmware. The bootstrap only sets the
macOS keyboard type and modifier mapping for it.

**GPG root key** The one GPG private key that decrypts the *password
store*. It never lives in any repository. It moves between machines only
through *1Password*.

**Hammerspoon** The macOS automation app that holds window-management
keybindings. Config is a stow package in the dotfiles repo.

**Idempotent** Safe to run again. A second run of any phase must print
only `ok:` and `skip:` lines and change nothing.

**Insomnia Git Sync** Insomnia's feature for storing an API workspace as
YAML in a git repository. The workspaces live in the project repos, not
in dotfiles. Private environments are excluded from sync and hold
secrets.

**Lazy** The Neovim plugin manager. `lazy-lock.json` pins plugin
versions and must be tracked in the dotfiles repo so a new machine
restores the same set.

**Manual checklist** The list the bootstrap prints at the end of things
macOS or a vendor will not let a script do: Apple ID sign-in, privacy
permissions, Insomnia login, Glove80 pairing.

**mas** The Mac App Store command-line client. Cannot sign in on current
macOS, so the App Store phase is optional and runs after a manual
sign-in.

**Mason** The Neovim tool that installs language servers, debuggers, and
formatters on first launch. Not driven by the bootstrap.

**Non-interactive** `BOOTSTRAP_NONINTERACTIVE=1`. Every pause is skipped
and reported instead of waiting. Used by `make test-vm`.

**ok: / do: / skip:** The three line prefixes every phase prints. `ok:` means the
state was already correct. `do:` means the phase changed something. `skip:` means an interactive or optional step was passed over and why.

**op** The 1Password command-line client, installed from the
`1password-cli` cask. `op read op://Vault/Item/field` is the only way
secrets enter the bootstrap.

**Ownership rule** If Stow links it into the home directory, it lives in
the dotfiles repo. Everything else lives in this repo.

**pass** The standard Unix password manager. The working secret store for
everything: API keys, tokens, Insomnia environment values. Encrypted
with the *GPG root key*, synced through a private git repo.

**Password store** `~/.password-store`, the git repository that *pass*
reads and writes.

**Phase** One named step of the bootstrap with one function, one state
check, and one responsibility. Phases run in a fixed order and can be
selected with `--only`, `--from`, and `--skip`.

**Preflight** The first phase. Checks the machine is a supported Mac,
the user is an admin and not root, and asks for sudo once.

**Resurrect** The tmux plugin that saves and restores windows, panes, and
pane contents. *Continuum* automates it.

**Self-hosted runner** A Mac the owner runs the GitHub Actions runner
agent on, in a dedicated user account, so `vm.yml` can boot Tart VMs.
Its setup and the fork pull request threat are in `docs/BOOTSTRAP.md`
section 7.3.

**Service account** A 1Password credential for scripts, used through
`OP_SERVICE_ACCOUNT_TOKEN`. Permitted only for `make test-vm` against a
test vault.

**sesh** The tmux session manager bound to Ctrl-F in zsh. Installed from
Homebrew.

**Stow** GNU Stow, which symlinks files from a *stow package* into the
home directory.

**Stow package** A top-level directory in the dotfiles repo, such as
`nvim` or `tmux`, whose contents mirror the home directory layout.

**Tart** The macOS virtualisation tool used by `make test-vm` to run a
fresh macOS image for the *clean-machine test*.

**TPM** The tmux plugin manager, cloned to `~/.tmux/plugins/tpm`. Its
`install_plugins` script fetches every plugin the tmux config lists.

**tmuxinator** A tool that creates tmux sessions from YAML layouts. Its
configs are a stow package.
