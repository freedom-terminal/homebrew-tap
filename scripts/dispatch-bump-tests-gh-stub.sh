#!/bin/bash
# Stub `gh` for dispatch-bump-tests-test.sh. Prints the canned pull requests and
# workflow runs given in environment variables and records every dispatch.

set -euo pipefail

case "$1 $2" in
  "pr list")
    [[ "${STUB_PR_LIST_FAILS:-}" == "1" ]] && exit 1
    printf '%s\n' "${STUB_PRS}"
    ;;
  "run list")
    commit=''
    while [[ $# -gt 0 ]]
    do
      if [[ "$1" == "--commit" ]]
      then
        commit="$2"
      fi
      shift
    done
    if [[ " ${STUB_TESTED_SHAS:-} " == *" ${commit} "* ]]
    then
      printf '[{"databaseId":1}]\n'
    else
      printf '[]\n'
    fi
    ;;
  "workflow run")
    echo "$3 $5" >>"${STUB_LOG}"
    ;;
  *)
    echo "unexpected gh call: $*" >&2
    exit 1
    ;;
esac
