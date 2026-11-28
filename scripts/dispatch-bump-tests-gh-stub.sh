#!/bin/bash
# Stub `gh` for dispatch-bump-tests-test.sh. Answers from environment variables
# and records every dispatch in STUB_LOG.
#
#   STUB_PULLS_PAGE1, STUB_PULLS_PAGE2  open pull requests, one JSON array per
#                                       page; only `--paginate` returns page 2
#   STUB_PULLS_FAIL=1                   the pull request listing fails
#   STUB_RUNS                           "sha:status:conclusion" entries
#   STUB_RUNS_FAIL                      head commits whose run listing fails
#   STUB_DISPATCH_FAIL                  branches whose dispatch fails
#   STUB_MOVED                          "number:sha" heads reported after dispatch

set -euo pipefail

contains() {
  [[ " $1 " == *" $2 "* ]]
}

case "$1 $2" in
  "api --paginate")
    [[ "${STUB_PULLS_FAIL:-}" == "1" ]] && exit 1
    printf '%s\n' "${STUB_PULLS_PAGE1:-[]}" "${STUB_PULLS_PAGE2:-[]}"
    ;;
  "api repos/"*)
    path="$2"
    if [[ "${path}" == *"/pulls?"* ]]
    then
      [[ "${STUB_PULLS_FAIL:-}" == "1" ]] && exit 1
      printf '%s\n' "${STUB_PULLS_PAGE1:-[]}"
      exit 0
    fi
    number="${path##*/}"
    for moved in ${STUB_MOVED:-}
    do
      if [[ "${moved%%:*}" == "${number}" ]]
      then
        printf '{"head":{"sha":"%s"}}\n' "${moved#*:}"
        exit 0
      fi
    done
    printf '%s\n' "${STUB_PULLS_PAGE1:-[]}" "${STUB_PULLS_PAGE2:-[]}" |
      jq -c --argjson n "${number}" '.[] | select(.number == $n) | {head: {sha: .head.sha}}'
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
    contains "${STUB_RUNS_FAIL:-}" "${commit}" && exit 1
    runs='[]'
    for run in ${STUB_RUNS:-}
    do
      IFS=':' read -r sha status conclusion <<<"${run}"
      [[ "${sha}" == "${commit}" ]] || continue
      runs="$(jq -c --arg s "${status}" --arg c "${conclusion}" '. + [{status: $s, conclusion: $c}]' <<<"${runs}")"
    done
    printf '%s\n' "${runs}"
    ;;
  "workflow run")
    contains "${STUB_DISPATCH_FAIL:-}" "$5" && exit 1
    echo "$3 $5" >>"${STUB_LOG}"
    ;;
  *)
    echo "unexpected gh call: $*" >&2
    exit 1
    ;;
esac
