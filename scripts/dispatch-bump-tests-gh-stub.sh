#!/bin/bash
# Stub `gh` for dispatch-bump-tests-test.sh. Answers from environment variables
# and records every dispatch in STUB_LOG.
#
#   STUB_PULLS_PAGE1, STUB_PULLS_PAGE2  open pull requests, one JSON array per
#                                       page; only `--paginate` returns page 2
#   STUB_PULLS_FAIL=1                   the pull request listing fails
#   STUB_RUNS                           "sha:status:conclusion[:page]" entries;
#                                       page 2 only comes with `--paginate`
#   STUB_RUNS_FAIL                      head commits whose run listing fails
#   STUB_DISPATCH_FAIL                  branches whose dispatch fails
#   STUB_MOVED                          "number:sha" heads reported after dispatch
#   STUB_HEAD_FAIL                      pull requests whose head lookup fails

set -euo pipefail

# Prints one page of workflow runs for a head commit as the REST API does.
runs_page() {
  local commit="$1"
  local page="$2"
  local runs='[]'
  for run in ${STUB_RUNS:-}
  do
    IFS=':' read -r sha status conclusion run_page <<<"${run}"
    [[ "${sha}" == "${commit}" && "${run_page:-1}" == "${page}" ]] || continue
    runs="$(jq -c --arg s "${status}" --arg c "${conclusion}" '. + [{status: $s, conclusion: $c}]' <<<"${runs}")"
  done
  jq -c '{workflow_runs: .}' <<<"${runs}"
}

paginate=''
if [[ "$1 $2" == "api --paginate" ]]
then
  paginate=1
  set -- api "${@:3}"
fi

case "$1" in
  api)
    path="$2"
    if [[ "${path}" == *"/actions/workflows/"* ]]
    then
      commit="${path##*head_sha=}"
      commit="${commit%%&*}"
      [[ " ${STUB_RUNS_FAIL:-} " == *" ${commit} "* ]] && exit 1
      runs_page "${commit}" 1
      [[ -n "${paginate}" ]] && runs_page "${commit}" 2
      exit 0
    fi
    if [[ "${path}" == *"/pulls?"* ]]
    then
      [[ "${STUB_PULLS_FAIL:-}" == "1" ]] && exit 1
      printf '%s\n' "${STUB_PULLS_PAGE1:-[]}"
      [[ -n "${paginate}" ]] && printf '%s\n' "${STUB_PULLS_PAGE2:-[]}"
      exit 0
    fi
    number="${path##*/}"
    [[ " ${STUB_HEAD_FAIL:-} " == *" ${number} "* ]] && exit 1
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
  workflow)
    [[ " ${STUB_DISPATCH_FAIL:-} " == *" $5 "* ]] && exit 1
    echo "$3 $5" >>"${STUB_LOG:?STUB_LOG must name the dispatch log}"
    ;;
  *)
    echo "unexpected gh call: $*" >&2
    exit 1
    ;;
esac
