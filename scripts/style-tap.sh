#!/bin/bash
# Runs brew style on the files a tap must keep in Homebrew's style, and on no
# script: it passes every cask file (.rb under Casks/, at any depth), every
# workflow file (.yml directly in .github/workflows/) and every Markdown file
# outside .git. brew style gives the .rb and Markdown files to RuboCop, the
# casks with Homebrew's cask rules and the Markdown with its rubocop-md plugin,
# and the workflow files to actionlint. Homebrew's own configuration and
# command-line options decide what brew style inspects and which messages it
# ignores; to see the current rules, read Homebrew's .rubocop.yml and style.rb.
# Given only these files, it runs no shellcheck or shfmt on the scripts in
# scripts/.
#
# The Markdown extensions are the MARKDOWN_EXTENSIONS list of rubocop-md 3.0.0
# (lib/rubocop/markdown/rubocop_ext.rb), the version Homebrew vendored on
# Dec 5, 2026.
#
# It stops with a message, before brew runs, on anything brew style would not
# check: an empty list of casks or workflows; a workflow named .yaml, which
# brew style gives to RuboCop instead of actionlint when it gets it as a file;
# a workflow named actionlint.yml, whose presence makes brew style skip
# actionlint for every workflow; a symbolic link anywhere outside .git, which
# covers a linked Casks/, .github/ or .github/workflows/ folder, links among the
# files it looks for and links to folders on the way to them; and a file whose
# name starts with -. The files follow --, which brew reads as
# the end of its options. GitHub reads workflow files only directly in
# .github/workflows/, so the folders below it hold no workflows.
#
# For the workflow files, brew style may install or upgrade the formulae for
# actionlint and shellcheck (to see when, read ensure_installed! in Homebrew's
# formula.rb), so run this where that is wanted, as in the tests workflow.
#
# Usage: scripts/style-tap.sh

set -euo pipefail
unset CDPATH

# The x after pwd keeps a newline that ends the folder name, which a command
# substitution would strip; then the x and the newline pwd adds go. CDPATH is
# unset above, so cd names no other folder.
root="$(cd "$(dirname "$0")/.." && pwd && echo x)"
root="${root%x}"
root="${root%$'\n'}"
cd "${root}"
work="$(mktemp -d)"
if [[ "${work}" != /* ]]
then
  work="${PWD}/${work}"
fi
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

markdown_names=(-name '*.md' -o -name '*.livemd' -o -name '*.markdown' -o -name '*.mdown' -o -name '*.mdwn' -o -name '*.mkd' -o -name '*.mkdn' -o -name '*.mkdown' -o -name '*.ronn' -o -name '*.scd' -o -name '*.workbook')

# A symbolic link would be skipped, or would make brew style check a file
# outside the tap or drop it, so any link outside .git stops the script.
if ! find . -path ./.git -prune -o -type l -print0 >"${work}/links"
then
  echo "style-tap: could not look for links" >&2
  exit 1
fi
links=0
while IFS= read -r -d '' link
do
  echo "style-tap: ${link#./} is a symbolic link; replace it with what it points to" >&2
  links=1
done <"${work}/links"
if [[ "${links}" -ne 0 ]]
then
  exit 1
fi

# Reads one sorted, NUL-separated list into the array named list_items.
list_items=()
read_list()
{
  list_items=()
  local path
  while IFS= read -r -d '' path
  do
    path="${path#./}"
    if [[ "${path##*/}" == -* ]]
    then
      echo "style-tap: ${path} starts with -, which a command can read as an option; rename it" >&2
      exit 1
    fi
    list_items+=("${path}")
  done <"$1"
}

if ! find Casks -type f -name '*.rb' -print0 >"${work}/found" ||
  ! LC_ALL=C sort -z "${work}/found" >"${work}/casks"
then
  echo "style-tap: could not list the casks" >&2
  exit 1
fi
read_list "${work}/casks"
casks=(${list_items[@]+"${list_items[@]}"})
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
read_list "${work}/workflows"
workflows=(${list_items[@]+"${list_items[@]}"})
for path in ${workflows[@]+"${workflows[@]}"}
do
  if [[ "${path}" == *.yaml ]]
  then
    echo "style-tap: ${path} is named .yaml; brew style checks a workflow given as a file only when it is named .yml, so rename it" >&2
    exit 1
  fi
  if [[ "${path}" == .github/workflows/actionlint.yml ]]
  then
    echo "style-tap: ${path} makes brew style skip actionlint for every workflow, so rename it" >&2
    exit 1
  fi
done
if [[ "${#workflows[@]}" -eq 0 ]]
then
  echo "style-tap: found no workflow files in .github/workflows/" >&2
  exit 1
fi

if ! find . -path ./.git -prune -o -type f \( "${markdown_names[@]}" \) -print0 >"${work}/found" ||
  ! LC_ALL=C sort -z "${work}/found" >"${work}/markdown"
then
  echo "style-tap: could not list the Markdown files" >&2
  exit 1
fi
read_list "${work}/markdown"
markdown=(${list_items[@]+"${list_items[@]}"})

brew style -- "${casks[@]}" "${workflows[@]}" ${markdown[@]+"${markdown[@]}"}
finished=1
