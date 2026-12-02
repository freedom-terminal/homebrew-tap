#!/bin/bash
# Stub `git` for the script tests. It answers like git and fails on purpose:
#
#   STUB_GIT_ROOT           the path that `rev-parse --show-toplevel` prints
#   STUB_GIT_FAIL=root      `rev-parse --show-toplevel` prints that path, then fails
#   STUB_GIT_FAIL=ls-files  `ls-files -z` prints STUB_GIT_LIST, then fails
#   STUB_GIT_LIST           the listing, with backslash escapes such as \0 for a
#                           NUL; unset or empty prints nothing
#   STUB_GIT_STATUS         the status of a failure; it defaults to 42
#
# Every other command goes to the real git named in STUB_GIT_REAL.

set -euo pipefail

status="${STUB_GIT_STATUS:-42}"
case "${1-} ${2-}" in
  "rev-parse --show-toplevel")
    printf '%s\n' "${STUB_GIT_ROOT:?STUB_GIT_ROOT must name the repository root}"
    [[ "${STUB_GIT_FAIL-}" == "root" ]] && exit "${status}"
    exit 0
    ;;
  "ls-files -z")
    if [[ "${STUB_GIT_FAIL-}" == "ls-files" ]]
    then
      printf '%b' "${STUB_GIT_LIST-}"
      exit "${status}"
    fi
    ;;
  *) ;;
esac
exec "${STUB_GIT_REAL:?STUB_GIT_REAL must name the real git}" "$@"
