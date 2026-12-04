#!/bin/bash
# Lints every script in scripts/ with one pinned release of shellcheck, so a
# newer release, or a change in Homebrew's shell style, cannot change the
# verdict: the pin below changes only through a reviewed change in this
# repository.
#
# With no argument it downloads the pinned release for an Apple silicon Mac,
# the platform of the tests workflow's runner, into a temporary folder,
# checks its sha256 against the pin and stops on any failure; nothing is
# installed. With an argument it runs that shellcheck instead, after checking
# that it reports the pinned version.
#
# Usage: scripts/lint-scripts.sh [path-to-shellcheck]

set -euo pipefail

version="0.12.0"
asset="shellcheck-v${version}.darwin.aarch64.tar.gz"
url="https://github.com/koalaman/shellcheck/releases/download/v${version}/${asset}"
sha256="c014f7e5f766d68c9ce6f2cd322f8c2b7e531dc7ad7f008b30ec76b6d606a307"

scripts="$(cd "$(dirname "$0")" && pwd)"

if [[ "$#" -gt 0 ]]
then
  shellcheck="$1"
else
  system="$(uname -s)"
  machine="$(uname -m)"
  platform="${system} ${machine}"
  if [[ "${platform}" != "Darwin arm64" ]]
  then
    echo "lint-scripts: no pinned shellcheck for ${platform}; pass the path of a shellcheck ${version} binary" >&2
    exit 1
  fi
  work="$(mktemp -d)"
  trap 'rm -rf "${work}"' EXIT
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
  tar -xzf "${work}/${asset}" -C "${work}"
  shellcheck="${work}/shellcheck-v${version}/shellcheck"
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

cd "${scripts}/.."
"${shellcheck}" --shell=bash --enable=all --external-sources scripts/*.sh
