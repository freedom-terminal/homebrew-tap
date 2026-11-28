#!/bin/bash
# Tests for dispatch-bump-tests.sh. Runs the script against the stub `gh` in
# dispatch-bump-tests-gh-stub.sh, which returns canned pull requests and
# workflow runs and records every dispatch.
#
# Usage: scripts/dispatch-bump-tests-test.sh

set -euo pipefail

scripts="$(cd "$(dirname "$0")" && pwd)"
script="${scripts}/dispatch-bump-tests.sh"
work="$(mktemp -d)"
trap 'rm -rf "${work}"' EXIT

mkdir -p "${work}/bin"
cp "${scripts}/dispatch-bump-tests-gh-stub.sh" "${work}/bin/gh"
chmod +x "${work}/bin/gh"

failures=0

# Runs the script with the given pull requests and tested commits, then
# compares the recorded dispatches with the expected ones.
check() {
  local name="$1"
  local prs="$2"
  local tested="$3"
  local expected="$4"
  local log="${work}/${name}.log"
  local status=0
  : >"${log}"

  STUB_PRS="${prs}" STUB_TESTED_SHAS="${tested}" STUB_LOG="${log}" PATH="${work}/bin:${PATH}" "${script}" >/dev/null || status="$?"
  if [[ "${status}" -ne 0 ]]
  then
    echo "FAIL ${name}: script exited with status ${status}"
    failures=$((failures + 1))
    return
  fi

  local actual
  actual="$(cat "${log}")"
  if [[ "${actual}" == "${expected}" ]]
  then
    echo "PASS ${name}"
  else
    echo "FAIL ${name}: expected [${expected}] got [${actual}]"
    failures=$((failures + 1))
  fi
}

check "no open pull requests" '[]' '' ''

check "every bump pull request already tested" \
  '[{"headRefName":"bump-koegaki-1.13.13-47","headRefOid":"aaa111"}]' \
  'aaa111' \
  ''

check "only untested bump branches start the tests" \
  '[{"headRefName":"bump-koegaki-1.13.13-47","headRefOid":"aaa111"},
    {"headRefName":"bump-gamendori-1.8-11","headRefOid":"bbb222"},
    {"headRefName":"fix-readme","headRefOid":"ccc333"}]' \
  'aaa111' \
  'tests.yml bump-gamendori-1.8-11'

check "two untested bump branches both start" \
  '[{"headRefName":"bump-koegaki-1.13.13-47","headRefOid":"aaa111"},
    {"headRefName":"bump-gamendori-1.8-11","headRefOid":"bbb222"}]' \
  '' \
  'tests.yml bump-koegaki-1.13.13-47
tests.yml bump-gamendori-1.8-11'

# A failed pull request listing must fail the run, not pass silently.
status=0
STUB_PR_LIST_FAILS=1 STUB_PRS='[]' STUB_LOG="${work}/fails.log" PATH="${work}/bin:${PATH}" "${script}" >/dev/null 2>&1 || status="$?"
if [[ "${status}" -eq 0 ]]
then
  echo "FAIL pull request listing error: script exited 0"
  failures=$((failures + 1))
else
  echo "PASS pull request listing error stops the script"
fi

if [[ "${failures}" -gt 0 ]]
then
  echo "${failures} failed"
  exit 1
fi
echo "all passed"
