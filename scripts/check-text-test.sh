#!/bin/bash
# Tests for check-text.sh. Writes sample files from byte escapes, so this file
# holds none of the characters the check rejects.
#
# Usage: scripts/check-text-test.sh

set -euo pipefail
# No stub setting may come from the caller: each case names the ones it uses.
unset "${!STUB_@}"

script="$(cd "$(dirname "$0")" && pwd)/check-text.sh"
work="$(mktemp -d)"
trap 'rm -rf "${work}"' EXIT
failures=0

# Writes the given lines, each a whole line, as the expected output; with no
# lines it is empty. A case then compares the whole output with it, so a line
# that is missing, merged with another, cut short or extra fails the case.
expect_output()
{
  : >"${work}/expected"
  if [[ "$#" -gt 0 ]]
  then
    printf '%s\n' "$@" >"${work}/expected"
  fi
}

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
expect_output "--version:1: em dash or en dash"
if [[ "${status}" -eq 1 ]] && cmp -s "${work}/expected" "${work}/out"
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
expect_output "README.md:1: em dash or en dash"
if [[ "${status}" -eq 1 ]] && cmp -s "${work}/expected" "${work}/out"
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

# Every tracked file breaks a rule, so any file scanned prints a line. git lists
# them as 1.md, a.md, y.md, z.md.
mkdir -p "${work}/breaks"
git -C "${work}/breaks" init --quiet
for name in 1.md a.md y.md z.md
do
  printf 'One idea \xe2\x80\x94 another idea.\n' >"${work}/breaks/${name}"
done
git -C "${work}/breaks" add 1.md a.md y.md z.md

# Runs the check with no arguments in a repository, with the stub git failing
# as named after it lists the given paths (one per line), and expects the
# given status, so a fixture error that fails some other way cannot pass.
# Every further argument is a whole line of the output, which must hold those
# lines in order and nothing else.
check_git_failure()
{
  local name="$1"
  local failure="$2"
  local repository="$3"
  local list="$4"
  local expected_status="$5"
  shift 5
  local status=0
  (cd "${repository}" && STUB_GIT_FAIL="${failure}" STUB_GIT_LIST="${list}" STUB_GIT_STATUS="${expected_status}" STUB_GIT_ROOT="${repository}" STUB_GIT_REAL="${real_git}" PATH="${work}/bin:${PATH}" "${script}") >"${work}/out" 2>&1 || status="$?"
  expect_output "$@"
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

check_git_failure "a failed root lookup stops the check" root "${work}/clean" '' 42
check_git_failure "a failed git ls-files stops the check, even after part of the list" ls-files "${work}/clean" 'README.md' 42
# git lists nothing, then fails: nothing is scanned, though tracked files
# break a rule, and the run exits with git's status.
check_git_failure "a failed git ls-files with no paths scans nothing and keeps git's status" ls-files "${work}/breaks" '' 43
# git lists two of the files that break a rule, then fails: both rule breaks
# are printed, the unlisted ones are not, and the run exits with git's status.
check_git_failure "a failed git ls-files wins over rule breaks, and only listed files are scanned" ls-files "${work}/breaks" 'y.md
z.md' 42 "y.md:1: em dash or en dash" "z.md:1: em dash or en dash"
# A listed path that starts with a digit stays whole after the path before it.
check_git_failure "a listed path that starts with a digit is scanned whole" ls-files "${work}/breaks" 'a.md
1.md' 42 "a.md:1: em dash or en dash" "1.md:1: em dash or en dash"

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

# Run with no arguments, the rule break in every tracked file is found.
(cd "${work}/breaks" && "${script}" >"${work}/out" 2>&1) && status=0 || status="$?"
expect_output "1.md:1: em dash or en dash" "a.md:1: em dash or en dash" "y.md:1: em dash or en dash" "z.md:1: em dash or en dash"
if [[ "${status}" -eq 1 ]] && cmp -s "${work}/expected" "${work}/out"
then
  echo "PASS with no arguments, every rule break is found"
else
  echo "FAIL with no arguments, every rule break is found: exit ${status}"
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
expect_output "README.md:1: em dash or en dash"
if [[ "${status}" -eq 1 ]] && cmp -s "${work}/expected" "${work}/out"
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
