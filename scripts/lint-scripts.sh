#!/bin/bash
# Checks every file under scripts/, at any depth, with bash -n and then with
# one pinned release of shellcheck, so a newer release, or a change in
# Homebrew's shell style, cannot change the verdict: the pin below changes
# only through a reviewed change in this repository.
#
# Every file under scripts/ must be a script named .sh. Before anything runs,
# the lint stops with a message on a file that is not named .sh, on scripts/
# being a symbolic link, on a symbolic link under scripts/, on a script whose
# name starts with -, on finding no script, and on a script that bash -n
# rejects. It does not run when the path it is called by, or the folder part
# of that path, is a symbolic link.
#
# It checks the files in the checkout and does not read git's index: on a disk
# that ignores case, two tracked paths that differ only in case, such as
# scripts/Release.sh and scripts/release.sh, are one file, so the lint sees
# one; a pull request that adds such a pair shows both in its diff for the
# reviewer.
#
# With no argument it then downloads the pinned release for an Apple silicon
# Mac, the platform of the tests workflow's runner, into a temporary folder,
# checks its sha256 against the pin and stops on any failure; nothing is
# installed. With an argument it runs that shellcheck instead, after checking
# that it reports the pinned version.
#
# The lint runs with --norc and without SHELLCHECK_OPTS, so no rc file (the
# .shellcheckrc and shellcheckrc files), no .editorconfig or editorconfig.ini,
# inside or outside the repository, and no SHELLCHECK_OPTS changes the checks.
#
# Usage: scripts/lint-scripts.sh [path-to-shellcheck]

set -euo pipefail
unset SHELLCHECK_OPTS CDPATH

version="0.12.0"
asset="shellcheck-v${version}.darwin.aarch64.tar.gz"
url="https://github.com/koalaman/shellcheck/releases/download/v${version}/${asset}"
sha256="c014f7e5f766d68c9ce6f2cd322f8c2b7e531dc7ad7f008b30ec76b6d606a307"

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
  echo "lint-scripts: $0 is a symbolic link; this script does not run through a symbolic link" >&2
  exit 1
fi
if [[ -L "${called_from}" ]]
then
  echo "lint-scripts: ${called_from} is a symbolic link; this script does not run from a scripts folder that is a symbolic link" >&2
  exit 1
fi

# The root is the checkout's physical folder: cd -P walks the script's own
# path as the kernel does, so a link followed by .. leads to the link target's
# parent, and pwd -P names the folder it reached. The -- keeps a path that
# starts with - from being read as an option. The x after pwd keeps a newline
# that ends the folder name, which a command substitution would strip; then the
# x and the newline pwd adds go. CDPATH is unset above, so cd names no other
# folder.
root="$(cd -P -- "$(dirname -- "$0")/.." && pwd -P && echo x)"
root="${root%x}"
root="${root%$'\n'}"

# A shellcheck path given relative to the caller's folder is made absolute
# before the lint moves to the repository root.
shellcheck=""
if [[ "$#" -gt 0 ]]
then
  shellcheck="$1"
  if [[ "${shellcheck}" != /* ]]
  then
    shellcheck="${PWD}/${shellcheck}"
  fi
fi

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

cd "${root}"

# A symbolic link would be skipped, or would check a file outside scripts/,
# so scripts/ being a link, or any link under it, stops the lint.
if [[ -L scripts ]]
then
  echo "lint-scripts: scripts is a symbolic link; replace it with the folder" >&2
  exit 1
fi
if ! find scripts -type l -print0 >"${work}/links"
then
  echo "lint-scripts: could not look for links under scripts/" >&2
  exit 1
fi
links=0
while IFS= read -r -d '' link
do
  echo "lint-scripts: ${link} is a symbolic link; replace it with what it points to, or remove it" >&2
  links=1
done <"${work}/links"
if [[ "${links}" -ne 0 ]]
then
  exit 1
fi

# A file that is not named .sh would get no check, so it stops the lint.
if ! find scripts -type f ! -name '*.sh' -print0 >"${work}/others"
then
  echo "lint-scripts: could not list the files under scripts/" >&2
  exit 1
fi
others=0
while IFS= read -r -d '' other
do
  echo "lint-scripts: ${other} does not end in .sh, so the lint would not check it; rename it to a name that ends in .sh and does not start with -" >&2
  others=1
done <"${work}/others"
if [[ "${others}" -ne 0 ]]
then
  exit 1
fi

# One list for both checks: every .sh file under scripts/, NUL-separated and in
# byte order, relative to the repository root.
if ! find scripts -type f -name '*.sh' -print0 >"${work}/found" ||
  ! LC_ALL=C sort -z "${work}/found" >"${work}/scripts"
then
  echo "lint-scripts: could not list the scripts" >&2
  exit 1
fi
scripts=()
while IFS= read -r -d '' script
do
  if [[ "${script##*/}" == -* ]]
  then
    echo "lint-scripts: ${script} starts with -, which this script's naming rule does not allow; rename it" >&2
    exit 1
  fi
  scripts+=("${script}")
done <"${work}/scripts"
if [[ "${#scripts[@]}" -eq 0 ]]
then
  echo "lint-scripts: found no scripts under scripts/" >&2
  exit 1
fi

syntax=0
for script in "${scripts[@]}"
do
  /bin/bash -n "${script}" || syntax=1
done
if [[ "${syntax}" -ne 0 ]]
then
  echo "lint-scripts: bash -n failed, so shellcheck did not run" >&2
  exit 1
fi

if [[ -z "${shellcheck}" ]]
then
  system="$(uname -s)"
  machine="$(uname -m)"
  platform="${system} ${machine}"
  if [[ "${platform}" != "Darwin arm64" ]]
  then
    echo "lint-scripts: no pinned shellcheck for ${platform}; pass the path of a shellcheck ${version} binary" >&2
    exit 1
  fi
  if ! curl --fail --silent --show-error --location --retry 3 --output "${work}/${asset}" "${url}"
  then
    echo "lint-scripts: could not download ${url}" >&2
    exit 1
  fi
  # shasum reads the archive on stdin, so its line holds no file name: given a
  # name with a backslash or a newline, the shasum of macOS puts a backslash
  # before the digest.
  actual="$(shasum -a 256 <"${work}/${asset}")"
  actual="${actual%% *}"
  if [[ "${actual}" != "${sha256}" ]]
  then
    echo "lint-scripts: ${asset} has sha256 ${actual}, expected ${sha256}" >&2
    exit 1
  fi
  if ! tar -xzf "${work}/${asset}" -C "${work}"
  then
    echo "lint-scripts: could not unpack ${asset}" >&2
    exit 1
  fi
  shellcheck="${work}/shellcheck-v${version}/shellcheck"
  if [[ ! -f "${shellcheck}" ]]
  then
    echo "lint-scripts: ${asset} holds no shellcheck-v${version}/shellcheck" >&2
    exit 1
  fi
fi

if ! reported="$("${shellcheck}" --version 2>&1)"
then
  echo "lint-scripts: ${shellcheck} --version failed" >&2
  exit 1
fi
if [[ $'\n'"${reported}"$'\n' != *$'\n'"version: ${version}"$'\n'* ]]
then
  echo "lint-scripts: ${shellcheck} is not shellcheck ${version}" >&2
  exit 1
fi

"${shellcheck}" --norc --shell=bash --enable=all --external-sources -- "${scripts[@]}"
finished=1
