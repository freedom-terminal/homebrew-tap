#!/bin/bash
# Tests for lint-scripts.sh. Stubs for curl, uname and shellcheck come first
# on PATH or are named as the shellcheck to use, so no case downloads
# anything. Every case compares the exit status and the whole output.
#
# Usage: scripts/lint-scripts-test.sh

set -euo pipefail
# No stub setting may come from the caller: each case names the ones it uses.
unset "${!STUB_@}"

scripts="$(cd "$(dirname "$0")" && pwd)"
script="${scripts}/lint-scripts.sh"
work="$(mktemp -d)"
trap 'rm -rf "${work}"' EXIT
failures=0
url="https://github.com/koalaman/shellcheck/releases/download/v0.12.0/shellcheck-v0.12.0.darwin.aarch64.tar.gz"
pinned="c014f7e5f766d68c9ce6f2cd322f8c2b7e531dc7ad7f008b30ec76b6d606a307"

mkdir -p "${work}/bin"
# curl fails, or writes bytes that are not the release to its --output file.
cat >"${work}/bin/curl" <<'STUB'
#!/bin/bash
set -euo pipefail
output=""
while [[ "$#" -gt 0 ]]
do
  [[ "$1" == "--output" ]] && output="$2"
  shift
done
case "${STUB_CURL:?STUB_CURL must say fail or wrong}" in
  fail)
    echo "curl: (22) The requested URL returned error: 404" >&2
    exit 22
    ;;
  *)
    printf 'not the release\n' >"${output}"
    ;;
esac
STUB
# uname reports the system and machine the case gives.
cat >"${work}/bin/uname" <<'STUB'
#!/bin/bash
case "${1-}" in
  -s) echo "${STUB_SYSTEM:?STUB_SYSTEM must name the system}" ;;
  -m) echo "${STUB_MACHINE:?STUB_MACHINE must name the machine}" ;;
  *) exit 1 ;;
esac
STUB
# A shellcheck on PATH must never run: the lint uses the pinned release or
# the binary it is given.
printf '#!/bin/bash\necho "shellcheck from PATH ran"\n' >"${work}/bin/shellcheck"
# A shellcheck to name: it reports the version the case gives, and otherwise
# records its arguments, prints one finding and fails.
cat >"${work}/named-shellcheck" <<'STUB'
#!/bin/bash
if [[ "${1-}" == "--version" ]]
then
  printf 'ShellCheck - shell script analysis tool\nversion: %s\nlicense: GNU General Public License, version 3\n' "${STUB_VERSION:?STUB_VERSION must name the version}"
  exit 0
fi
printf '%s\n' "$@" >"${STUB_LOG:?STUB_LOG must name the log}"
echo "a finding from the named shellcheck"
exit 1
STUB
chmod +x "${work}/bin/curl" "${work}/bin/uname" "${work}/bin/shellcheck" "${work}/named-shellcheck"

# Writes the given lines, each a whole line, as the expected output.
expect_output()
{
  : >"${work}/expected"
  if [[ "$#" -gt 0 ]]
  then
    printf '%s\n' "$@" >"${work}/expected"
  fi
}

# Passes the case when the run exited with the expected status and printed
# exactly the expected output.
verdict()
{
  local name="$1"
  local expected_status="$2"
  local status="$3"
  if [[ "${status}" -eq "${expected_status}" ]] && cmp -s "${work}/expected" "${work}/out"
  then
    echo "PASS ${name}"
  else
    echo "FAIL ${name}: exit ${status}, expected ${expected_status}"
    echo "  expected output:"
    sed 's/^/    /' "${work}/expected"
    echo "  output:"
    sed 's/^/    /' "${work}/out"
    failures=$((failures + 1))
  fi
}

status=0
STUB_CURL=fail STUB_SYSTEM=Darwin STUB_MACHINE=arm64 PATH="${work}/bin:${PATH}" "${script}" >"${work}/out" 2>&1 || status="$?"
expect_output "curl: (22) The requested URL returned error: 404" "lint-scripts: could not download ${url}"
verdict "a failed download stops the lint" 1 "${status}"

status=0
STUB_CURL=wrong STUB_SYSTEM=Darwin STUB_MACHINE=arm64 PATH="${work}/bin:${PATH}" "${script}" >"${work}/out" 2>&1 || status="$?"
wrong="$(printf 'not the release\n' | shasum -a 256)"
wrong="${wrong%% *}"
expect_output "lint-scripts: shellcheck-v0.12.0.darwin.aarch64.tar.gz has sha256 ${wrong}, expected ${pinned}"
verdict "a download with another sha256 stops the lint before anything runs" 1 "${status}"

status=0
STUB_SYSTEM=Linux STUB_MACHINE=x86_64 PATH="${work}/bin:${PATH}" "${script}" >"${work}/out" 2>&1 || status="$?"
expect_output "lint-scripts: no pinned shellcheck for Linux x86_64; pass the path of a shellcheck 0.12.0 binary"
verdict "another platform needs a shellcheck binary named" 1 "${status}"

status=0
STUB_VERSION=0.11.0 PATH="${work}/bin:${PATH}" "${script}" "${work}/named-shellcheck" >"${work}/out" 2>&1 || status="$?"
expect_output "lint-scripts: ${work}/named-shellcheck is not shellcheck 0.12.0"
verdict "a named shellcheck of another version stops the lint" 1 "${status}"

# The named shellcheck of the pinned version gets the pinned flags and every
# script, and its findings and status are the lint's.
status=0
STUB_VERSION=0.12.0 STUB_LOG="${work}/arguments" PATH="${work}/bin:${PATH}" "${script}" "${work}/named-shellcheck" >"${work}/out" 2>&1 || status="$?"
expect_output "a finding from the named shellcheck"
verdict "a named shellcheck of the pinned version decides the lint" 1 "${status}"
(cd "${scripts}/.." && printf '%s\n' --shell=bash --enable=all --external-sources scripts/*.sh) >"${work}/expected"
cp "${work}/arguments" "${work}/out"
verdict "the named shellcheck gets the pinned flags and every script" 0 0

if [[ "${failures}" -gt 0 ]]
then
  echo "${failures} failed"
  exit 1
fi
echo "all passed"
