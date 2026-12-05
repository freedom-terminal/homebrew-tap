#!/bin/bash
# Tests for changed-casks.sh. Builds throwaway git repositories and checks
# which cask tokens the script prints for each kind of base.
#
# Usage: scripts/changed-casks-test.sh

set -euo pipefail
# cd runs inside command substitutions below; a CDPATH from the caller would
# make it print the folder and name another one.
unset CDPATH
# No stub setting may come from the caller: each case names the ones it uses.
unset "${!STUB_@}"

script="$(cd -P -- "$(dirname -- "$0")" && pwd -P)/changed-casks.sh"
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
repo="${work}/repo"
failures=0

git_quiet()
{
  git -C "${repo}" -c user.name=test -c user.email=test -c commit.gpgsign=false "$@" >/dev/null 2>&1
}

# Runs the script in a repository with the given arguments. It must exit 0 and
# print exactly the expected tokens, one per line, byte for byte, or nothing
# when none are expected. Standard error is not compared: the note that every
# cask counts as changed is for people reading the log, not part of the contract.
check()
{
  local name="$1"
  local directory="$2"
  local expected="$3"
  shift 3
  local status=0
  : >"${work}/expected"
  if [[ -n "${expected}" ]]
  then
    printf '%s\n' "${expected}" >"${work}/expected"
  fi
  (cd "${directory}" && "${script}" "$@" 2>/dev/null) >"${work}/out" || status="$?"
  if [[ "${status}" -eq 0 ]] && cmp -s "${work}/expected" "${work}/out"
  then
    echo "PASS ${name}"
  else
    echo "FAIL ${name}: exit ${status}, expected 0"
    echo "  expected output:"
    sed 's/^/    /' "${work}/expected"
    echo "  output:"
    sed 's/^/    /' "${work}/out"
    failures=$((failures + 1))
  fi
}

mkdir -p "${repo}/Casks"
git_quiet init --initial-branch=main
echo 'cask "a" do end' >"${repo}/Casks/a.rb"
echo 'cask "b" do end' >"${repo}/Casks/b.rb"
echo 'cask "e" do end' >"${repo}/Casks/e.rb"
echo "readme" >"${repo}/README.md"
git_quiet add --all
git_quiet commit --message base

git_quiet switch --create docs-only
echo "more readme" >>"${repo}/README.md"
git_quiet commit --all --message docs
check "a branch that changes no cask prints nothing" "${repo}" '' main

git_quiet switch main
git_quiet switch --create casks
echo "# changed" >>"${repo}/Casks/a.rb"
git_quiet rm --quiet Casks/b.rb
echo 'cask "c" do end' >"${repo}/Casks/c.rb"
echo "notes" >"${repo}/Casks/notes.txt"
git_quiet add --all
git_quiet commit --message casks

# A cask that changes on main after the branch was cut is not the branch's change.
git_quiet switch main
echo "# changed on main" >>"${repo}/Casks/e.rb"
git_quiet add --all
git_quiet commit --message main-moves
git_quiet switch casks
check "changed and added casks print, deleted casks and other files do not" "${repo}" 'a
c' main
check "a run from the Casks folder prints the same tokens" "${repo}/Casks" 'a
c' main

# A push to main: the range runs from the event's before commit to the pushed tip.
git_quiet switch main
before="$(git -C "${repo}" rev-parse HEAD)"
echo "# first push commit" >>"${repo}/Casks/a.rb"
git_quiet commit --all --message one
echo 'cask "f" do end' >"${repo}/Casks/f.rb"
git_quiet add --all
git_quiet commit --message two
check "a push range covers every commit in the push" "${repo}" 'a
f' --push "${before}" HEAD
check "an all-zero before commit treats every cask as changed" "${repo}" 'a
b
e
f' --push 0000000000000000000000000000000000000000 HEAD
check "an empty before commit treats every cask as changed" "${repo}" 'a
b
e
f' --push '' HEAD
check "an unknown before commit treats every cask as changed" "${repo}" 'a
b
e
f' --push 1234567890abcdef1234567890abcdef12345678 HEAD

# A push that rolls main back to an ancestor, or a force push onto other
# history: the before commit is not an ancestor of the pushed tip.
newer="$(git -C "${repo}" rev-parse HEAD)"
check "a rollback push treats every cask as changed" "${repo}" 'a
b
e' --push "${newer}" "${before}"
check "a force push onto other history treats every cask as changed" "${repo}" 'a
b
e
f' --push casks HEAD

# History with no common ancestor, built in another repository and fetched.
mkdir -p "${work}/other"
git -C "${work}/other" init --quiet --initial-branch=main
echo "other" >"${work}/other/other.txt"
git -C "${work}/other" add other.txt
git -C "${work}/other" -c user.name=test -c user.email=test -c commit.gpgsign=false commit --quiet --message other
git_quiet fetch "${work}/other" main:unrelated
check "history with no common ancestor treats every cask as changed" "${repo}" 'a
b
e
f' unrelated

check "a missing default base treats every cask as changed" "${repo}" 'a
b
e
f'

# A cask moved into a subfolder keeps its token.
git_quiet switch --create moved main
mkdir -p "${repo}/Casks/e"
git_quiet mv Casks/e.rb Casks/e/e.rb
git_quiet commit --message move
check "a cask moved into a subfolder prints its token" "${repo}" 'e' main
# Main is not HEAD here, so a push run with no head must compare with HEAD.
check "a push run with no head compares with HEAD" "${repo}" 'e' --push main

# A shallow clone has the branch tips but no common history.
git clone --quiet --depth 1 --no-single-branch "file://${repo}" "${work}/shallow" 2>/dev/null
git -C "${work}/shallow" switch --quiet casks
check "a shallow clone with no common history treats every cask as changed" "${work}/shallow" 'a
c
e' origin/main

# A checkout whose folder name ends with a newline, beside a clone of its main
# branch in the same name without it: the script compares in the checkout it
# runs in, where the branch adds cask b.
newline_root="${work}/newline-root/repo"$'\n'
mkdir -p "${newline_root}/Casks"
git -C "${newline_root}" init --quiet --initial-branch=main
echo 'cask "a" do end' >"${newline_root}/Casks/a.rb"
git -C "${newline_root}" add --all
git -C "${newline_root}" -c user.name=test -c user.email=test -c commit.gpgsign=false commit --quiet --message base
git clone --quiet "${newline_root}" "${work}/newline-root/repo"
git -C "${newline_root}" switch --quiet --create change
echo 'cask "b" do end' >"${newline_root}/Casks/b.rb"
git -C "${newline_root}" add --all
git -C "${newline_root}" -c user.name=test -c user.email=test -c commit.gpgsign=false commit --quiet --message change
check "a checkout whose folder name ends with a newline is the one compared" "${newline_root}" 'b' main

# A failed root lookup must stop the script, even when git printed a usable path,
# with exit 44, the status this case gives the stub, and print nothing, so a
# fixture error cannot pass. The text check test asks the stub for 42, so the
# two tests together show that the stub keeps the status it is given.
mkdir -p "${work}/bin"
cp "${script%/*}/git-stub.sh" "${work}/bin/git"
chmod +x "${work}/bin/git"
real_git="$(command -v git)"
status=0
(cd "${repo}" && STUB_GIT_FAIL=root STUB_GIT_STATUS=44 STUB_GIT_ROOT="${repo}" STUB_GIT_REAL="${real_git}" PATH="${work}/bin:${PATH}" "${script}" main) >"${work}/out" 2>&1 || status="$?"
if [[ "${status}" -eq 44 && ! -s "${work}/out" ]]
then
  echo "PASS a failed root lookup stops the script with git's status"
else
  echo "FAIL a failed root lookup stops the script with git's status: exit ${status}, expected 44 and no output"
  sed 's/^/    /' "${work}/out"
  failures=$((failures + 1))
fi

# A root lookup that succeeds but prints nothing stops the script with exit 1,
# nothing on standard output and one line on standard error. It runs from the
# repository root, on a branch that moves cask e from main, so a script that
# printed a comparison before it stopped would print e. The test sees output
# only, so it cannot tell a script that compared and kept quiet from one that
# never compared.
status=0
(cd "${repo}" && STUB_GIT_FAIL=empty-root STUB_GIT_REAL="${real_git}" PATH="${work}/bin:${PATH}" "${script}" main) >"${work}/out" 2>"${work}/err" || status="$?"
printf 'changed-casks: git printed no repository root\n' >"${work}/expected"
if [[ "${status}" -eq 1 && ! -s "${work}/out" ]] && cmp -s "${work}/expected" "${work}/err"
then
  echo "PASS an empty root stops the script"
else
  echo "FAIL an empty root stops the script: exit ${status}, expected 1, no output and one line on standard error"
  sed 's/^/    out: /' "${work}/out"
  sed 's/^/    err: /' "${work}/err"
  failures=$((failures + 1))
fi

if [[ "${failures}" -gt 0 ]]
then
  echo "${failures} failed"
  exit 1
fi
echo "all passed"
finished=1
