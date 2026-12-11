@AGENTS.md

## Claude Code

- Load the `alexanderguy-skills:style` and `alexanderguy-skills:philosophy`
  skills before writing or reviewing anything here.
- Design changes go through the `greybeard` agent for review before
  implementation. Implementation follows the `implement` skill.
- Verify the working directory is inside this git repository before
  acting. This repo and `~/rolfed_dotfiles` are separate; a change that
  touches both needs two commits and a note in the summary.
- When a phase fails on a real machine, read the log under
  `~/Library/Logs/rolfed-bootstrap/` before proposing a fix.
