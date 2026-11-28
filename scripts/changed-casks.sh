#!/bin/bash
# Prints the token of each cask that the current branch adds or changes since
# it left the base branch, one per line. Deleted casks and other files are left
# out. The tests workflow audits these casks against their feeds.
#
# Usage: scripts/changed-casks.sh [base-ref]   (default: origin/HEAD)

set -euo pipefail

base_ref="${1:-origin/HEAD}"
merge_base="$(git merge-base "${base_ref}" HEAD)"
git diff --name-only --diff-filter=AMR "${merge_base}" HEAD -- Casks |
  sed -n 's|^Casks/\(.*\)\.rb$|\1|p'
