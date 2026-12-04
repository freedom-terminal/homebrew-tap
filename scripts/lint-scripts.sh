#!/bin/bash
# Checks every shell script under scripts/, at any depth, with bash -n and then
# with one pinned release of shellcheck, so a newer release, or a change in
# Homebrew's shell style, cannot change the verdict: the pin below changes
# only through a reviewed change in this repository.
#
# With no argument it downloads the pinned release for an Apple silicon Mac,
# the platform of the tests workflow's runner, into a temporary folder,
# checks its sha256 against the pin and stops on any failure; nothing is
# installed. With an argument it runs that shellcheck instead, after checking
# that it reports the pinned version.
#
# The lint runs with --norc and without SHELLCHECK_OPTS, so no rc file (the
# .shellcheckrc and shellcheckrc files), no .editorconfig or editorconfig.ini,
# inside or outside the repository, and no SHELLCHECK_OPTS changes the checks.
# A symbolic link under scripts/, or a script whose name starts with -, stops
# the lint with a message instead of being skipped.
#
# Usage: scripts/lint-scripts.sh [path-to-shellcheck]

set -euo pipefail
unset SHELLCHECK_OPTS CDPATH

version="0.12.0"
asset="shellcheck-v${version}.darwin.aarch64.tar.gz"
url="https://github.com/koalaman/shellcheck/releases/download/v${version}/${asset}"
sha256="c014f7e5f766d68c9ce6f2cd322f8c2b7e531dc7ad7f008b30ec76b6d606a307"

# The x after pwd keeps a newline that ends the folder name, which a command
# substitution would strip; then the x and the newline pwd adds go. CDPATH is
# unset above, so cd names no other folder.
root="$(cd "$(dirname "$0")/.." && pwd && echo x)"
root="${root%x}"
root="${root%$'\n'}"
if [[ -z "${root}" ]]
then
  echo "lint-scripts: could not find the repository root" >&2
  exit 1
fi
work="$(mktemp -d)"
if [[ "${work}" != /* ]]
then
  work="${PWD}/${work}"
fi
trap 'rm -rf "${work}"' EXIT

if [[ "$#" -gt 0 ]]
then
  shellcheck="$1"
  if [[ "${shellcheck}" != /* ]]
  then
    shellcheck="${PWD}/${shellcheck}"
  fi
else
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
  actual="$(shasum -a 256 "${work}/${asset}")"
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

# One list for both checks: every .sh file under scripts/, NUL-separated and in
# byte order, relative to the repository root.
cd "${root}"
# A symbolic link would be skipped, or would check a file outside scripts/,
# so any link under scripts/ stops the lint.
if ! find scripts -type l -print0 >"${work}/links"
then
  echo "lint-scripts: could not look for links under scripts/" >&2
  exit 1
fi
links=0
while IFS= read -r -d '' link
do
  echo "lint-scripts: ${link} is a symbolic link; replace it with the file" >&2
  links=1
done <"${work}/links"
if [[ "${links}" -ne 0 ]]
then
  exit 1
fi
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
    echo "lint-scripts: ${script} starts with -, which a command can read as an option; rename it" >&2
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

"${shellcheck}" --norc --shell=bash --enable=all --external-sources -- "${scripts[@]}"
