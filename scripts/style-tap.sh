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
# This script passes plain paths only, and it stops with a message, before brew
# runs, on any listed file it does not pass. Each cask, workflow and Markdown
# path, as listed from the checkout, holds only ASCII letters, digits, dot,
# underscore, dash and slash, no folder or file name in it starts with -, and
# the file's own name does not start with a dot (a folder such as .github/ is
# fine). It passes casks named .rb and workflows named .yml only, in small
# letters, and no workflow named actionlint, whatever the case of its
# extension. It also stops on an empty list of casks or workflows, on a
# symbolic link anywhere outside .git (a linked Casks/, .github/ or
# .github/workflows/ folder, links among the files it looks for and links to
# folders on the way to them), and on a checkout folder
# whose physical path holds one of * ? [ ] { } or \. It lists the files from a
# walk of the checkout, so each folder name is spelled as on disk, and it takes
# casks only under a folder spelled Casks and workflows only in one spelled
# .github/workflows; under any other spelling the list is empty and the script
# stops. A Markdown name whose extension is not one of rubocop-md's, which are
# in small letters, such as x.MD, is not listed. The files follow --, which
# brew reads as the end of its options.
# GitHub reads workflow files only directly in .github/workflows/, so the
# folders below it hold no workflows. The script does not run when the path
# it is called by, or the folder part of that path, is a symbolic link, nor
# with a file named .rubocop at the checkout's root.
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

# This script does not run through a symbolic link: not when the path it is
# called by is a link, whose folder would give a root that does not hold the
# script, and not when the folder part of that path is a link, through which
# the physical step to the root below would land in the link's target. The x
# keeps a newline that ends the folder's name.
called_from="$(dirname -- "$0" && echo x)"
called_from="${called_from%x}"
called_from="${called_from%$'\n'}"
if [[ -L "$0" ]]
then
  echo "style-tap: $0 is a symbolic link; this script does not run through a symbolic link" >&2
  exit 1
fi
if [[ -L "${called_from}" ]]
then
  echo "style-tap: ${called_from} is a symbolic link; this script does not run from a scripts folder that is a symbolic link" >&2
  exit 1
fi

# The root is the checkout's physical folder: cd -P walks the script's own
# path as the kernel does, so a link followed by .. leads to the link target's
# parent, and pwd -P names the folder it reached; a symbolic link on the way
# cannot stand in for the real path. The -- keeps a path that starts with -
# from being read as an option. The x after pwd keeps a newline that ends the
# folder name, which a command substitution would strip; then the x and the
# newline pwd adds go. CDPATH is unset above, so cd names no other folder.
root="$(cd -P -- "$(dirname -- "$0")/.." && pwd -P && echo x)"
root="${root%x}"
root="${root%$'\n'}"
cd "${root}"

# Homebrew works with each file's full path, which starts with this folder, so
# the folder's physical path may not hold one of * ? [ ] { } or \. A space or
# a newline in it is fine.
for char in '*' '?' '[' ']' '{' '}' "\\"
do
  if [[ "${root}" == *"${char}"* ]]
  then
    echo "style-tap: the checkout folder ${root} has one of * ? [ ] { } or \\ in its path; this script does not run brew style from such a folder; move the checkout" >&2
    exit 1
  fi
done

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

# This script does not run with a file named .rubocop at the checkout's root:
# RuboCop reads extra options from such a file in the folder it runs in, and
# options such as --changed can leave the file list empty (see ArgumentsFile in
# RuboCop). For a checkout that is not inside another installed tap or
# Homebrew's Library folder, brew style runs RuboCop in this root (see
# style.rb). A folder named .rubocop is fine. This comes before the link guard,
# so a .rubocop that is a link to a file gets this stop, whose removal passes.
if [[ -e .rubocop && ! -d .rubocop ]]
then
  echo "style-tap: .rubocop is at the checkout's root; this script does not run with a file named .rubocop there; remove it" >&2
  exit 1
fi

# The walks below start at the root, do not follow links and take files only,
# so a symbolic link would be left out of every list; any link outside .git
# stops the script instead.
if ! find . -path ./.git -prune -o -type l -print0 >"${work}/links"
then
  echo "style-tap: could not look for links" >&2
  exit 1
fi
links=0
while IFS= read -r -d '' link
do
  echo "style-tap: ${link#./} is a symbolic link; replace it with what it points to, or remove it" >&2
  links=1
done <"${work}/links"
if [[ "${links}" -ne 0 ]]
then
  exit 1
fi

# Reads one sorted, NUL-separated list into the array named list_items, and
# stops on a path this script does not pass to brew style. A plain path holds
# only ASCII letters, digits, dot, underscore, dash and slash (the characters
# are written out, so no locale widens a range), and no folder or file name in
# it starts with -. The file's own name may not start with a dot; a folder
# whose name starts with a dot, such as .github/, is fine.
plain="[abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789._/-]"
list_items=()
read_list()
{
  list_items=()
  local path
  local base
  while IFS= read -r -d '' path
  do
    path="${path#./}"
    base="${path##*/}"
    if [[ -n "${path//${plain}/}" ]] || [[ "/${path}" == */-* ]]
    then
      echo "style-tap: ${path} is not a plain path; this script passes only paths of ASCII letters, digits, dot, underscore, dash and slash, with no name that starts with -; rename it" >&2
      exit 1
    fi
    if [[ "${base}" == .* ]]
    then
      echo "style-tap: ${path} starts with a dot; this script passes no file whose name starts with a dot; rename it" >&2
      exit 1
    fi
    list_items+=("${path}")
  done <"$1"
}

# Every list is built from a walk that starts at the checkout's root, so each
# folder name in a listed path is spelled as it is on disk, and the folder
# tests use exact case: a folder spelled casks, .GitHub or .github/Workflows
# gives an empty list on any disk, where a walk started from the folder's name
# would, on a disk that ignores case, pass it as Casks or .github/workflows.
# The extension test ignores case, so a cask whose extension is not .rb in
# small letters, such as x.RB, stops the script instead of being left out.
if ! find . -path ./.git -prune -o -type f -path './Casks/*' -iname '*.rb' -print0 >"${work}/found" ||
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
    echo "style-tap: ${path} is named .${path##*.}; this script passes casks named .rb only; rename it to .rb" >&2
    exit 1
  fi
done
if [[ "${#casks[@]}" -eq 0 ]]
then
  echo "style-tap: found no cask files under Casks/" >&2
  exit 1
fi

# The workflows are the files directly in .github/workflows (depth 3 from the
# root), listed in any case too, so a workflow whose extension is not .yml in
# small letters, such as x.YML or x.yaml, stops the script instead of being
# left out. A workflow named actionlint, whatever the case of its extension,
# stops it as well: Homebrew skips actionlint for every workflow when one is
# named actionlint.yml (see style.rb). That test comes first, so its message
# gives a name that passes, where renaming actionlint.yaml to .yml would not.
if ! find . -maxdepth 3 -path ./.git -prune -o -type f -path './.github/workflows/*' \( -iname '*.yml' -o -iname '*.yaml' \) -print0 >"${work}/found" ||
  ! LC_ALL=C sort -z "${work}/found" >"${work}/workflows"
then
  echo "style-tap: could not list the workflows" >&2
  exit 1
fi
read_list "${work}/workflows"
workflows=(${list_items[@]+"${list_items[@]}"})
for path in ${workflows[@]+"${workflows[@]}"}
do
  if [[ "${path%.*}" == .github/workflows/actionlint ]]
  then
    echo "style-tap: ${path} is named actionlint; this script passes no workflow by that name; rename it, for example to lint-workflows.yml" >&2
    exit 1
  fi
  if [[ "${path}" != *.yml && "${path}" != *.yaml ]]
  then
    echo "style-tap: ${path} is named .${path##*.}; this script passes workflows named .yml only; rename it to .yml" >&2
    exit 1
  fi
  if [[ "${path}" == *.yaml ]]
  then
    echo "style-tap: ${path} is named .yaml; this script passes workflows named .yml only; rename it to .yml" >&2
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
