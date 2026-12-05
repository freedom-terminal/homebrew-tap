#!/bin/bash
# Tests for check-livecheck.sh, fed with JSON in the shapes that
# `brew livecheck --cask --json` printed in Homebrew 7.0.17.
#
# Usage: scripts/check-livecheck-test.sh

set -euo pipefail
# cd runs inside command substitutions below; a CDPATH from the caller would
# make it print the folder and name another one.
unset CDPATH

script="$(cd -P -- "$(dirname -- "$0")" && pwd -P)/check-livecheck.sh"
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
failures=0

ok_gamendori='{"cask":"gamendori","version":{"current":"1.7","latest":"1.7","outdated":false,"newer_than_upstream":false}}'
ok_koegaki='{"cask":"koegaki","version":{"current":"1.13.11","latest":"1.13.12","outdated":true,"newer_than_upstream":false}}'
no_version='{"cask":"koegaki","status":"error","messages":["Unable to get versions"],"meta":{"livecheck_defined":true}}'
fetch_error='{"cask":"gamendori","status":"error","messages":["curl: (7) Failed to connect to 127.0.0.1:48221 after 0 ms: Could not connect to server"],"meta":{"livecheck_defined":true}}'

# Feeds the input to the script on standard input and checks its exit status
# and, when given, a line of its output.
check()
{
  local name="$1"
  local input="$2"
  local expected_status="$3"
  local expected_output="${4:-}"
  local status=0
  printf '%s' "${input}" | "${script}" >"${work}/out" 2>&1 || status="$?"
  if [[ "${status}" -eq "${expected_status}" ]] && { [[ -z "${expected_output}" ]] || grep -qF -- "${expected_output}" "${work}/out"; }
  then
    echo "PASS ${name}"
  else
    echo "FAIL ${name}: exit ${status}, expected ${expected_status}"
    sed 's/^/    /' "${work}/out"
    failures=$((failures + 1))
  fi
}

check "every cask with a latest version passes" "[${ok_gamendori},${ok_koegaki}]" 0
check "a cask with no version fails and is named" "[${ok_gamendori},${no_version}]" 1 "koegaki: Unable to get versions"
check "a cask whose feed fails is named" "[${fetch_error},${ok_koegaki}]" 1 "gamendori: curl: (7) Failed to connect"
check "a latest version that is empty fails" '[{"cask":"koegaki","version":{"current":"1.13.11","latest":""}}]' 1 "koegaki"
check "empty output fails" "" 1 "printed nothing"
check "output that is not JSON fails" "Error: something went wrong" 1 "not JSON"
check "an empty list fails" "[]" 1 "checked no casks"

# The script also reads a file named as its argument.
printf '%s' "[${ok_gamendori},${ok_koegaki}]" >"${work}/livecheck.json"
if "${script}" "${work}/livecheck.json" >/dev/null 2>&1
then
  echo "PASS a file given as an argument is read"
else
  echo "FAIL a file given as an argument is read"
  failures=$((failures + 1))
fi

if [[ "${failures}" -gt 0 ]]
then
  echo "${failures} failed"
  exit 1
fi
echo "all passed"
finished=1
