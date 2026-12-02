#!/bin/bash
# Prints the token of each cask that changed between a base commit and a head
# commit, one per line. Deleted casks and other files are left out, and a cask
# in a subfolder of Casks prints its file name as the token. The tests
# workflow audits these casks against their feeds.
#
# Branch mode (the default) compares the head with where it left the base
# branch, so changes made on the base branch since then do not count.
# Push mode (--push) compares the commit before a push with the pushed tip.
#
# The script never prints an empty list by mistake. It prints every cask when
# the base is empty, all zeros (a push that created the branch) or unknown,
# when the two commits share no history (for example in a shallow checkout),
# and in push mode when the before commit is not an ancestor of the tip (a
# push that rolled the branch back or replaced its history).
#
# Usage: scripts/changed-casks.sh [base [head]]          base defaults to origin/HEAD
#        scripts/changed-casks.sh --push before [head]   head defaults to HEAD

set -euo pipefail

# Paths below are relative to the repository root, whatever the current folder.
# A folder name can end with a newline, which a command substitution would
# strip along with the newline git ends the path with. The x after git's
# output keeps every newline; then the x and git's one newline go. A git
# failure still stops the script with git's status.
root="$(git rev-parse --show-toplevel && echo x)"
root="${root%x}"
root="${root%$'\n'}"
# An empty root would leave cd in the current folder, so stop instead.
if [[ -z "${root}" ]]
then
  echo "changed-casks: git printed no repository root" >&2
  exit 1
fi
cd "${root}"

push=''
if [[ "${1-}" == "--push" ]]
then
  push=1
  shift
  base="${1-}"
else
  base="${1-origin/HEAD}"
fi
head="${2:-HEAD}"

tokens()
{
  sed -n 's|^Casks/\(.*/\)\{0,1\}\([^/]*\)\.rb$|\2|p' | sort -u
}

every_cask()
{
  echo "changed-casks: $1, so every cask counts as changed" >&2
  git ls-tree -r --name-only "${head}" -- Casks | tokens
}

if [[ -n "${push}" ]]
then
  if ! git merge-base --is-ancestor "${base}" "${head}" 2>/dev/null
  then
    every_cask "the push base '${base}' is not an ancestor of ${head}"
    exit 0
  fi
  from="${base}"
elif ! from="$(git merge-base "${base}" "${head}" 2>/dev/null)"
then
  every_cask "base '${base}' and ${head} share no known history"
  exit 0
fi

git diff --name-only --diff-filter=AMR "${from}" "${head}" -- Casks | tokens
