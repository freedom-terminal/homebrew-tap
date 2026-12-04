#!/bin/bash
# Runs brew style on the files a tap must keep in Homebrew's style, and on no
# script: every cask file (.rb under Casks/, at any depth), every workflow file
# (.yml directly in .github/workflows/) and every Markdown file outside .git.
# brew style gives the .rb and .md files to RuboCop, the casks with Homebrew's
# cask rules and the Markdown with its rubocop-md plugin, and the workflow
# files to actionlint. Given only these files, it runs no shellcheck or shfmt
# on the scripts in scripts/.
#
# Given as a file, a workflow named .yaml goes to RuboCop instead of actionlint
# in brew style, so a .yaml workflow stops this script with a message. GitHub
# reads workflow files only directly in .github/workflows/, so the folders
# below it hold no workflows. An empty list of casks or workflows also stops
# the script.
#
# brew style installs or upgrades the linters it needs before it runs, so run
# this where that is wanted, as in the tests workflow.
#
# Usage: scripts/style-tap.sh

set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
cd "${root}"
work="$(mktemp -d)"
if [[ "${work}" != /* ]]
then
  work="${PWD}/${work}"
fi
trap 'rm -rf "${work}"' EXIT

if ! find Casks -type f -name '*.rb' -print0 >"${work}/found" ||
  ! LC_ALL=C sort -z "${work}/found" >"${work}/casks"
then
  echo "style-tap: could not list the casks" >&2
  exit 1
fi
casks=()
while IFS= read -r -d '' path
do
  casks+=("${path}")
done <"${work}/casks"
if [[ "${#casks[@]}" -eq 0 ]]
then
  echo "style-tap: found no cask files under Casks/" >&2
  exit 1
fi

if ! find .github/workflows -maxdepth 1 -type f \( -name '*.yml' -o -name '*.yaml' \) -print0 >"${work}/found" ||
  ! LC_ALL=C sort -z "${work}/found" >"${work}/workflows"
then
  echo "style-tap: could not list the workflows" >&2
  exit 1
fi
workflows=()
while IFS= read -r -d '' path
do
  if [[ "${path}" == *.yaml ]]
  then
    echo "style-tap: ${path} is named .yaml; brew style checks a workflow given as a file only when it is named .yml, so rename it" >&2
    exit 1
  fi
  workflows+=("${path}")
done <"${work}/workflows"
if [[ "${#workflows[@]}" -eq 0 ]]
then
  echo "style-tap: found no workflow files in .github/workflows/" >&2
  exit 1
fi

if ! find . -path ./.git -prune -o -type f -name '*.md' -print0 >"${work}/found" ||
  ! LC_ALL=C sort -z "${work}/found" >"${work}/markdown"
then
  echo "style-tap: could not list the Markdown files" >&2
  exit 1
fi
markdown=()
while IFS= read -r -d '' path
do
  markdown+=("${path#./}")
done <"${work}/markdown"

brew style "${casks[@]}" "${workflows[@]}" ${markdown[@]+"${markdown[@]}"}
