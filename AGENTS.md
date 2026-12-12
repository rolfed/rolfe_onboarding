# AGENTS.md

Guidance for any coding agent working in this repository. Humans should
read it too. It follows the agents.md open format; Claude Code loads it
through CLAUDE.md.

## What this repository is

A single-command bootstrap for a new Apple Silicon Mac. It installs
Homebrew packages from a Brewfile, clones and links the dotfiles repo,
restores secrets from 1Password into pass, and applies a small set of
macOS defaults. The design is in `docs/BOOTSTRAP.md`. Read that before
changing any phase. Terms are defined in `GLOSSARY.md`.

Two repositories are involved. The ownership rule is one sentence: if
GNU Stow links it into the home directory, it lives in
`~/rolfed_dotfiles`; everything else lives here.

Status: design complete, implementation in progress. Section 10 of
`docs/BOOTSTRAP.md` is the ordered commit list. Pick the next unticked
item there rather than inventing scope.

## How to run

Fresh Mac, one command:

```
bash -c "$(curl -fsSL https://raw.githubusercontent.com/rolfed/rolfe_onboarding/main/bootstrap.sh)"
```

From a clone:

```
./bootstrap.sh                       # full run, idempotent
./bootstrap.sh --only stow           # one phase
./bootstrap.sh --from secrets        # resume after a failure
./bootstrap.sh --skip secrets,repos  # non-interactive runs
make check                           # lint the repo, no machine changes
make test                            # unit tests, no machine changes
make doctor                          # report machine state, no changes
make test-vm                         # clean-machine test in a Tart VM
```

The bootstrap pauses exactly once, for the 1Password sign-in. With
`BOOTSTRAP_NONINTERACTIVE=1` every pause is skipped and reported.

## Build and test commands

Run these before committing. They touch nothing outside the repo.

```
make check
make test
```

`make check` runs shellcheck on every script, `zsh -n` on shell
snippets, `bash -n` on bootstrap.sh, a stow dry run against the
dotfiles, and a scan for private key material. `make test` runs the
bats unit tests under `tests/unit`; each test runs the script under
test as its own process with a scratch `HOME`, never against the real
one. A commit that fails either is not ready.

`make test-vm` is the real test. It needs Tart and about 60 GB of disk.
Run it before merging any change to a phase. It passes only when a
second run of the bootstrap prints `ok:` lines and no `do:` lines.

## Rules for scripts

- Every phase checks real machine state before acting. No marker files.
- Every action prints `ok: <what was already true>`, `do: <what is changing>`, or `skip: <what was skipped and why>`.
- Running the bootstrap twice must change nothing the second time.
- `set -euo pipefail` at the top of every bash script. Quote every expansion.
- Absolute paths for Homebrew binaries where PATH is not guaranteed, for
  example `/opt/homebrew/bin/tmux` in the Ghostty config.
- Never pull, reset, or overwrite an existing clone or an existing key.
  Warn and move on.
- Secrets travel only through pipes and process substitution. No temp
  files, no echo, no `set -x` in the secrets phase.
- Nothing in this repository ever contains a private key, a passphrase,
  a token, or an `op://` reference to anything other than the two items
  named in `docs/BOOTSTRAP.md` section 5.
- Prefer deleting over keeping a fallback. If a phase is replaced, remove
  the old one in the same commit.

## Code style

- Bash for scripts, Make for entry points, Markdown for docs, bats for
  unit tests (it is bash), and YAML only under `.github/workflows`,
  because GitHub Actions requires it; a workflow step calls one make
  target and holds no logic of its own. No other languages without a
  documented reason.
- Functions are named for the phase they implement. One phase, one
  function, one place.
- Comments explain why, never what. No decorative dividers.
- No emojis anywhere in the repo.
- Keep `docs/BOOTSTRAP.md` true. When a script changes behaviour, update
  the doc in the same commit.

## Commit guidelines

- Summary line is a plain English sentence, 72 characters or fewer, no
  prefix, no trailing punctuation. `Add the stow phase`, not
  `feat(stow): add phase`.
- Blank line, then a body wrapped at 72 columns when the change needs
  explaining. Say why.
- One logical change per commit. Refactors and features are separate
  commits.
- Each commit should leave `make check` and `make test` passing.
- Commits to `~/rolfed_dotfiles` follow that repo's own GITFLOW.md,
  which uses conventional-commit prefixes. Do not mix the two styles.

## Security

- The only interactive secret step is the 1Password sign-in. Do not add
  others, and do not automate it with a stored password.
- A 1Password service account token may be used for `make test-vm`
  only, scoped to a test vault, never the real one.
- `make check` fails if it finds a key block, a token, or an exported
  GPG key anywhere in the tree. Do not weaken that scan.
- Scripts never run as root. They ask for sudo once in preflight.

## What agents should not do here

- Do not edit `~/rolfed_dotfiles` from this repository's tasks without
  saying so explicitly in the summary. It is a separate repo with
  separate commits.
- Do not install or remove software on the current machine to test a
  change. Use `make test-vm` or a fresh macOS user account.
- Do not add Nix, Ansible, or any other configuration manager. That
  decision is recorded in `docs/BOOTSTRAP.md` section 1.
- Do not re-decide questions answered in `docs/BOOTSTRAP.md`. Open
  questions are listed in its section 9; ask the owner about those.
