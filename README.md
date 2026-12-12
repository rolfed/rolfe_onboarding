# rolfe_onboarding

One command sets up a new Mac the way I work: Homebrew packages, dotfiles,
Neovim, tmux with session persistence, Insomnia, keyboard settings, and
secrets restored from 1Password into pass.

Status: design complete, implementation in progress. The design is
`docs/BOOTSTRAP.md`. Until the scripts land, the commands below describe
the target, not something you can run today.

## Running it on a fresh Mac

1. Finish the macOS setup assistant and sign in as an admin user.
2. Open Terminal and run:

   ```
   bash -c "$(curl -fsSL https://raw.githubusercontent.com/rolfed/rolfe_onboarding/main/bootstrap.sh)"
   ```

3. When asked, sign in to 1Password in the app that just opened. That
   is the only pause.
4. When the run finishes, work through the printed checklist. It
   covers the things a script cannot do: Apple ID, privacy permissions
   for Hammerspoon and the terminal, Insomnia login, pairing the Glove80.

A full run takes about twenty minutes on a fast connection, most of it
Homebrew downloads. Xcode is not included; run `make mas` after signing
in to the App Store if you want it.

## Running it again

The bootstrap is idempotent. Run it any time to bring a machine back
in line; a run that changes nothing prints only `ok:` and `skip:` lines.

```
./bootstrap.sh                       # everything
./bootstrap.sh --only brew           # one phase
./bootstrap.sh --from secrets        # resume after a failure
./bootstrap.sh --skip secrets,repos  # leave secrets alone
make doctor                          # report, change nothing
```

If a phase fails, the last line names it and the exact `--from` command
to resume. Logs are in `~/Library/Logs/rolfed-bootstrap/`.

## Phases

| Phase | What it does |
|-------|--------------|
| preflight | Checks for Apple Silicon, admin user, asks for sudo once |
| homebrew | Installs Homebrew and the Xcode command line tools |
| repo | Clones this repo and `~/rolfed_dotfiles` over HTTPS |
| brew | `brew bundle` from the Brewfile |
| stow | Links dotfiles into the home directory |
| shell | oh-my-zsh, tmux plugin manager and plugins, Node LTS |
| secrets | 1Password sign-in, GPG key import, SSH key, password store clone |
| repos | Clones the project repositories listed in `bootstrap/repos.txt` |
| editor | Restores Neovim plugins from the lock file |
| macos | Defaults, Dock, Glove80 keyboard settings |
| finish | Runs `make doctor` and prints the manual checklist |

## Developing

```
make check     # shellcheck, syntax checks, stow dry run, key scan
make test      # unit tests (bats), nothing outside the repo is touched
make test-vm   # full clean-machine test in a Tart VM, about 60 GB disk
```

GitHub Actions runs `make check` and `make test` on every push, and
`make test-vm` on a self-hosted Mac when dispatched by hand; see
`docs/BOOTSTRAP.md` section 7.3 for that runner.

Read `AGENTS.md` for the rules, `GLOSSARY.md` for the terms, and
`docs/BOOTSTRAP.md` for the design. Dotfiles themselves live in
`~/rolfed_dotfiles` and have their own repository and workflow.
