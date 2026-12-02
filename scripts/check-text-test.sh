#!/bin/bash
# Tests for check-text.sh. Writes sample files from byte escapes, so this file
# holds none of the characters the check rejects.
#
# Usage: scripts/check-text-test.sh

set -euo pipefail

script="$(cd "$(dirname "$0")" && pwd)/check-text.sh"
work="$(mktemp -d)"
trap 'rm -rf "${work}"' EXIT
failures=0

check()
{
  local name="$1"
  local expected_status="$2"
  local file="$3"
  local status=0
  "${script}" "${file}" >"${work}/out" 2>&1 || status="$?"
  if [[ "${status}" -eq "${expected_status}" ]]
  then
    echo "PASS ${name}"
  else
    echo "FAIL ${name}: exit ${status}, expected ${expected_status}"
    sed 's/^/    /' "${work}/out"
    failures=$((failures + 1))
  fi
}

printf 'Write to support@freedom-terminal.com with any question.\n' >"${work}/clean.md"
check "plain text with the support address passes" 0 "${work}/clean.md"

printf 'One idea \xe2\x80\x94 another idea.\n' >"${work}/em-dash.md"
check "an em dash fails" 1 "${work}/em-dash.md"

printf 'Pages 1\xe2\x80\x932.\n' >"${work}/en-dash.md"
check "an en dash fails" 1 "${work}/en-dash.md"

printf 'Done \xf0\x9f\x8e\x89\n' >"${work}/emoji.md"
check "an emoji fails" 1 "${work}/emoji.md"

printf 'Ready \xe2\x9c\x85\n' >"${work}/symbol-emoji.md"
check "a symbol emoji fails" 1 "${work}/symbol-emoji.md"

printf 'Mail %s@%s.com instead.\n' "someone" "example" >"${work}/other-email.md"
check "another contact address fails" 1 "${work}/other-email.md"

printf 'Use a-b and 1-2 with plain hyphens.\n' >"${work}/hyphens.md"
check "plain hyphens pass" 0 "${work}/hyphens.md"

printf 'Wait \xe2\x8c\x9a\n' >"${work}/watch.md"
check "the watch emoji fails" 1 "${work}/watch.md"

printf 'Done \xe2\x9c\x93\n' >"${work}/check-mark.md"
check "a check mark fails, on purpose" 1 "${work}/check-mark.md"

printf 'Use the \xe2\x8c\x98 key.\n' >"${work}/command-key.md"
check "the Command key symbol passes" 0 "${work}/command-key.md"

check "a missing file fails" 1 "${work}/missing.md"

printf 'Plain text.\n' >"${work}/unreadable.md"
chmod 000 "${work}/unreadable.md"
check "an unreadable file fails" 1 "${work}/unreadable.md"
chmod 644 "${work}/unreadable.md"

printf 'One idea \xe2\x80\x94 another idea.\n' >"${work}/--version"
check "a file named like an option is scanned" 1 "${work}/--version"
(cd "${work}" && "${script}" --version >"${work}/out" 2>&1) && status=0 || status="$?"
if [[ "${status}" -eq 1 ]] && grep -q -- "--version:1:" "${work}/out"
then
  echo "PASS a relative file name like an option is scanned"
else
  echo "FAIL a relative file name like an option is scanned: exit ${status}"
  sed 's/^/    /' "${work}/out"
  failures=$((failures + 1))
fi

# With no arguments the check covers the whole repository, even from a subfolder.
mkdir -p "${work}/repo/sub"
git -C "${work}/repo" init --quiet
printf 'One idea \xe2\x80\x94 another idea.\n' >"${work}/repo/README.md"
printf 'Plain text.\n' >"${work}/repo/sub/ok.md"
git -C "${work}/repo" add README.md sub/ok.md
(cd "${work}/repo/sub" && "${script}" >"${work}/out" 2>&1) && status=0 || status="$?"
if [[ "${status}" -eq 1 ]] && grep -q "README.md:1:" "${work}/out"
then
  echo "PASS with no arguments, a run from a subfolder checks the whole repository"
else
  echo "FAIL with no arguments, a run from a subfolder checks the whole repository: exit ${status}"
  sed 's/^/    /' "${work}/out"
  failures=$((failures + 1))
fi

# A failure of git itself must stop the check. In a clean repository, with a
# stub git first on PATH, git is the only thing that can fail.
mkdir -p "${work}/clean" "${work}/bin"
git -C "${work}/clean" init --quiet
printf 'Plain text.\n' >"${work}/clean/README.md"
git -C "${work}/clean" add README.md
cp "${script%/*}/git-stub.sh" "${work}/bin/git"
chmod +x "${work}/bin/git"
real_git="$(command -v git)"

# Two rule breaks in two files that git lists after a clean file.
mkdir -p "${work}/later"
git -C "${work}/later" init --quiet
printf 'Plain text.\n' >"${work}/later/a.md"
printf 'One idea \xe2\x80\x94 another idea.\n' >"${work}/later/y.md"
printf 'One idea \xe2\x80\x94 another idea.\n' >"${work}/later/z.md"
git -C "${work}/later" add a.md y.md z.md

# Runs the check with no arguments in a repository, with the stub git failing
# as named after it lists the given paths, and expects the given status, so a
# fixture error that fails some other way cannot pass. Every further argument
# is a line that the output must hold.
check_git_failure()
{
  local name="$1"
  local failure="$2"
  local repository="$3"
  local list="$4"
  local expected_status="$5"
  shift 5
  local status=0
  local missing=""
  local line
  (cd "${repository}" && STUB_GIT_FAIL="${failure}" STUB_GIT_LIST="${list}" STUB_GIT_STATUS="${expected_status}" STUB_GIT_ROOT="${repository}" STUB_GIT_REAL="${real_git}" PATH="${work}/bin:${PATH}" "${script}") >"${work}/out" 2>&1 || status="$?"
  for line in "$@"
  do
    grep -qF -- "${line}" "${work}/out" || missing+=" [${line}]"
  done
  if [[ "${status}" -eq "${expected_status}" && -z "${missing}" ]]
  then
    echo "PASS ${name}"
  else
    echo "FAIL ${name}: exit ${status}, expected ${expected_status}${missing:+; missing${missing}}"
    sed 's/^/    /' "${work}/out"
    failures=$((failures + 1))
  fi
}

check_git_failure "a failed root lookup stops the check" root "${work}/clean" '' 42
check_git_failure "a failed git ls-files stops the check, even after part of the list" ls-files "${work}/clean" 'README.md\0' 42
check_git_failure "a failed git ls-files with no paths stops the check with git's status" ls-files "${work}/clean" '' 43
# git lists two files that break a rule, then fails: both rule breaks are
# still printed, and the run exits with git's status.
check_git_failure "a failed git ls-files wins over rule breaks, which are all printed" ls-files "${work}/later" 'y.md\0z.md\0' 42 "y.md:1:" "z.md:1:"

# Run with no arguments, a repository with no tracked files passes.
mkdir -p "${work}/empty"
git -C "${work}/empty" init --quiet
(cd "${work}/empty" && "${script}" >"${work}/out" 2>&1) && status=0 || status="$?"
if [[ "${status}" -eq 0 ]]
then
  echo "PASS with no arguments, a repository with no tracked files passes"
else
  echo "FAIL with no arguments, a repository with no tracked files passes: exit ${status}"
  sed 's/^/    /' "${work}/out"
  failures=$((failures + 1))
fi

# Run with no arguments, every rule break in files listed after a clean file is found.
(cd "${work}/later" && "${script}" >"${work}/out" 2>&1) && status=0 || status="$?"
if [[ "${status}" -eq 1 ]] && grep -q "y.md:1:" "${work}/out" && grep -q "z.md:1:" "${work}/out"
then
  echo "PASS with no arguments, every rule break in later files is found"
else
  echo "FAIL with no arguments, every rule break in later files is found: exit ${status}"
  sed 's/^/    /' "${work}/out"
  failures=$((failures + 1))
fi

# The check makes no temporary file: with TMPDIR where no file can be made, it
# still scans, passes a clean tree and fails a broken one.
unusable="${work}/no-such-folder/tmp"
(cd "${work}/clean" && TMPDIR="${unusable}" "${script}" >"${work}/out" 2>&1) && status=0 || status="$?"
if [[ "${status}" -eq 0 ]]
then
  echo "PASS with TMPDIR unusable, a clean tree passes"
else
  echo "FAIL with TMPDIR unusable, a clean tree passes: exit ${status}"
  sed 's/^/    /' "${work}/out"
  failures=$((failures + 1))
fi
(cd "${work}/repo" && TMPDIR="${unusable}" "${script}" >"${work}/out" 2>&1) && status=0 || status="$?"
if [[ "${status}" -eq 1 ]] && grep -q "README.md:1:" "${work}/out"
then
  echo "PASS with TMPDIR unusable, a broken tree still fails"
else
  echo "FAIL with TMPDIR unusable, a broken tree still fails: exit ${status}"
  sed 's/^/    /' "${work}/out"
  failures=$((failures + 1))
fi
# macOS mktemp ignores an unusable TMPDIR, so also make every mktemp fail.
mkdir -p "${work}/no-mktemp"
printf '#!/bin/sh\nexit 1\n' >"${work}/no-mktemp/mktemp"
chmod +x "${work}/no-mktemp/mktemp"
(cd "${work}/clean" && PATH="${work}/no-mktemp:${PATH}" "${script}" >"${work}/out" 2>&1) && status=0 || status="$?"
if [[ "${status}" -eq 0 ]]
then
  echo "PASS with every mktemp failing, a clean tree passes"
else
  echo "FAIL with every mktemp failing, a clean tree passes: exit ${status}"
  sed 's/^/    /' "${work}/out"
  failures=$((failures + 1))
fi

if [[ "${failures}" -gt 0 ]]
then
  echo "${failures} failed"
  exit 1
fi
echo "all passed"
