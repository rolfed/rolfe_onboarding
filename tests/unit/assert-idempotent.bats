#!/usr/bin/env bats
# tests/assert-idempotent.sh judges a bootstrap log; these fixtures cover
# the line protocol it reads (docs/BOOTSTRAP.md section 7).

load helper

setup() {
  ASSERT=$REPO/tests/assert-idempotent.sh
  LOG=$BATS_TEST_TMPDIR/run.log
}

# A second-run log with nothing to do: one phase ok, one skipped.
write_clean_log() {
  printf 'bootstrap started 2026-01-01 00:00:00, log %s\n' "$LOG"
  printf '==> [1/11] preflight\nok: macOS 15.6\nok: arm64\ndone\n'
  printf '==> [7/11] secrets\nskip: secrets (--skip)\n'
  printf 'bootstrap finished, log %s\n' "$LOG"
} > "$LOG"

@test "a log with only ok and skip lines passes and is summarised" {
  write_clean_log
  run "$ASSERT" "$LOG"
  [ "$status" -eq 0 ]
  [ "$output" = "pass: 2 phases, 2 ok, 1 skip" ]
}

@test "a do: line fails and is reported with its line number" {
  write_clean_log
  printf 'do: install Homebrew\n' >> "$LOG"
  run "$ASSERT" "$LOG"
  [ "$status" -eq 1 ]
  [ "${lines[0]}" = "9: do: install Homebrew" ]
  [ "${lines[1]}" = "FAILED: 1 line(s) show the run changed something or failed" ]
}

@test "a warn: line fails" {
  write_clean_log
  printf 'warn: dotfiles clone has uncommitted changes\n' >> "$LOG"
  run "$ASSERT" "$LOG"
  [ "$status" -eq 1 ]
  [[ "$output" == *"9: warn: dotfiles clone"* ]]
}

@test "a FAILED line fails" {
  write_clean_log
  printf 'FAILED: sudo; rerun: ./bootstrap.sh --from preflight\n' >> "$LOG"
  run "$ASSERT" "$LOG"
  [ "$status" -eq 1 ]
  [[ "$output" == *"9: FAILED: sudo"* ]]
}

@test "every offending line is listed, not just the first" {
  write_clean_log
  printf 'do: one\nok: fine\ndo: two\n' >> "$LOG"
  run "$ASSERT" "$LOG"
  [ "$status" -eq 1 ]
  [ "${lines[0]}" = "9: do: one" ]
  [ "${lines[1]}" = "11: do: two" ]
  [[ "${lines[2]}" == "FAILED: 2 line(s)"* ]]
}

@test "tool output that merely looks like a prefix is ignored" {
  write_clean_log
  printf 'hint: Using master as the name\nfatal: not a repository\nWarning: something\n  do: indented is not ours\n' >> "$LOG"
  run "$ASSERT" "$LOG"
  [ "$status" -eq 0 ]
}

@test "a log holding two runs fails" {
  write_clean_log
  cat "$LOG" "$LOG" > "$LOG.two"
  run "$ASSERT" "$LOG.two"
  [ "$status" -eq 1 ]
  [[ "$output" == *"found 2 and 2"* ]]
}

@test "a log without a finished line fails" {
  write_clean_log
  sed '$d' "$LOG" > "$LOG.cut"
  run "$ASSERT" "$LOG.cut"
  [ "$status" -eq 1 ]
  [[ "$output" == *"found 1 and 0"* ]]
}

@test "an empty file fails as not a bootstrap log" {
  : > "$LOG"
  run "$ASSERT" "$LOG"
  [ "$status" -eq 1 ]
  [[ "$output" == *"found 0 and 0"* ]]
}

@test "a CRLF do: line is still flagged and reported without the carriage return" {
  write_clean_log
  printf 'do: install something\r\n' >> "$LOG"
  run "$ASSERT" "$LOG"
  [ "$status" -eq 1 ]
  [ "${lines[0]}" = "9: do: install something" ]
}

@test "a progress line overwritten with carriage returns is judged by its final text" {
  write_clean_log
  printf 'Downloading 10%%\rDownloading 100%%\rok: downloaded\n' >> "$LOG"
  run "$ASSERT" "$LOG"
  [ "$status" -eq 0 ]
  [ "$output" = "pass: 2 phases, 3 ok, 1 skip" ]
}

@test "a stray non-UTF-8 byte does not abort the scan under a UTF-8 locale" {
  # macOS awk aborts on an invalid byte under a UTF-8 locale and not under
  # C, so the locale is forced here or the test would depend on the shell.
  write_clean_log
  printf 'brew: caf\xff\n' >> "$LOG"
  run env LC_ALL=en_US.UTF-8 "$ASSERT" "$LOG"
  [ "$status" -eq 0 ]
  [ "$output" = "pass: 2 phases, 2 ok, 1 skip" ]
}

@test "no argument is a usage error" {
  run "$ASSERT"
  [ "$status" -eq 2 ]
  [[ "$output" == usage:* ]]
}

@test "two arguments are a usage error" {
  write_clean_log
  run "$ASSERT" "$LOG" "$LOG"
  [ "$status" -eq 2 ]
}

@test "a missing file exits 2" {
  run "$ASSERT" "$BATS_TEST_TMPDIR/absent.log"
  [ "$status" -eq 2 ]
  [[ "$output" == "cannot read"* ]]
}

@test "a directory exits 2" {
  run "$ASSERT" "$BATS_TEST_TMPDIR"
  [ "$status" -eq 2 ]
  [[ "$output" == "cannot read"* ]]
}
