#!/bin/bash
# Tests for dispatch-bump-tests.sh. Runs the script against the stub `gh` in
# dispatch-bump-tests-gh-stub.sh, which answers from STUB_* variables and
# records every dispatch.
#
# Usage: scripts/dispatch-bump-tests-test.sh

set -euo pipefail
# cd runs inside command substitutions below; a CDPATH from the caller would
# make it print the folder and name another one.
unset CDPATH
# No stub setting may come from the caller: each case names the ones it uses.
unset "${!STUB_@}"

scripts="$(cd -P -- "$(dirname -- "$0")" && pwd -P)"
script="${scripts}/dispatch-bump-tests.sh"
work="$(mktemp -d)"
# On bash 3.2 a stop by set -u runs the EXIT trap with the status of the last
# command before it, which is 0 after a success, so the trap exits 1 when that
# status is 0 and the script did not reach its end and set finished there. A
# cleanup that fails changes no status.
finished=""
on_exit()
{
  local exit_status="$1"
  rm -rf "${work}" || true
  if [[ "${exit_status}" -eq 0 && -z "${finished}" ]]
  then
    exit_status=1
  fi
  exit "${exit_status}"
}
trap 'on_exit "$?"' EXIT

mkdir -p "${work}/bin"
cp "${scripts}/dispatch-bump-tests-gh-stub.sh" "${work}/bin/gh"
chmod +x "${work}/bin/gh"

repo="freedom-terminal/homebrew-tap"
failures=0

# Sets pr_json to one open pull request as JSON: number, branch, head commit,
# author and the repository that holds the branch. The last two arguments are
# optional and default to the bot and this repository. It sets
# a variable rather than printing, so no caller needs a command substitution,
# where bash would run it without set -e.
pr()
{
  local number="$1"
  local branch="$2"
  local sha="$3"
  local login="${4:-github-actions[bot]}"
  local head_repo="${5:-${repo}}"
  printf -v pr_json '{"number":%s,"user":{"login":"%s"},"head":{"ref":"%s","sha":"%s","repo":{"full_name":"%s"}},"base":{"repo":{"full_name":"%s"}}}' \
    "${number}" "${login}" "${branch}" "${sha}" "${head_repo}" "${repo}"
}

# Runs the script with the STUB_* values visible here, then checks its exit
# status, the recorded dispatches and, when given, a line of its output.
run_case()
{
  local name="$1"
  local expected_status="$2"
  local expected_dispatches="$3"
  local expected_output="${4:-}"
  local log="${work}/case.log"
  local output="${work}/case.out"
  local status=0
  : >"${log}"

  GH_REPO="${repo}" STUB_LOG="${log}" PATH="${work}/bin:${PATH}" STUB_PULLS_PAGE1="${STUB_PULLS_PAGE1:-[]}" STUB_PULLS_PAGE2="${STUB_PULLS_PAGE2:-[]}" STUB_PULLS_FAIL="${STUB_PULLS_FAIL:-}" STUB_RUNS="${STUB_RUNS:-}" STUB_RUNS_FAIL="${STUB_RUNS_FAIL:-}" STUB_DISPATCH_FAIL="${STUB_DISPATCH_FAIL:-}" STUB_MOVED="${STUB_MOVED:-}" STUB_HEAD_FAIL="${STUB_HEAD_FAIL:-}" "${script}" >"${output}" 2>&1 || status="$?"

  local problems=''
  if [[ "${status}" -ne "${expected_status}" ]]
  then
    problems+=" exit ${status}, expected ${expected_status};"
  fi
  local dispatches
  dispatches="$(cat "${log}")"
  if [[ "${dispatches}" != "${expected_dispatches}" ]]
  then
    problems+=" dispatched [${dispatches}], expected [${expected_dispatches}];"
  fi
  if [[ -n "${expected_output}" ]] && ! grep -qF -- "${expected_output}" "${output}"
  then
    problems+=" output lacks [${expected_output}];"
  fi

  if [[ -z "${problems}" ]]
  then
    echo "PASS ${name}"
  else
    echo "FAIL ${name}:${problems}"
    sed 's/^/    /' "${output}"
    failures=$((failures + 1))
  fi
}

# The open pull requests the cases use, built once.
pr 1 bump-koegaki-1.13.13 aaa
koegaki="${pr_json}"
pr 2 bump-gamendori-1.8 ccc
gamendori="${pr_json}"
pr 1 fix-readme bbb
readme_1="${pr_json}"
pr 2 fix-readme bbb
readme_2="${pr_json}"
pr 3 bump-gamendori-1.8 ccc someone
other_author="${pr_json}"
pr 1 bump-koegaki-1.13.13 aaa 'github-actions[bot]' someone/homebrew-tap
fork_koegaki="${pr_json}"

STUB_PULLS_PAGE1='[]' run_case "no open pull requests" 0 ''

STUB_PULLS_PAGE1="[${koegaki}]" STUB_RUNS='aaa:completed:success' \
  run_case "a run that passed counts" 0 ''

STUB_PULLS_PAGE1="[${koegaki}]" STUB_RUNS='aaa:completed:failure' \
  run_case "a run that failed counts" 0 ''

STUB_PULLS_PAGE1="[${koegaki}]" STUB_RUNS='aaa:in_progress: aaa:queued:' \
  run_case "a queued or running run counts" 0 ''

STUB_PULLS_PAGE1="[${koegaki}]" STUB_RUNS='aaa:completed:action_required' \
  run_case "a run waiting for approval does not count" 0 'tests.yml bump-koegaki-1.13.13'

STUB_PULLS_PAGE1="[${koegaki}]" STUB_RUNS='aaa:completed:cancelled aaa:completed:skipped aaa:completed:stale' \
  run_case "cancelled, skipped and stale runs do not count" 0 'tests.yml bump-koegaki-1.13.13'

STUB_PULLS_PAGE1="[${koegaki},${readme_2},${other_author}]" \
  run_case "only bump branches from the bump workflow start" 0 'tests.yml bump-koegaki-1.13.13'

STUB_PULLS_PAGE1="[${fork_koegaki}]" \
  run_case "a pull request from a fork is skipped" 0 '' "fork"

STUB_PULLS_PAGE1="[${readme_1}]" STUB_PULLS_PAGE2="[${gamendori}]" \
  run_case "a bump pull request on the second page starts" 0 'tests.yml bump-gamendori-1.8'

STUB_PULLS_PAGE1="[${koegaki},${gamendori}]" STUB_RUNS_FAIL='aaa' \
  run_case "a failed run listing does not stop the others" 1 'tests.yml bump-gamendori-1.8'

STUB_PULLS_PAGE1="[${koegaki},${gamendori}]" STUB_DISPATCH_FAIL='bump-koegaki-1.13.13' \
  run_case "a failed dispatch does not stop the others" 1 'tests.yml bump-gamendori-1.8'

STUB_PULLS_FAIL=1 run_case "a failed pull request listing fails the run" 1 ''

STUB_PULLS_PAGE1="[${koegaki}]" STUB_MOVED='1:ddd' \
  run_case "a head that moved during dispatch is logged" 0 'tests.yml bump-koegaki-1.13.13' "moved from aaa to ddd"

STUB_PULLS_PAGE1="[${koegaki}]" STUB_RUNS='aaa:completed:cancelled:1 aaa:completed:success:2' \
  run_case "a run on the second page of runs counts" 0 ''

STUB_PULLS_PAGE1="[${koegaki},${gamendori}]" STUB_HEAD_FAIL='1' \
  run_case "a failed head lookup after dispatch fails the run" 1 'tests.yml bump-koegaki-1.13.13
tests.yml bump-gamendori-1.8' "Could not re-read"

if [[ "${failures}" -gt 0 ]]
then
  echo "${failures} failed"
  exit 1
fi
echo "all passed"
finished=1
