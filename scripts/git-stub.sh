#!/bin/bash
# Stub `git` for the script tests. It answers like git and fails on purpose:
#
#   STUB_GIT_ROOT           the path that `rev-parse --show-toplevel` prints
#   STUB_GIT_FAIL=root      `rev-parse --show-toplevel` prints that path, then exits 42
#   STUB_GIT_FAIL=ls-files  `ls-files -z` prints README.md and a NUL, then exits 42
#
# Every other command goes to the real git named in STUB_GIT_REAL.

set -euo pipefail

case "${1-} ${2-}" in
  "rev-parse --show-toplevel")
    printf '%s\n' "${STUB_GIT_ROOT:?STUB_GIT_ROOT must name the repository root}"
    [[ "${STUB_GIT_FAIL-}" == "root" ]] && exit 42
    exit 0
    ;;
  "ls-files -z")
    [[ "${STUB_GIT_FAIL-}" == "ls-files" ]] && printf 'README.md\0' && exit 42
    ;;
  *) ;;
esac
exec "${STUB_GIT_REAL:?STUB_GIT_REAL must name the real git}" "$@"
