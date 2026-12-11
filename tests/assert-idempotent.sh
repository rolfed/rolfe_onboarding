#!/bin/bash
# Asserts that a bootstrap log is from a run that changed nothing: the pass
# criterion for a second run in docs/BOOTSTRAP.md section 7.
#
# Usage: tests/assert-idempotent.sh <log>
# Exit 0 when the run was idempotent, 1 when it was not, 2 on bad input.
set -euo pipefail

if [[ $# -ne 1 ]]; then
  echo "usage: $0 <bootstrap log>" >&2
  exit 2
fi
log=$1
if [[ ! -f "$log" || ! -r "$log" ]]; then
  echo "cannot read $log" >&2
  exit 2
fi

# Only bootstrap's own prefixes are judged. Tool output is interleaved
# unprefixed, and git and brew print their own "hint:", "fatal:" and
# "Warning:" lines, so a generic "<word>:" match would be wrong both ways.
# Progress output can leave a partial line ending in \r, so each line is
# reduced to the text after its last \r before matching, after dropping a
# trailing \r so a CRLF line is not emptied. The locale is pinned because
# a stray non-UTF-8 byte from tool output aborts awk under a UTF-8 locale.
LC_ALL=C awk '
  { sub(/\r$/, ""); sub(/.*\r/, "") }
  /^bootstrap started /  { started++ }
  /^bootstrap finished/  { finished++ }
  /^==> /                { phases++ }
  /^ok: /                { oks++ }
  /^skip: /              { skips++ }
  /^do: / || /^warn: / || /^FAILED/ {
    offending++
    printf "%d: %s\n", NR, $0
  }
  END {
    if (started != 1 || finished != 1) {
      printf "FAILED: expected one started and one finished line, found %d and %d; log is incomplete, not a bootstrap log, or holds two runs\n", started, finished
      exit 1
    }
    if (offending) {
      printf "FAILED: %d line(s) show the run changed something or failed\n", offending
      exit 1
    }
    printf "pass: %d phases, %d ok, %d skip\n", phases, oks, skips
  }
' "$log"
