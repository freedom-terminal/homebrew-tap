#!/bin/bash
# Stub `git` for the script tests. It answers like git and fails on purpose:
#
#   STUB_GIT_ROOT           the path that `rev-parse --show-toplevel` prints
#   STUB_GIT_FAIL=root      `rev-parse --show-toplevel` prints that path, then fails
#   STUB_GIT_FAIL=ls-files  `ls-files -z` prints each path in STUB_GIT_LIST with a
#                           NUL after it, then fails
#   STUB_GIT_LIST           the paths, one per line, as plain text with no escapes;
#                           an empty line is no path, so unset, empty or a final
#                           newline prints nothing more
#   STUB_GIT_STATUS         the status of the failure; a failure needs it
#
# Every other command goes to the real git named in STUB_GIT_REAL.

set -euo pipefail

case "${1-} ${2-}" in
  "rev-parse --show-toplevel")
    printf '%s\n' "${STUB_GIT_ROOT:?STUB_GIT_ROOT must name the repository root}"
    if [[ "${STUB_GIT_FAIL-}" == "root" ]]
    then
      exit "${STUB_GIT_STATUS:?STUB_GIT_STATUS must name the failure status}"
    fi
    exit 0
    ;;
  "ls-files -z")
    if [[ "${STUB_GIT_FAIL-}" == "ls-files" ]]
    then
      status="${STUB_GIT_STATUS:?STUB_GIT_STATUS must name the failure status}"
      while IFS= read -r path
      do
        if [[ -n "${path}" ]]
        then
          printf '%s\0' "${path}"
        fi
      done <<<"${STUB_GIT_LIST-}"
      exit "${status}"
    fi
    ;;
  *) ;;
esac
exec "${STUB_GIT_REAL:?STUB_GIT_REAL must name the real git}" "$@"
