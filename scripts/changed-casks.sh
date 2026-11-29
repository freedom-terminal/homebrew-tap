#!/bin/bash
# Prints the token of each cask that changed between a base commit and a head
# commit, one per line: casks added, changed or moved since the two last
# shared a commit. Deleted casks and other files are left out, and a cask in a
# subfolder of Casks prints its file name as the token. The tests workflow
# audits these casks against their feeds.
#
# The script never prints an empty list by mistake. When the base is empty,
# all zeros (a push that created the branch), unknown, or shares no history
# with the head (for example in a shallow checkout), `git merge-base` fails and
# the script prints every cask.
#
# Usage: scripts/changed-casks.sh [base [head]]
#   base defaults to origin/HEAD; on a push, pass the event's before commit.
#   head defaults to HEAD.

set -euo pipefail

base="${1-origin/HEAD}"
head="${2:-HEAD}"

tokens() {
  sed -n 's|^Casks/\(.*/\)\{0,1\}\([^/]*\)\.rb$|\2|p' | sort -u
}

if ! merge_base="$(git merge-base "${base}" "${head}" 2>/dev/null)"
then
  echo "changed-casks: base '${base}' and ${head} share no known history, so every cask counts as changed" >&2
  git ls-tree -r --name-only "${head}" -- Casks | tokens
  exit 0
fi

git diff --name-only --diff-filter=AMR "${merge_base}" "${head}" -- Casks | tokens
