#!/bin/bash
# Tests for changed-casks.sh. Builds a throwaway git repository with a main
# branch and a feature branch, then checks which cask tokens the script prints.
#
# Usage: scripts/changed-casks-test.sh

set -euo pipefail

script="$(cd "$(dirname "$0")" && pwd)/changed-casks.sh"
work="$(mktemp -d)"
trap 'rm -rf "${work}"' EXIT
failures=0

git_quiet() {
  git -C "${work}/repo" -c user.name=test -c user.email=test -c commit.gpgsign=false "$@" >/dev/null 2>&1
}

check() {
  local name="$1"
  local expected="$2"
  local actual
  actual="$(cd "${work}/repo" && "${script}" main 2>&1)" || actual="script failed: ${actual:-}"
  if [[ "${actual}" == "${expected}" ]]
  then
    echo "PASS ${name}"
  else
    echo "FAIL ${name}: expected [${expected}] got [${actual}]"
    failures=$((failures + 1))
  fi
}

mkdir -p "${work}/repo/Casks"
git_quiet init --initial-branch=main
echo 'cask "a" do end' >"${work}/repo/Casks/a.rb"
echo 'cask "b" do end' >"${work}/repo/Casks/b.rb"
echo 'cask "e" do end' >"${work}/repo/Casks/e.rb"
echo "readme" >"${work}/repo/README.md"
git_quiet add --all
git_quiet commit --message base

git_quiet switch --create docs-only
echo "more readme" >>"${work}/repo/README.md"
git_quiet commit --all --message docs
check "a branch that changes no cask prints nothing" ''

git_quiet switch main
git_quiet switch --create casks
echo "# changed" >>"${work}/repo/Casks/a.rb"
git_quiet rm --quiet Casks/b.rb
echo 'cask "c" do end' >"${work}/repo/Casks/c.rb"
echo "notes" >"${work}/repo/Casks/notes.txt"
git_quiet add --all
git_quiet commit --message casks

# A cask that changes on main after the branch was cut is not the branch's change.
git_quiet switch main
echo "# changed on main" >>"${work}/repo/Casks/e.rb"
git_quiet add --all
git_quiet commit --message main-moves
git_quiet switch casks
check "changed and added casks print, deleted casks and other files do not" 'a
c'

if [[ "${failures}" -gt 0 ]]
then
  echo "${failures} failed"
  exit 1
fi
echo "all passed"
