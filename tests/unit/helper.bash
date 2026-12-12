# shellcheck shell=bash
# Loaded by every file in this directory with `load helper`.
#
# The scripts under test are written for /bin/bash 3.2 (see bootstrap.sh),
# while bats itself runs under whatever bash is first on PATH. Every test
# therefore runs the script as a separate process so the shebang picks
# the interpreter, and never sources it into the bats shell.

REPO=$(cd "$(dirname "$BATS_TEST_FILENAME")/../.." && pwd)
export REPO
