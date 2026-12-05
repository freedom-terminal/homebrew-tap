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
# files it looks for and links to folders on the way to them; a file whose
# name starts with -; a file whose own name starts with a dot, such as .rb or
# .hidden.yml, because whether brew style checks it depends on the name and on
# the folder names of the checkout; a path with one of * ? [ ] { } \, which
# RuboCop can read as a file pattern; and a cask or a
# workflow whose extension is in another case, such as x.RB or x.YML, which
# Homebrew or GitHub can take as a cask or a workflow but brew style does not
# check. A Markdown name in another case, such as x.MD, is not Markdown to
# rubocop-md, so the script leaves it out. The files follow --, which brew
# reads as the end of its options. GitHub reads workflow files only directly in
# .github/workflows/, so the folders below it hold no workflows.
#
# It checks the files in the checkout and does not read git's index: on a disk
# that ignores case, two tracked paths that differ only in case, such as
# docs/Guide.md and docs/guide.md, are one file, so the script sees one; a pull
# request that adds such a pair shows both in its diff for the reviewer.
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

# Reads one sorted, NUL-separated list into the array named list_items. A
# file whose name starts with a dot stops the script: a name that is only a dot
# and an extension, such as .rb, .yml or .md, has no extension to Ruby
# (File.extname gives ""), so brew style, which sorts the files by that
# extension, checks it as no kind of file; and whether RuboCop takes any other
# dot-leading name, such as .hidden.rb, depends on the folder names in its full
# path. A file in a folder whose name starts with a dot, such as .github/, is
# not affected: the rule is about the file's own name.
#
# A path with a * is a file pattern to RuboCop (Dir[] in its TargetFinder),
# where ? [ ] { } and \ are pattern characters as well, so the file itself is
# never inspected; any of these characters anywhere in a listed path stops the
# script, since no ordinary tap file has one.
list_items=()
read_list()
{
  list_items=()
  local path
  local base
  local char
  while IFS= read -r -d '' path
  do
    path="${path#./}"
    base="${path##*/}"
    if [[ "${base}" == -* ]]
    then
      echo "style-tap: ${path} starts with -, which a command can read as an option; rename it" >&2
      exit 1
    fi
    if [[ "${base}" == .* ]]
    then
      echo "style-tap: ${path} starts with a dot; this script passes no such name to brew style, because whether brew style checks it depends on the name and on the folder names of the checkout; rename it" >&2
      exit 1
    fi
    for char in '*' '?' '[' ']' '{' '}' "\\"
    do
      if [[ "${path}" == *"${char}"* ]]
      then
        echo "style-tap: ${path} has a character that brew style can read as a file pattern (* ? [ ] { } or \\); rename it" >&2
        exit 1
      fi
    done
    list_items+=("${path}")
  done <"$1"
}

# The casks are listed in any case, since on a disk that ignores case, as on
# the macOS runners, Homebrew loads Casks/k/x.RB as a cask; brew style takes
# only .rb as Ruby, so another case stops the script.
if ! find Casks -type f -iname '*.rb' -print0 >"${work}/found" ||
  ! LC_ALL=C sort -z "${work}/found" >"${work}/casks"
then
  echo "style-tap: could not list the casks" >&2
  exit 1
fi
read_list "${work}/casks"
casks=(${list_items[@]+"${list_items[@]}"})
for path in ${casks[@]+"${casks[@]}"}
do
  if [[ "${path}" != *.rb ]]
  then
    echo "style-tap: ${path} is named .${path##*.}, which Homebrew can load as a cask but brew style does not check; rename it to .rb" >&2
    exit 1
  fi
done
if [[ "${#casks[@]}" -eq 0 ]]
then
  echo "style-tap: found no cask files under Casks/" >&2
  exit 1
fi

# The workflows are listed in any case too: GitHub may run caps.YML as a
# workflow (its documents do not say), and brew style gives only .yml to
# actionlint, so another case stops the script.
if ! find .github/workflows -maxdepth 1 -type f \( -iname '*.yml' -o -iname '*.yaml' \) -print0 >"${work}/found" ||
  ! LC_ALL=C sort -z "${work}/found" >"${work}/workflows"
then
  echo "style-tap: could not list the workflows" >&2
  exit 1
fi
read_list "${work}/workflows"
workflows=(${list_items[@]+"${list_items[@]}"})
for path in ${workflows[@]+"${workflows[@]}"}
do
  if [[ "${path}" != *.yml && "${path}" != *.yaml ]]
  then
    echo "style-tap: ${path} is named .${path##*.}, which GitHub may run as a workflow but brew style does not check; rename it to .yml" >&2
    exit 1
  fi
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
