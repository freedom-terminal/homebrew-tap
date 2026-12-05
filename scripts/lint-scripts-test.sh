#!/bin/bash
# Tests for lint-scripts.sh. Each case runs a copy of the script in its own
# repository tree, which holds a script in a folder below scripts/, and
# compares the exit status and the whole output.
#
# Offline, stubs for curl, uname, shasum and tar (and in some cases mktemp,
# rm, find or sort) come first on PATH or a stub is named as the shellcheck to
# use, so nothing is downloaded. With --online, one more case downloads the
# pinned release itself, as the tests workflow does, and lints a tree of clean
# scripts and two planted findings, one in a script three folders down and one
# in a script whose first line does not start with #!, which the lint passes
# to shellcheck directly like every other script: the lint fails with the
# whole reports of both findings and nothing for the clean scripts.
# One run serves both: the tests workflow's own lint step is the run on a
# clean tree that must pass, so a second download would prove nothing more.
# --online needs an Apple silicon Mac.
#
# The version, URL and sha256 below are written here on their own, not read
# from lint-scripts.sh, so a change to the pin changes both files.
#
# Usage: scripts/lint-scripts-test.sh [--online]

set -euo pipefail
# cd runs inside command substitutions below; a CDPATH from the caller would
# make it print the folder and name another one.
unset CDPATH
# No stub setting may come from the caller: each case names the ones it uses.
unset "${!STUB_@}"
# Every run sorts in a locale whose order is not byte order (a capital letter
# sorts among the small ones), so a list the lint sorts without LC_ALL=C comes
# out in another order, whatever locale the caller has.
export LC_ALL=en_US.UTF-8

scripts="$(cd -P -- "$(dirname -- "$0")" && pwd -P)"
work="$(mktemp -d)"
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
failures=0
asset="shellcheck-v0.12.0.darwin.aarch64.tar.gz"
url="https://github.com/koalaman/shellcheck/releases/download/v0.12.0/${asset}"
pinned="c014f7e5f766d68c9ce6f2cd322f8c2b7e531dc7ad7f008b30ec76b6d606a307"
# The sha256 of the bytes the curl stub saves in place of the release.
wrong="$(printf 'not the release\n' | /usr/bin/shasum -a 256)"
wrong="${wrong%% *}"
dollar='$'

mkdir -p "${work}/bin" "${work}/temp-bin" "${work}/rm-bin" "${work}/fail-bin"
# When STUB_CALLS is set, the curl, uname, shasum and tar stubs each add their
# name to that file when they run, so a case can show that none of them ran.
# curl records its arguments when STUB_CURL_LOG is set, then fails, or writes
# bytes that are not the release to its --output file.
cat >"${work}/bin/curl" <<'STUB'
#!/bin/bash
set -euo pipefail
[[ -z "${STUB_CALLS-}" ]] || echo "curl" >>"${STUB_CALLS}"
if [[ -n "${STUB_CURL_LOG-}" ]]
then
  printf '%s\n' "$@" >"${STUB_CURL_LOG}"
fi
output=""
while [[ "$#" -gt 0 ]]
do
  [[ "$1" == "--output" ]] && output="$2"
  shift
done
case "${STUB_CURL:?STUB_CURL must say fail or wrong}" in
  fail)
    echo "curl: (22) The requested URL returned error: 404" >&2
    exit 22
    ;;
  *)
    printf 'not the release\n' >"${output}"
    ;;
esac
STUB
# uname reports the system and machine the case gives.
cat >"${work}/bin/uname" <<'STUB'
#!/bin/bash
[[ -z "${STUB_CALLS-}" ]] || echo "uname" >>"${STUB_CALLS}"
case "${1-}" in
  -s) echo "${STUB_SYSTEM:?STUB_SYSTEM must name the system}" ;;
  -m) echo "${STUB_MACHINE:?STUB_MACHINE must name the machine}" ;;
  *) exit 1 ;;
esac
STUB
# shasum reports the pinned sha256 when STUB_SHASUM is set, in the form the
# real one gives for stdin, so a case can reach the steps after the check;
# otherwise it is the real shasum.
cat >"${work}/bin/shasum" <<'STUB'
#!/bin/bash
[[ -z "${STUB_CALLS-}" ]] || echo "shasum" >>"${STUB_CALLS}"
if [[ -n "${STUB_SHASUM-}" ]]
then
  echo "${STUB_SHASUM}  -"
  exit 0
fi
exec /usr/bin/shasum "$@"
STUB
# tar fails, unpacks nothing, unpacks a folder where the release's binary
# belongs, or unpacks the named shellcheck stub as the release's binary into
# the folder given with -C.
cat >"${work}/bin/tar" <<'STUB'
#!/bin/bash
set -euo pipefail
[[ -z "${STUB_CALLS-}" ]] || echo "tar" >>"${STUB_CALLS}"
folder=""
while [[ "$#" -gt 0 ]]
do
  [[ "$1" == "-C" ]] && folder="$2"
  shift
done
case "${STUB_TAR:?STUB_TAR must say fail, empty, folder or release}" in
  fail)
    echo "tar: the stub cannot unpack this" >&2
    exit 1
    ;;
  empty) ;;
  folder)
    mkdir -p "${folder}/shellcheck-v0.12.0/shellcheck"
    ;;
  *)
    mkdir -p "${folder}/shellcheck-v0.12.0"
    cp "${STUB_TAR}" "${folder}/shellcheck-v0.12.0/shellcheck"
    ;;
esac
STUB
# A shellcheck on PATH must never run: the lint uses the pinned release or
# the binary it is given.
printf '#!/bin/bash\necho "shellcheck from PATH ran"\n' >"${work}/bin/shellcheck"
# A shellcheck to name: every call, --version included, first adds a line to
# STUB_LOG.calls, so a case can show that nothing ran. Its --version reports
# STUB_VERSION or fails, and otherwise it records the physical folder it runs
# in (the x keeps a newline that ends the folder's name, which a command
# substitution would strip), whether SHELLCHECK_OPTS reached it, how many
# arguments it got and each argument followed by a NUL, so a space or a
# newline inside a name cannot pass for two arguments; then it prints one
# finding and exits with STUB_STATUS.
cat >"${work}/named-shellcheck" <<'STUB'
#!/bin/bash
echo "called with ${1-no argument}" >>"${STUB_LOG:?STUB_LOG must name the log}.calls"
if [[ "${1-}" == "--version" ]]
then
  if [[ "${STUB_VERSION:?STUB_VERSION must name the version}" == "fail" ]]
  then
    echo "the stub cannot report its version" >&2
    exit 2
  fi
  printf 'ShellCheck - shell script analysis tool\nversion: %s\nlicense: GNU General Public License, version 3\n' "${STUB_VERSION}"
  exit 0
fi
folder="$(pwd -P && echo x)"
folder="${folder%x}"
folder="${folder%$'\n'}"
{
  printf '%s\0' "${folder}"
  echo "SHELLCHECK_OPTS ${SHELLCHECK_OPTS-unset}"
  echo "$#"
  printf '%s\0' "$@"
} >"${STUB_LOG:?STUB_LOG must name the log}"
echo "a finding from the named shellcheck"
exit "${STUB_STATUS:?STUB_STATUS must name the status}"
STUB
# A mktemp, for the cases that put it first on PATH, that makes the folder
# STUB_TEMP names, notes that it did beside it, and prints the folder's name.
cat >"${work}/temp-bin/mktemp" <<'STUB'
#!/bin/bash
set -euo pipefail
mkdir "${STUB_TEMP:?STUB_TEMP must name the folder}"
: >"${STUB_TEMP}.made"
echo "${STUB_TEMP}"
STUB
# An rm, for the cases that put it first on PATH, that says so and fails.
printf '#!/bin/bash\necho "rm: the stub removes nothing" >&2\nexit 1\n' >"${work}/rm-bin/rm"
# A find and a sort, for the cases that put them first on PATH, that run the
# real tool except on the call numbered STUB_FIND_FAIL or STUB_SORT_FAIL: there
# they print the first NUL-terminated path the real tool gives, say how many
# paths they printed, and fail. Each counts its calls in STUB_COUNT with its
# own name added.
cat >"${work}/fail-bin/find" <<'STUB'
#!/bin/bash
set -euo pipefail
tool="${0##*/}"
case "${tool}" in
  find) fail_call="${STUB_FIND_FAIL:-0}" ;;
  *) fail_call="${STUB_SORT_FAIL:-0}" ;;
esac
count_file="${STUB_COUNT:?STUB_COUNT must name the count file}.${tool}"
count=0
if [[ -e "${count_file}" ]]
then
  count="$(cat "${count_file}")"
fi
count=$((count + 1))
echo "${count}" >"${count_file}"
if [[ "${count}" -ne "${fail_call}" ]]
then
  exec "/usr/bin/${tool}" "$@"
fi
printed=0
if IFS= read -r -d '' path < <("/usr/bin/${tool}" "$@")
then
  printf '%s\0' "${path}"
  printed=1
fi
noun="paths"
if [[ "${printed}" -eq 1 ]]
then
  noun="path"
fi
echo "${tool}: the stub failed after printing ${printed} ${noun}" >&2
exit 1
STUB
cp "${work}/fail-bin/find" "${work}/fail-bin/sort"
chmod +x "${work}/bin/curl" "${work}/bin/uname" "${work}/bin/shasum" "${work}/bin/tar" "${work}/bin/shellcheck" "${work}/named-shellcheck" "${work}/temp-bin/mktemp" "${work}/rm-bin/rm" "${work}/fail-bin/find" "${work}/fail-bin/sort"

# Builds a repository tree with the lint script, scripts beside it, one of them
# with a capital letter, one in a folder below scripts/, one three folders
# down, one whose name holds a newline and one whose name holds a space, and an
# empty folder named like a script. The lint script is the only executable
# file. The tree also holds a script that only defines a function and whose
# first line does not start with #! (scripts/lib/common.sh), an empty script
# (scripts/lib/empty.sh) and a script whose last line has no newline
# (scripts/lib/release/last-line.sh), all given to bash -n and shellcheck
# directly like every other script, so a lint that took only the files whose
# first line starts with #!, the executable files, the files that are not
# empty or the files that end in a newline would miss them. Two scripts
# differ only in punctuation (scripts/lib/a-b.sh and scripts/lib/a_b.sh) and
# scripts/newline.sh differs from scripts/new<newline>line.sh only in the
# newline, so a sort that merges lines whose letters or printing characters
# match would drop one. In byte order, which puts the capital letter first, the
# scripts are scripts/Upper.sh, scripts/a.sh, scripts/lib/a-b.sh,
# scripts/lib/a_b.sh, scripts/lib/common.sh, scripts/lib/empty.sh,
# scripts/lib/nested.sh, scripts/lib/release/check.sh,
# scripts/lib/release/last-line.sh, scripts/lint-scripts.sh,
# scripts/new<newline>line.sh, scripts/newline.sh and scripts/with space.sh.
make_tree()
{
  local tree="$1"
  mkdir -p "${tree}/scripts/lib/release" "${tree}/scripts/lib/folder.sh"
  cp "${scripts}/lint-scripts.sh" "${tree}/scripts/"
  printf '#!/bin/bash\necho "upper"\n' >"${tree}/scripts/Upper.sh"
  printf '#!/bin/bash\necho "a"\n' >"${tree}/scripts/a.sh"
  printf '#!/bin/bash\necho "nested"\n' >"${tree}/scripts/lib/nested.sh"
  printf '#!/bin/bash\necho "check"\n' >"${tree}/scripts/lib/release/check.sh"
  printf '#!/bin/bash\necho "newline"\n' >"${tree}/scripts/new"$'\n'"line.sh"
  printf '#!/bin/bash\necho "space"\n' >"${tree}/scripts/with space.sh"
  printf '%s\n' 'say_common()' '{' '  echo "common"' '}' >"${tree}/scripts/lib/common.sh"
  : >"${tree}/scripts/lib/empty.sh"
  printf '#!/bin/bash\necho "last line"' >"${tree}/scripts/lib/release/last-line.sh"
  printf '#!/bin/bash\necho "a-b"\n' >"${tree}/scripts/lib/a-b.sh"
  printf '#!/bin/bash\necho "a_b"\n' >"${tree}/scripts/lib/a_b.sh"
  printf '#!/bin/bash\necho "no newline in the name"\n' >"${tree}/scripts/newline.sh"
}

# Writes the given lines, each a whole line, as the expected output.
expect_output()
{
  : >"${work}/expected"
  if [[ "$#" -gt 0 ]]
  then
    printf '%s\n' "$@" >"${work}/expected"
  fi
}

# Sets physical_root to the physical path of the named folder, keeping a
# newline that ends its name.
physical_of()
{
  physical_root="$(cd "$1" && pwd -P && echo x)"
  physical_root="${physical_root%x}"
  physical_root="${physical_root%$'\n'}"
}

# Writes what the named shellcheck logs when run in the named tree with the
# given arguments and without SHELLCHECK_OPTS: the tree's physical root
# followed by a NUL, that line, the count, then each argument followed by a
# NUL.
expect_arguments()
{
  physical_of "$1"
  shift
  {
    printf '%s\0' "${physical_root}"
    echo "SHELLCHECK_OPTS unset"
    echo "$#"
    printf '%s\0' "$@"
  } >"${work}/expected"
}

# Adds to the output every call the named shellcheck got for the given log, so a
# case that must run nothing fails when anything ran, --version included.
note_calls()
{
  if [[ -e "$1.calls" ]]
  then
    sed 's/^/shellcheck ran, /' "$1.calls" >>"${work}/out"
  fi
}

# Copies a stub's log as the output to compare, or leaves the output empty
# when the stub never ran, so a failing case cannot stop the test.
copy_log()
{
  : >"${work}/out"
  if [[ -e "$1" ]]
  then
    cp "$1" "${work}/out"
  fi
}

# Passes the case when the run exited with the expected status and printed
# exactly the expected output.
verdict()
{
  local name="$1"
  local expected_status="$2"
  local status="$3"
  if [[ "${status}" -eq "${expected_status}" ]] && cmp -s "${work}/expected" "${work}/out"
  then
    echo "PASS ${name}"
  else
    echo "FAIL ${name}: exit ${status}, expected ${expected_status}"
    echo "  expected output:"
    tr '\0' '|' <"${work}/expected" | sed 's/^/    /'
    echo
    echo "  output:"
    tr '\0' '|' <"${work}/out" | sed 's/^/    /'
    echo
    failures=$((failures + 1))
  fi
}

# Runs the lint in the named tree with no shellcheck named, on an Apple silicon
# Mac, with every stub ready to carry the download through to an unpacked
# binary, the named shellcheck. The output gets a line for each run of uname,
# curl, shasum or tar and for each call the binary got, so a stop placed after
# the platform check, the download or the version check shows. Any arguments
# after the tree go before the script, as with env. Sets status.
run_stopped()
{
  local tree="$1"
  shift
  status=0
  STUB_CALLS="${tree}.calls" STUB_CURL=wrong STUB_SHASUM="${pinned}" STUB_TAR="${work}/named-shellcheck" STUB_VERSION=0.12.0 STUB_STATUS=0 STUB_LOG="${tree}.log" STUB_SYSTEM=Darwin STUB_MACHINE=arm64 PATH="${work}/bin:${PATH}" "$@" "${tree}/scripts/lint-scripts.sh" >"${work}/out" 2>&1 || status="$?"
  if [[ -e "${tree}.calls" ]]
  then
    sed 's/$/ ran/' "${tree}.calls" >>"${work}/out"
  fi
  note_calls "${tree}.log"
}

tree_arguments=(--norc --shell=bash --enable=all --external-sources -- scripts/Upper.sh scripts/a.sh scripts/lib/a-b.sh scripts/lib/a_b.sh scripts/lib/common.sh scripts/lib/empty.sh scripts/lib/nested.sh scripts/lib/release/check.sh scripts/lib/release/last-line.sh scripts/lint-scripts.sh "scripts/new"$'\n'"line.sh" scripts/newline.sh "scripts/with space.sh")

make_tree "${work}/download-fails"
status=0
STUB_CURL=fail STUB_SYSTEM=Darwin STUB_MACHINE=arm64 PATH="${work}/bin:${PATH}" "${work}/download-fails/scripts/lint-scripts.sh" >"${work}/out" 2>&1 || status="$?"
expect_output "curl: (22) The requested URL returned error: 404" "lint-scripts: could not download ${url}"
verdict "a failed download stops the lint" 1 "${status}"

# curl gets these flags and the URL and saves into a temporary folder given by
# its full path; the sha256 line shows that the file was saved, since only a
# saved file can give it; and the folder is gone after the run.
make_tree "${work}/curl"
status=0
STUB_CURL=wrong STUB_CURL_LOG="${work}/curl.log" STUB_SYSTEM=Darwin STUB_MACHINE=arm64 PATH="${work}/bin:${PATH}" "${work}/curl/scripts/lint-scripts.sh" >"${work}/curl.out" 2>&1 || status="$?"
# When curl never ran there is no log, and the case fails without stopping the
# test.
saved=""
if [[ -e "${work}/curl.log" ]]
then
  saved="$(sed -n 8p "${work}/curl.log")"
fi
folder="${saved%/"${asset}"}"
{
  cat "${work}/curl.out"
  if [[ -e "${work}/curl.log" ]]
  then
    sed -n '1,7p;9,$p' "${work}/curl.log"
  fi
  [[ "${saved}" == /*/"${asset}" ]] || echo "the download path is not a full path ending in ${asset}: ${saved}"
  [[ ! -e "${folder}" ]] || echo "the temporary folder ${folder} is still there"
  echo "exit ${status}"
} >"${work}/out"
expect_output "lint-scripts: ${asset} has sha256 ${wrong}, expected ${pinned}" --fail --silent --show-error --location --retry 3 --output "${url}" "exit 1"
verdict "the download runs curl with these flags and the URL, saves the file into a temporary folder, and the folder is removed" 0 0

make_tree "${work}/sha"
status=0
STUB_CURL=wrong STUB_SYSTEM=Darwin STUB_MACHINE=arm64 PATH="${work}/bin:${PATH}" "${work}/sha/scripts/lint-scripts.sh" >"${work}/out" 2>&1 || status="$?"
expect_output "lint-scripts: ${asset} has sha256 ${wrong}, expected ${pinned}"
verdict "a download with another sha256 stops the lint before anything runs" 1 "${status}"

make_tree "${work}/tar-fails"
status=0
STUB_CURL=wrong STUB_SHASUM="${pinned}" STUB_TAR=fail STUB_SYSTEM=Darwin STUB_MACHINE=arm64 PATH="${work}/bin:${PATH}" "${work}/tar-fails/scripts/lint-scripts.sh" >"${work}/out" 2>&1 || status="$?"
expect_output "tar: the stub cannot unpack this" "lint-scripts: could not unpack ${asset}"
verdict "a release that does not unpack stops the lint" 1 "${status}"

make_tree "${work}/no-binary"
status=0
STUB_CURL=wrong STUB_SHASUM="${pinned}" STUB_TAR=empty STUB_SYSTEM=Darwin STUB_MACHINE=arm64 PATH="${work}/bin:${PATH}" "${work}/no-binary/scripts/lint-scripts.sh" >"${work}/out" 2>&1 || status="$?"
expect_output "lint-scripts: ${asset} holds no shellcheck-v0.12.0/shellcheck"
verdict "a release without its shellcheck binary stops the lint" 1 "${status}"

make_tree "${work}/binary-folder"
status=0
STUB_CURL=wrong STUB_SHASUM="${pinned}" STUB_TAR=folder STUB_SYSTEM=Darwin STUB_MACHINE=arm64 PATH="${work}/bin:${PATH}" "${work}/binary-folder/scripts/lint-scripts.sh" >"${work}/out" 2>&1 || status="$?"
expect_output "lint-scripts: ${asset} holds no shellcheck-v0.12.0/shellcheck"
verdict "a release with a folder where its shellcheck binary belongs stops the lint" 1 "${status}"

# Past a matching sha256, the unpacked binary checks the scripts and decides
# the lint.
make_tree "${work}/unpacked"
status=0
STUB_CURL=wrong STUB_SHASUM="${pinned}" STUB_TAR="${work}/named-shellcheck" STUB_VERSION=0.12.0 STUB_STATUS=1 STUB_LOG="${work}/unpacked.log" STUB_SYSTEM=Darwin STUB_MACHINE=arm64 PATH="${work}/bin:${PATH}" "${work}/unpacked/scripts/lint-scripts.sh" >"${work}/out" 2>&1 || status="$?"
expect_output "a finding from the named shellcheck"
verdict "the unpacked release decides the lint" 1 "${status}"

# mktemp may name its folder relative to the caller's folder, as GNU mktemp
# does for a relative TMPDIR (the mktemp of macOS always gives a full path).
# Here that name holds a space. The lint still finds the folder after it moves
# to the repository root, and removes it after the run.
make_tree "${work}/relative-temp"
mkdir -p "${work}/caller/temp dir"
status=0
(cd "${work}/caller" && STUB_TEMP="temp dir/tmp.relative" STUB_CURL=wrong STUB_SHASUM="${pinned}" STUB_TAR="${work}/named-shellcheck" STUB_VERSION=0.12.0 STUB_STATUS=1 STUB_LOG="${work}/relative-temp.log" STUB_SYSTEM=Darwin STUB_MACHINE=arm64 PATH="${work}/temp-bin:${work}/bin:${PATH}" "${work}/relative-temp/scripts/lint-scripts.sh") >"${work}/out" 2>&1 || status="$?"
[[ -e "${work}/caller/temp dir/tmp.relative.made" ]] || echo "mktemp did not make the folder" >>"${work}/out"
[[ ! -e "${work}/caller/temp dir/tmp.relative" ]] || echo "the temporary folder is still there" >>"${work}/out"
expect_output "a finding from the named shellcheck"
verdict "a temporary folder named relative to the caller's folder is found after the move to the root, and removed" 1 "${status}"

# Only an Apple silicon Mac gets the pinned download. A Mac with another
# machine and another system with arm64 each stop after uname, before any
# download.
make_tree "${work}/intel-mac"
run_stopped "${work}/intel-mac" env STUB_MACHINE=x86_64
expect_output "lint-scripts: no pinned shellcheck for Darwin x86_64; pass the path of a shellcheck 0.12.0 binary" "uname ran" "uname ran"
verdict "a Mac with another machine needs a shellcheck binary named, and nothing is downloaded" 1 "${status}"

make_tree "${work}/arm-linux"
run_stopped "${work}/arm-linux" env STUB_SYSTEM=Linux
expect_output "lint-scripts: no pinned shellcheck for Linux arm64; pass the path of a shellcheck 0.12.0 binary" "uname ran" "uname ran"
verdict "another system with arm64 needs a shellcheck binary named, and nothing is downloaded" 1 "${status}"

make_tree "${work}/version"
status=0
STUB_VERSION=0.11.0 STUB_LOG="${work}/version.log" PATH="${work}/bin:${PATH}" "${work}/version/scripts/lint-scripts.sh" "${work}/named-shellcheck" >"${work}/out" 2>&1 || status="$?"
expect_output "lint-scripts: ${work}/named-shellcheck is not shellcheck 0.12.0"
verdict "a named shellcheck of another version stops the lint" 1 "${status}"

# The version line must be the whole line: one that goes on past 0.12.0, or
# one that only ends with version: 0.12.0, does not pass.
make_tree "${work}/version-longer"
status=0
STUB_VERSION=0.12.0.1 STUB_LOG="${work}/version-longer.log" PATH="${work}/bin:${PATH}" "${work}/version-longer/scripts/lint-scripts.sh" "${work}/named-shellcheck" >"${work}/out" 2>&1 || status="$?"
expect_output "lint-scripts: ${work}/named-shellcheck is not shellcheck 0.12.0"
verdict "a named shellcheck whose version goes on past 0.12.0 stops the lint" 1 "${status}"

make_tree "${work}/version-inside"
status=0
STUB_VERSION="0.11.0, not version: 0.12.0" STUB_LOG="${work}/version-inside.log" PATH="${work}/bin:${PATH}" "${work}/version-inside/scripts/lint-scripts.sh" "${work}/named-shellcheck" >"${work}/out" 2>&1 || status="$?"
expect_output "lint-scripts: ${work}/named-shellcheck is not shellcheck 0.12.0"
verdict "a named shellcheck whose version line only ends with version: 0.12.0 stops the lint" 1 "${status}"

make_tree "${work}/version-fails"
status=0
STUB_VERSION=fail STUB_LOG="${work}/version-fails.log" PATH="${work}/bin:${PATH}" "${work}/version-fails/scripts/lint-scripts.sh" "${work}/named-shellcheck" >"${work}/out" 2>&1 || status="$?"
expect_output "lint-scripts: ${work}/named-shellcheck --version failed"
verdict "a named shellcheck whose --version fails stops the lint" 1 "${status}"

# The named shellcheck gets --norc, the pinned flags and every script at any
# depth, and no SHELLCHECK_OPTS from the caller.
make_tree "${work}/flags"
status=0
SHELLCHECK_OPTS="--severity=error" STUB_VERSION=0.12.0 STUB_STATUS=1 STUB_LOG="${work}/flags.log" PATH="${work}/bin:${PATH}" "${work}/flags/scripts/lint-scripts.sh" "${work}/named-shellcheck" >"${work}/out" 2>&1 || status="$?"
expect_output "a finding from the named shellcheck"
verdict "a named shellcheck of the pinned version decides the lint" 1 "${status}"
expect_arguments "${work}/flags" "${tree_arguments[@]}"
copy_log "${work}/flags.log"
# The tree holds the files that make_tree says it holds.
first_two="$(head -c 2 "${work}/flags/scripts/lib/common.sh")"
last_byte="$(tail -c 1 "${work}/flags/scripts/lib/release/last-line.sh")"
[[ "${first_two}" != "#!" ]] || echo "the fixture scripts/lib/common.sh starts with #!" >>"${work}/out"
[[ ! -s "${work}/flags/scripts/lib/empty.sh" ]] || echo "the fixture scripts/lib/empty.sh is not empty" >>"${work}/out"
[[ -n "${last_byte}" ]] || echo "the fixture scripts/lib/release/last-line.sh ends in a newline" >>"${work}/out"
[[ ! -x "${work}/flags/scripts/a.sh" ]] || echo "the fixture scripts/a.sh is executable" >>"${work}/out"
verdict "it gets --norc, the pinned flags and every script at any depth, without SHELLCHECK_OPTS" 0 0

# A shellcheck path relative to the caller's folder still names that binary
# after the lint moves to the repository root, where the same relative path
# names nothing.
make_tree "${work}/relative"
mkdir -p "${work}/elsewhere/deeper"
status=0
(cd "${work}/elsewhere/deeper" && STUB_VERSION=0.12.0 STUB_STATUS=1 STUB_LOG="${work}/relative.log" PATH="${work}/bin:${PATH}" "${work}/relative/scripts/lint-scripts.sh" ../../named-shellcheck) >"${work}/out" 2>&1 || status="$?"
expect_output "a finding from the named shellcheck"
verdict "a shellcheck path relative to another folder runs" 1 "${status}"

make_tree "${work}/exit-status"
status=0
STUB_VERSION=0.12.0 STUB_STATUS=3 STUB_LOG="${work}/exit-status.log" PATH="${work}/bin:${PATH}" "${work}/exit-status/scripts/lint-scripts.sh" "${work}/named-shellcheck" >"${work}/out" 2>&1 || status="$?"
expect_output "a finding from the named shellcheck"
verdict "a lint status other than 1 is the status of the script" 3 "${status}"

# A cleanup that fails changes no status: the lint's 3 stays 3 and its 0 stays
# 0. The stub rm's line shows the cleanup ran.
make_tree "${work}/rm-fails"
status=0
STUB_TEMP="${work}/rm-fails-temp" STUB_VERSION=0.12.0 STUB_STATUS=3 STUB_LOG="${work}/rm-fails.log" PATH="${work}/temp-bin:${work}/rm-bin:${work}/bin:${PATH}" "${work}/rm-fails/scripts/lint-scripts.sh" "${work}/named-shellcheck" >"${work}/out" 2>&1 || status="$?"
expect_output "a finding from the named shellcheck" "rm: the stub removes nothing"
verdict "a cleanup that fails keeps the status of the lint" 3 "${status}"

make_tree "${work}/rm-fails-ok"
status=0
STUB_TEMP="${work}/rm-fails-ok-temp" STUB_VERSION=0.12.0 STUB_STATUS=0 STUB_LOG="${work}/rm-fails-ok.log" PATH="${work}/temp-bin:${work}/rm-bin:${work}/bin:${PATH}" "${work}/rm-fails-ok/scripts/lint-scripts.sh" "${work}/named-shellcheck" >"${work}/out" 2>&1 || status="$?"
expect_output "a finding from the named shellcheck" "rm: the stub removes nothing"
verdict "a cleanup that fails keeps a lint that passed at 0" 0 "${status}"

# Each stop below runs with no shellcheck named and every stub ready, so the
# stop must come before the platform check, the download and the binary.

# A script that bash -n rejects stops the lint before anything runs.
make_tree "${work}/syntax"
printf '#!/bin/bash\nif true\nthen\n' >"${work}/syntax/scripts/lib/broken.sh"
run_stopped "${work}/syntax"
expect_output "scripts/lib/broken.sh: line 4: syntax error: unexpected end of file" "lint-scripts: bash -n failed, so shellcheck did not run"
verdict "a script that bash -n rejects stops the lint before anything runs" 1 "${status}"

# A script whose first line does not start with #! goes through bash -n as
# well.
make_tree "${work}/syntax-no-hashbang"
printf 'if true\nthen\n' >"${work}/syntax-no-hashbang/scripts/lib/broken.sh"
run_stopped "${work}/syntax-no-hashbang"
expect_output "scripts/lib/broken.sh: line 3: syntax error: unexpected end of file" "lint-scripts: bash -n failed, so shellcheck did not run"
verdict "a script with no #! line that bash -n rejects stops the lint before anything runs" 1 "${status}"

# bash -n checks the first and the last script in byte order as well. |& is a
# line that bash 3.2 rejects and the pinned shellcheck accepts, so only bash -n
# can stop it; scripts/00-check.sh sorts first and scripts/zz-last.sh last.
bad_line="printf 'ok\\n' |& cat"
for edge_name in 00-check.sh zz-last.sh
do
  make_tree "${work}/edge-${edge_name}"
  printf '%s\n' '#!/bin/bash' "${bad_line}" >"${work}/edge-${edge_name}/scripts/${edge_name}"
  run_stopped "${work}/edge-${edge_name}"
  expect_output "scripts/${edge_name}: line 2: syntax error near unexpected token \`&'" "scripts/${edge_name}: line 2: \`${bad_line}'" "lint-scripts: bash -n failed, so shellcheck did not run"
  verdict "bash -n rejects scripts/${edge_name}, which sorts at an end of the list, and the lint stops before anything runs" 1 "${status}"
done

# A symbolic link under scripts/ stops the lint before anything runs: a link to
# a file that exists (this case), a dangling link (the next case) and a link to
# a folder (the one after).
make_tree "${work}/link"
ln -s ../a.sh "${work}/link/scripts/lib/linked.sh"
run_stopped "${work}/link"
[[ -f "${work}/link/scripts/lib/linked.sh" ]] || echo "the fixture link does not reach an existing file" >>"${work}/out"
expect_output "lint-scripts: scripts/lib/linked.sh is a symbolic link; replace it with what it points to, or remove it"
verdict "a symbolic link to an existing file under scripts/ stops the lint before anything runs" 1 "${status}"

make_tree "${work}/dangling"
ln -s missing.sh "${work}/dangling/scripts/lib/dangling.sh"
run_stopped "${work}/dangling"
[[ ! -e "${work}/dangling/scripts/lib/dangling.sh" ]] || echo "the fixture link is not dangling" >>"${work}/out"
expect_output "lint-scripts: scripts/lib/dangling.sh is a symbolic link; replace it with what it points to, or remove it"
verdict "a dangling symbolic link under scripts/ stops the lint before anything runs" 1 "${status}"
# A dangling link points to nothing to put in its place; removed, as the
# message allows, it lets every script reach the named shellcheck.
rm "${work}/dangling/scripts/lib/dangling.sh"
status=0
STUB_VERSION=0.12.0 STUB_STATUS=0 STUB_LOG="${work}/dangling.log" PATH="${work}/bin:${PATH}" "${work}/dangling/scripts/lint-scripts.sh" "${work}/named-shellcheck" >"${work}/out" 2>&1 || status="$?"
expect_arguments "${work}/dangling" "${tree_arguments[@]}"
copy_log "${work}/dangling.log"
verdict "with the dangling link removed, as the message says, every script is checked" 0 "${status}"

# This link sits three folders down and its name does not end in .sh.
make_tree "${work}/folder-link"
mkdir -p "${work}/folder-link/shared"
printf '#!/bin/bash\necho "shared"\n' >"${work}/folder-link/shared/shared.sh"
ln -s ../../../shared "${work}/folder-link/scripts/lib/release/shared"
run_stopped "${work}/folder-link"
[[ -d "${work}/folder-link/scripts/lib/release/shared" ]] || echo "the fixture link does not reach a folder" >>"${work}/out"
expect_output "lint-scripts: scripts/lib/release/shared is a symbolic link; replace it with what it points to, or remove it"
verdict "a link to a folder three folders down, its name not ending in .sh, stops the lint before anything runs" 1 "${status}"

# A script whose name starts with - stops the lint before anything runs.
make_tree "${work}/dash"
printf '#!/bin/bash\necho "dash"\n' >"${work}/dash/scripts/lib/-x.sh"
run_stopped "${work}/dash"
expect_output "lint-scripts: scripts/lib/-x.sh starts with -, which this script's naming rule does not allow; rename it"
verdict "a script whose name starts with - stops the lint before anything runs" 1 "${status}"

# A file that neither ends in .sh nor has a name that may start a script gets
# the message for files not named .sh, which names both rules, so renamed as it
# says (here to x.sh) the file is checked with the other scripts.
make_tree "${work}/dash-other"
printf '#!/bin/bash\necho "dash"\n' >"${work}/dash-other/scripts/lib/-x"
run_stopped "${work}/dash-other"
expect_output "lint-scripts: scripts/lib/-x does not end in .sh, so the lint would not check it; rename it to a name that ends in .sh and does not start with -"
verdict "a file whose name starts with - and does not end in .sh stops the lint before anything runs" 1 "${status}"
mv "${work}/dash-other/scripts/lib/-x" "${work}/dash-other/scripts/lib/x.sh"
status=0
STUB_VERSION=0.12.0 STUB_STATUS=0 STUB_LOG="${work}/dash-other.log" PATH="${work}/bin:${PATH}" "${work}/dash-other/scripts/lint-scripts.sh" "${work}/named-shellcheck" >"${work}/out" 2>&1 || status="$?"
expect_arguments "${work}/dash-other" --norc --shell=bash --enable=all --external-sources -- scripts/Upper.sh scripts/a.sh scripts/lib/a-b.sh scripts/lib/a_b.sh scripts/lib/common.sh scripts/lib/empty.sh scripts/lib/nested.sh scripts/lib/release/check.sh scripts/lib/release/last-line.sh scripts/lib/x.sh scripts/lint-scripts.sh "scripts/new"$'\n'"line.sh" scripts/newline.sh "scripts/with space.sh"
copy_log "${work}/dash-other.log"
verdict "renamed as the message says, the file is checked with the other scripts" 0 "${status}"

# scripts/ linked to another folder stops the lint before anything runs; run
# by a path through that link, the lint stops on the folder it was called
# from.
make_tree "${work}/linked-folder"
mv "${work}/linked-folder/scripts" "${work}/linked-folder/real-scripts"
ln -s real-scripts "${work}/linked-folder/scripts"
run_stopped "${work}/linked-folder"
expect_output "lint-scripts: ${work}/linked-folder/scripts is a symbolic link; this script does not run from a scripts folder that is a symbolic link"
verdict "scripts/ linked to another folder stops the lint before anything runs" 1 "${status}"

# A scripts folder linked to the scripts of a clean copy of the tap, at
# vendor/tap/scripts, stops the lint before anything runs: a physical step to
# the root would land in vendor/tap and check that copy, not this checkout.
make_tree "${work}/vendored"
make_tree "${work}/vendored/vendor/tap"
mv "${work}/vendored/scripts" "${work}/vendored/scripts-moved"
ln -s vendor/tap/scripts "${work}/vendored/scripts"
run_stopped "${work}/vendored"
expect_output "lint-scripts: ${work}/vendored/scripts is a symbolic link; this script does not run from a scripts folder that is a symbolic link"
verdict "a scripts folder linked to vendor/tap/scripts stops the lint before anything runs" 1 "${status}"

# Runs the lint by the given path from the given folder, with no shellcheck
# named and every stub ready, as run_stopped does; the output gets a line for
# each stub that ran and each call the binary got. Sets status.
run_stopped_as()
{
  local from="$1"
  local path="$2"
  local name="$3"
  status=0
  (cd "${from}" && STUB_CALLS="${work}/${name}.calls" STUB_CURL=wrong STUB_SHASUM="${pinned}" STUB_TAR="${work}/named-shellcheck" STUB_VERSION=0.12.0 STUB_STATUS=0 STUB_LOG="${work}/${name}.log" STUB_SYSTEM=Darwin STUB_MACHINE=arm64 PATH="${work}/bin:${PATH}" "${path}") >"${work}/out" 2>&1 || status="$?"
  if [[ -e "${work}/${name}.calls" ]]
  then
    sed 's/$/ ran/' "${work}/${name}.calls" >>"${work}/out"
  fi
  note_calls "${work}/${name}.log"
}

# The same, called as the tests workflow calls it: from the tree's root, by
# the relative path scripts/lint-scripts.sh.
make_tree "${work}/vendored-relative"
make_tree "${work}/vendored-relative/vendor/tap"
mv "${work}/vendored-relative/scripts" "${work}/vendored-relative/scripts-moved"
ln -s vendor/tap/scripts "${work}/vendored-relative/scripts"
run_stopped_as "${work}/vendored-relative" scripts/lint-scripts.sh vendored-relative
expect_output "lint-scripts: scripts is a symbolic link; this script does not run from a scripts folder that is a symbolic link"
verdict "called from the root as scripts/lint-scripts.sh, a scripts folder linked to vendor/tap/scripts stops the lint before anything runs" 1 "${status}"

# An ordinary tree called the same way, from its root as
# scripts/lint-scripts.sh, has every script reach the named shellcheck.
make_tree "${work}/relative-call"
status=0
(cd "${work}/relative-call" && STUB_VERSION=0.12.0 STUB_STATUS=0 STUB_LOG="${work}/relative-call.log" PATH="${work}/bin:${PATH}" scripts/lint-scripts.sh "${work}/named-shellcheck") >"${work}/out" 2>&1 || status="$?"
expect_output "a finding from the named shellcheck"
verdict "called from the root as scripts/lint-scripts.sh, an ordinary tree runs the named shellcheck" 0 "${status}"
expect_arguments "${work}/relative-call" "${tree_arguments[@]}"
copy_log "${work}/relative-call.log"
verdict "called from the root as scripts/lint-scripts.sh, an ordinary tree has every script checked" 0 0

# Run by the physical path of the folder that scripts links to, the lint passes
# the stops on the path it is called by and takes the tree as its root, and
# then stops on scripts being a symbolic link.
make_tree "${work}/scripts-link"
mv "${work}/scripts-link/scripts" "${work}/scripts-link/real-scripts"
ln -s real-scripts "${work}/scripts-link/scripts"
run_stopped_as "${work}" "${work}/scripts-link/real-scripts/lint-scripts.sh" scripts-link
expect_output "lint-scripts: scripts is a symbolic link; replace it with the folder"
verdict "run from the folder scripts links to, the lint stops on scripts being a link before anything runs" 1 "${status}"

# The lint does not run through a symbolic link to it: B/bin/lint-tap linked
# to A/scripts/lint-scripts.sh, where A holds a script bash -n rejects, stops
# it before anything runs, and so does scripts/lint-scripts.sh itself being a
# link inside the checkout.
make_tree "${work}/linked-helper-a"
printf '#!/bin/bash\nif true\nthen\n' >"${work}/linked-helper-a/scripts/lib/broken.sh"
make_tree "${work}/linked-helper-b"
mkdir -p "${work}/linked-helper-b/bin"
ln -s "${work}/linked-helper-a/scripts/lint-scripts.sh" "${work}/linked-helper-b/bin/lint-tap"
run_stopped_as "${work}" "${work}/linked-helper-b/bin/lint-tap" linked-helper-b
expect_output "lint-scripts: ${work}/linked-helper-b/bin/lint-tap is a symbolic link; this script does not run through a symbolic link"
verdict "run as B/bin/lint-tap, a link to another tree's lint, the lint stops before anything runs" 1 "${status}"

make_tree "${work}/helper-link-inside"
mkdir -p "${work}/helper-link-inside/tools"
mv "${work}/helper-link-inside/scripts/lint-scripts.sh" "${work}/helper-link-inside/tools/lint-scripts.sh"
ln -s ../tools/lint-scripts.sh "${work}/helper-link-inside/scripts/lint-scripts.sh"
run_stopped "${work}/helper-link-inside"
expect_output "lint-scripts: ${work}/helper-link-inside/scripts/lint-scripts.sh is a symbolic link; this script does not run through a symbolic link"
verdict "scripts/lint-scripts.sh being a link inside the checkout stops the lint before anything runs" 1 "${status}"

# A file under scripts/ that is not named .sh stops the lint before anything
# runs, so every file under scripts/ is checked.
make_tree "${work}/other-file"
printf '#!/bin/bash\necho "helper"\n' >"${work}/other-file/scripts/lib/release/helper"
run_stopped "${work}/other-file"
expect_output "lint-scripts: scripts/lib/release/helper does not end in .sh, so the lint would not check it; rename it to a name that ends in .sh and does not start with -"
verdict "a file three folders down under scripts/ not named .sh stops the lint before anything runs" 1 "${status}"

# A name that ends in sh without the dot, or that goes on after .sh, is not
# named .sh either: a pattern that lost its dot or gained a star at its end
# would let these files through without a check.
make_tree "${work}/bash-file"
printf '#!/bin/bash\necho "release"\n' >"${work}/bash-file/scripts/lib/release.bash"
run_stopped "${work}/bash-file"
expect_output "lint-scripts: scripts/lib/release.bash does not end in .sh, so the lint would not check it; rename it to a name that ends in .sh and does not start with -"
verdict "a file named .bash under scripts/ stops the lint before anything runs" 1 "${status}"

make_tree "${work}/backup-file"
printf '#!/bin/bash\necho "check"\n' >"${work}/backup-file/scripts/lib/check.sh.bak"
run_stopped "${work}/backup-file"
expect_output "lint-scripts: scripts/lib/check.sh.bak does not end in .sh, so the lint would not check it; rename it to a name that ends in .sh and does not start with -"
verdict "a file named .sh.bak under scripts/ stops the lint before anything runs" 1 "${status}"

# The match is in small letters: release.SH is not named .sh either, though a
# disk that ignores case would open it by the name release.sh.
make_tree "${work}/caps-file"
printf '#!/bin/bash\necho "release"\n' >"${work}/caps-file/scripts/lib/release.SH"
run_stopped "${work}/caps-file"
expect_output "lint-scripts: scripts/lib/release.SH does not end in .sh, so the lint would not check it; rename it to a name that ends in .sh and does not start with -"
verdict "a file named .SH under scripts/ stops the lint before anything runs" 1 "${status}"

# bash -n and shellcheck take a script by its path, whatever its name, so a
# script whose name starts with a dot, or that is only .sh, is checked like
# any other: both reach shellcheck in byte order.
make_tree "${work}/hidden"
printf '#!/bin/bash\necho "hidden"\n' >"${work}/hidden/scripts/lib/.hidden.sh"
printf '#!/bin/bash\necho "dot"\n' >"${work}/hidden/scripts/lib/.sh"
status=0
STUB_VERSION=0.12.0 STUB_STATUS=0 STUB_LOG="${work}/hidden.log" PATH="${work}/bin:${PATH}" "${work}/hidden/scripts/lint-scripts.sh" "${work}/named-shellcheck" >"${work}/out" 2>&1 || status="$?"
expect_arguments "${work}/hidden" --norc --shell=bash --enable=all --external-sources -- scripts/Upper.sh scripts/a.sh scripts/lib/.hidden.sh scripts/lib/.sh scripts/lib/a-b.sh scripts/lib/a_b.sh scripts/lib/common.sh scripts/lib/empty.sh scripts/lib/nested.sh scripts/lib/release/check.sh scripts/lib/release/last-line.sh scripts/lint-scripts.sh "scripts/new"$'\n'"line.sh" scripts/newline.sh "scripts/with space.sh"
copy_log "${work}/hidden.log"
verdict "a script whose name starts with a dot, or is only .sh, reaches shellcheck" 0 "${status}"

# Both bash -n and shellcheck read a path as given and never as a file
# pattern, so a script whose name holds pattern characters is checked like any
# other.
make_tree "${work}/pattern-name"
printf '#!/bin/bash\necho "pattern"\n' >"${work}/pattern-name/scripts/lib/[x]*.sh"
status=0
STUB_VERSION=0.12.0 STUB_STATUS=0 STUB_LOG="${work}/pattern-name.log" PATH="${work}/bin:${PATH}" "${work}/pattern-name/scripts/lint-scripts.sh" "${work}/named-shellcheck" >"${work}/out" 2>&1 || status="$?"
expect_arguments "${work}/pattern-name" --norc --shell=bash --enable=all --external-sources -- scripts/Upper.sh scripts/a.sh "scripts/lib/[x]*.sh" scripts/lib/a-b.sh scripts/lib/a_b.sh scripts/lib/common.sh scripts/lib/empty.sh scripts/lib/nested.sh scripts/lib/release/check.sh scripts/lib/release/last-line.sh scripts/lint-scripts.sh "scripts/new"$'\n'"line.sh" scripts/newline.sh "scripts/with space.sh"
copy_log "${work}/pattern-name.log"
verdict "a script whose name holds pattern characters reaches shellcheck" 0 "${status}"

# On a disk that ignores case, a scripts folder spelled Scripts on disk is
# still read file by file: bash -n and shellcheck take each path as listed and
# nothing in the lint tests the folder's spelling, so every script reaches the
# named binary. The case runs the lint through the old spelling,
# scripts/lint-scripts.sh, which only a disk that ignores case allows; on a
# disk that respects case the test says it did not run this.
: >"${work}/case-probe"
if [[ -e "${work}/CASE-PROBE" ]]
then
  make_tree "${work}/scripts-case"
  mv "${work}/scripts-case/scripts" "${work}/scripts-case/Scripts"
  status=0
  STUB_VERSION=0.12.0 STUB_STATUS=0 STUB_LOG="${work}/scripts-case.log" PATH="${work}/bin:${PATH}" "${work}/scripts-case/scripts/lint-scripts.sh" "${work}/named-shellcheck" >"${work}/out" 2>&1 || status="$?"
  expect_arguments "${work}/scripts-case" "${tree_arguments[@]}"
  copy_log "${work}/scripts-case.log"
  verdict "a scripts folder spelled Scripts on a disk that ignores case has every script reach shellcheck" 0 "${status}"
else
  echo "NOT RUN: the case for a folder spelled Scripts reaches it through the old spelling scripts/, which needs a disk that ignores case, and this one respects it"
fi

# The lint kept in another folder, beside a scripts/ folder with nothing in it,
# stops before anything runs: there is nothing to check.
mkdir -p "${work}/empty/tools" "${work}/empty/scripts"
cp "${scripts}/lint-scripts.sh" "${work}/empty/tools/"
status=0
STUB_CALLS="${work}/empty.calls" STUB_CURL=wrong STUB_SHASUM="${pinned}" STUB_TAR="${work}/named-shellcheck" STUB_VERSION=0.12.0 STUB_STATUS=0 STUB_LOG="${work}/empty.log" STUB_SYSTEM=Darwin STUB_MACHINE=arm64 PATH="${work}/bin:${PATH}" "${work}/empty/tools/lint-scripts.sh" >"${work}/out" 2>&1 || status="$?"
if [[ -e "${work}/empty.calls" ]]
then
  sed 's/$/ ran/' "${work}/empty.calls" >>"${work}/out"
fi
note_calls "${work}/empty.log"
expect_output "lint-scripts: found no scripts under scripts/"
verdict "a scripts/ folder with no scripts stops the lint before anything runs" 1 "${status}"

# A listing that fails after one path stops the lint before anything runs, so
# a part of a list is never checked. The find calls are, in order, the links,
# the files not named .sh and the scripts; the one sort call is the scripts.
# The stub's line says it printed one path. The search for links has a link to
# find and the search for other files has a file not named .sh, and the lint
# reports the failed search, not what it found.
make_tree "${work}/links-fail"
ln -s ../a.sh "${work}/links-fail/scripts/lib/linked.sh"
run_stopped "${work}/links-fail" env PATH="${work}/fail-bin:${work}/bin:${PATH}" STUB_COUNT="${work}/links-fail.count" STUB_FIND_FAIL=1
expect_output "find: the stub failed after printing 1 path" "lint-scripts: could not look for links under scripts/"
verdict "a search for links that fails after one link stops the lint before anything runs" 1 "${status}"

make_tree "${work}/others-fail"
printf '#!/bin/bash\necho "helper"\n' >"${work}/others-fail/scripts/lib/helper"
run_stopped "${work}/others-fail" env PATH="${work}/fail-bin:${work}/bin:${PATH}" STUB_COUNT="${work}/others-fail.count" STUB_FIND_FAIL=2
expect_output "find: the stub failed after printing 1 path" "lint-scripts: could not list the files under scripts/"
verdict "a search for files not named .sh that fails after one file stops the lint before anything runs" 1 "${status}"

make_tree "${work}/list-fail"
run_stopped "${work}/list-fail" env PATH="${work}/fail-bin:${work}/bin:${PATH}" STUB_COUNT="${work}/list-fail.count" STUB_SORT_FAIL=1
expect_output "sort: the stub failed after printing 1 path" "lint-scripts: could not list the scripts"
verdict "a script listing that fails after one path stops the lint before anything runs" 1 "${status}"

# The script listing keeps the status of its find as well: find writes to a
# file and the lint checks its status before sort reads the file. Sorting the
# output of find through a process substitution would lose that status.
make_tree "${work}/list-find-fail"
run_stopped "${work}/list-find-fail" env PATH="${work}/fail-bin:${work}/bin:${PATH}" STUB_COUNT="${work}/list-find-fail.count" STUB_FIND_FAIL=3
expect_output "find: the stub failed after printing 1 path" "lint-scripts: could not list the scripts"
verdict "a script search that fails after one path stops the lint before anything runs" 1 "${status}"

# A checkout whose folder name ends with a newline, beside one with the same
# name without it: the lint checks the checkout it lives in.
newline_tree="${work}/newline/tree"$'\n'
make_tree "${newline_tree}"
make_tree "${work}/newline/tree"
printf '#!/bin/bash\necho "sibling"\n' >"${work}/newline/tree/scripts/sibling.sh"
status=0
STUB_VERSION=0.12.0 STUB_STATUS=0 STUB_LOG="${work}/newline.log" PATH="${work}/bin:${PATH}" "${newline_tree}/scripts/lint-scripts.sh" "${work}/named-shellcheck" >"${work}/out" 2>&1 || status="$?"
expect_output "a finding from the named shellcheck"
verdict "a checkout whose folder name ends with a newline runs the named shellcheck" 0 "${status}"
expect_arguments "${newline_tree}" "${tree_arguments[@]}"
copy_log "${work}/newline.log"
verdict "a checkout whose folder name ends with a newline is the one checked" 0 0

# Run by a relative path while CDPATH names another folder that holds a
# scripts/ folder, the lint still checks its own tree.
make_tree "${work}/cdpath"
mkdir -p "${work}/decoy/scripts"
status=0
(cd "${work}/cdpath" && CDPATH="${work}/decoy" STUB_VERSION=0.12.0 STUB_STATUS=0 STUB_LOG="${work}/cdpath.log" PATH="${work}/bin:${PATH}" scripts/lint-scripts.sh "${work}/named-shellcheck") >"${work}/out" 2>&1 || status="$?"
expect_output "a finding from the named shellcheck"
verdict "with CDPATH set, a run by a relative path runs the named shellcheck" 0 "${status}"
expect_arguments "${work}/cdpath" "${tree_arguments[@]}"
copy_log "${work}/cdpath.log"
verdict "with CDPATH set, a run by a relative path checks its own tree" 0 0

# Run from inside another tree that holds other scripts, the lint checks its
# own tree: the named shellcheck runs in its own physical root on its own
# scripts.
make_tree "${work}/own"
make_tree "${work}/other"
printf '#!/bin/bash\necho "other"\n' >"${work}/other/scripts/other.sh"
status=0
(cd "${work}/other" && STUB_VERSION=0.12.0 STUB_STATUS=0 STUB_LOG="${work}/own.log" PATH="${work}/bin:${PATH}" "${work}/own/scripts/lint-scripts.sh" "${work}/named-shellcheck") >"${work}/out" 2>&1 || status="$?"
expect_output "a finding from the named shellcheck"
verdict "run from inside another tree, the lint runs the named shellcheck" 0 "${status}"
expect_arguments "${work}/own" "${tree_arguments[@]}"
copy_log "${work}/own.log"
verdict "run from inside another tree, shellcheck runs in the lint's own root on its own scripts" 0 0

# Called through a link followed by .., as <layout>/work/current/../tap/
# scripts/lint-scripts.sh where current links to <layout>/trees/base, the lint
# checks the tree it was opened in, <layout>/trees/tap, and not <layout>/work/
# tap, which a path read without the link would name; that tree holds an extra
# script.
layout="${work}/layout"
mkdir -p "${layout}/trees/base" "${layout}/work"
make_tree "${layout}/trees/tap"
make_tree "${layout}/work/tap"
printf '#!/bin/bash\necho "wrong"\n' >"${layout}/work/tap/scripts/wrong.sh"
ln -s "${layout}/trees/base" "${layout}/work/current"
status=0
(cd "${work}" && STUB_VERSION=0.12.0 STUB_STATUS=0 STUB_LOG="${work}/layout.log" PATH="${work}/bin:${PATH}" "${layout}/work/current/../tap/scripts/lint-scripts.sh" "${work}/named-shellcheck") >"${work}/out" 2>&1 || status="$?"
expect_output "a finding from the named shellcheck"
verdict "called through a link followed by .., the lint runs the named shellcheck" 0 "${status}"
expect_arguments "${layout}/trees/tap" "${tree_arguments[@]}"
copy_log "${work}/layout.log"
verdict "called through a link followed by .., the lint checks the tree it was opened in" 0 0

# Run as bash -- with a relative path that starts with - (the kernel cannot
# start such a path itself: bash would read it as options), from the folder
# that holds a checkout named -tap, the lint still finds its own tree; a
# dirname without -- would print nothing, and the root would become /.
mkdir -p "${work}/dash-parent"
make_tree "${work}/dash-parent/-tap"
status=0
(cd "${work}/dash-parent" && STUB_VERSION=0.12.0 STUB_STATUS=0 STUB_LOG="${work}/dash-root.log" PATH="${work}/bin:${PATH}" /bin/bash -- -tap/scripts/lint-scripts.sh "${work}/named-shellcheck") >"${work}/out" 2>&1 || status="$?"
expect_output "a finding from the named shellcheck"
verdict "called by a relative path that starts with -, the lint runs the named shellcheck" 0 "${status}"
expect_arguments "${work}/dash-parent/-tap" "${tree_arguments[@]}"
copy_log "${work}/dash-root.log"
verdict "called by a relative path that starts with -, the lint checks its own tree" 0 0

# Sets the pin in the named tree's copy of the lint to the sha256 of the bytes
# the curl stub saves, so that the real shasum passes those bytes as it would
# pass the true archive; adds a line to the output when the pin was not set.
pin_stub_bytes()
{
  local copy="$1/scripts/lint-scripts.sh"
  local line
  while IFS= read -r line
  do
    if [[ "${line}" == sha256=* ]]
    then
      line="sha256=\"${wrong}\""
    fi
    printf '%s\n' "${line}"
  done <"${copy}" >"${copy}.pinned"
  mv "${copy}.pinned" "${copy}"
  chmod +x "${copy}"
}

# A temporary folder whose path holds a backslash or a newline passes the
# checksum step with the true archive (the stub's bytes under the pin set
# above), and the unpacked binary decides the lint; a wrong archive in such a
# folder still stops it, with the digest read cleanly.
temp_case=0
for temp_name in 'back\slash' $'new\nline'
do
  temp_case=$((temp_case + 1))
  make_tree "${work}/temp-name-${temp_case}"
  pin_stub_bytes "${work}/temp-name-${temp_case}"
  status=0
  STUB_TEMP="${work}/temp-${temp_name}-${temp_case}" STUB_CURL=wrong STUB_TAR="${work}/named-shellcheck" STUB_VERSION=0.12.0 STUB_STATUS=1 STUB_LOG="${work}/temp-name-${temp_case}.log" STUB_SYSTEM=Darwin STUB_MACHINE=arm64 PATH="${work}/temp-bin:${work}/bin:${PATH}" "${work}/temp-name-${temp_case}/scripts/lint-scripts.sh" >"${work}/out" 2>&1 || status="$?"
  grep -q -x "sha256=\"${wrong}\"" "${work}/temp-name-${temp_case}/scripts/lint-scripts.sh" || echo "the pin was not set" >>"${work}/out"
  expect_output "a finding from the named shellcheck"
  verdict "a temporary folder named $(printf '%q' "${temp_name}") passes the checksum step with the true archive" 1 "${status}"

  make_tree "${work}/temp-wrong-${temp_case}"
  status=0
  STUB_TEMP="${work}/temp-wrong-${temp_name}-${temp_case}" STUB_CURL=wrong STUB_SYSTEM=Darwin STUB_MACHINE=arm64 PATH="${work}/temp-bin:${work}/bin:${PATH}" "${work}/temp-wrong-${temp_case}/scripts/lint-scripts.sh" >"${work}/out" 2>&1 || status="$?"
  expect_output "lint-scripts: ${asset} has sha256 ${wrong}, expected ${pinned}"
  verdict "a temporary folder named $(printf '%q' "${temp_name}") still stops on a wrong archive" 1 "${status}"
done

if [[ "${1-}" == "--online" ]]
then
  # The first planted finding sits three folders down, so the real lint must
  # reach that depth to report it. The second sits in a script whose first
  # line does not start with #!, which the lint gives to shellcheck directly, so
  # the real lint must check that file too, as bash.
  make_tree "${work}/online"
  printf '%s\n' '#!/bin/bash' "echo ${dollar}1" >"${work}/online/scripts/lib/release/planted.sh"
  printf '%s\n' 'say_first()' '{' "  echo ${dollar}1" '}' >"${work}/online/scripts/lib/sourced.sh"
  status=0
  "${work}/online/scripts/lint-scripts.sh" >"${work}/out" 2>&1 || status="$?"
  expect_output "" "In scripts/lib/release/planted.sh line 2:" "echo ${dollar}1" "     ^-- SC2086 (info): Double quote to prevent globbing and word splitting." "" "Did you mean:" "echo \"${dollar}1\"" "" "" "In scripts/lib/sourced.sh line 3:" "  echo ${dollar}1" "       ^-- SC2086 (info): Double quote to prevent globbing and word splitting." "" "Did you mean:" "  echo \"${dollar}1\"" "" "For more information:" "  https://www.shellcheck.net/wiki/SC2086 -- Double quote to prevent globbing ..."
  verdict "online: the pinned release reports only the two planted findings among clean scripts, one in a script with no #! line, and fails" 1 "${status}"
fi

if [[ "${failures}" -gt 0 ]]
then
  echo "${failures} failed"
  exit 1
fi
echo "all passed"
finished=1
