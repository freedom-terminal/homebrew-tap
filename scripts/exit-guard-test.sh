#!/bin/bash
# Tests the guard that makes a script fail when it stops before its end. On
# bash 3.2 a stop by set -u runs the EXIT trap with the status of the last
# command before it, which is 0 after a success, and the script exits with that
# status, so each script with a trap carries one guard block: it sets finished
# to an empty string, and its trap removes the temporary folder and exits 1
# when the status is 0 and finished is still empty. No shipped script can reach
# an unset variable on purpose, so this test works on copies.
#
# For each guarded script, a copy that reads an unset variable right after its
# guard line, once as a scalar and once as an empty array, must exit 1 under
# /bin/bash, print only bash's unbound message, and leave no temporary folder.
# Each copy stops with exit 97 right after the read, so a copy whose read does
# not stop it runs nothing more; with the scalar set, each copy must exit 97
# and run nothing. The guard blocks must be byte-identical, each script must
# carry its guard line once and set finished=1 once, as its last statement, and
# no script under scripts/ may name the builtin anywhere but on a guard line.
#
# Usage: scripts/exit-guard-test.sh

set -euo pipefail
# cd runs inside command substitutions below; a CDPATH from the caller would
# make it print the folder and name another one.
unset CDPATH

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
# The names the copies read may not come from the caller. This comes after the
# guard line, so that a copy of this script reads its own names as given. Each
# run of a copy sets the stub settings itself.
unset exit_guard_not_set exit_guard_empty

# The scripts that carry the guard, this one included.
guarded=(changed-casks-test.sh check-livecheck-test.sh check-text-test.sh dispatch-bump-tests-test.sh exit-guard-test.sh lint-scripts-test.sh lint-scripts.sh style-tap-test.sh style-tap.sh)
# The builtin's name is put together here, so that this file spells it out
# only on its own guard line, as the search below requires of every script.
builtin_name="tr"
builtin_name="${builtin_name}ap"
guard_line="${builtin_name} 'on_exit \"\$?\"' EXIT"
word_pattern="(^|[^A-Za-z0-9_])${builtin_name}([^A-Za-z0-9_]|\$)"

mkdir -p "${work}/bin"
# A mktemp that makes the folder GUARD_TEMP names, notes that it did beside
# it, and prints the folder's name. The tests clear STUB_ settings before
# their guard, so the names here do not start with STUB_.
cat >"${work}/bin/mktemp" <<'STUB'
#!/bin/bash
set -euo pipefail
mkdir "${GUARD_TEMP:?GUARD_TEMP must name the folder}"
: >"${GUARD_TEMP}.made"
echo "${GUARD_TEMP}"
STUB
# A curl, a brew and a uname that add their name to GUARD_CALLS and fail, so
# a case can show that a copy ran none of them.
cat >"${work}/bin/curl" <<'STUB'
#!/bin/bash
echo "${0##*/}" >>"${GUARD_CALLS:?GUARD_CALLS must name the log}"
exit 1
STUB
cp "${work}/bin/curl" "${work}/bin/brew"
cp "${work}/bin/curl" "${work}/bin/uname"
chmod +x "${work}/bin/mktemp" "${work}/bin/curl" "${work}/bin/brew" "${work}/bin/uname"

# Writes the given lines, each a whole line, as the expected output.
expect_output()
{
  : >"${work}/expected"
  if [[ "$#" -gt 0 ]]
  then
    printf '%s\n' "$@" >"${work}/expected"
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
    sed 's/^/    /' "${work}/expected"
    echo
    echo "  output:"
    sed 's/^/    /' "${work}/out"
    echo
    failures=$((failures + 1))
  fi
}

# Writes the guard block of the named script to the named file: the comment
# lines right above finished="", that line, and every line after it up to the
# guard line. The file stays empty when the script never sets finished="".
extract_block()
{
  local script="$1"
  local to="$2"
  local lines=()
  local line
  while IFS= read -r line
  do
    lines+=("${line}")
  done <"${script}"
  : >"${to}"
  local count="${#lines[@]}"
  local start=-1
  local i
  for ((i = 0; i < count; i++))
  do
    if [[ "${lines[i]}" == 'finished=""' ]]
    then
      start="${i}"
      break
    fi
  done
  if [[ "${start}" -lt 0 ]]
  then
    return 0
  fi
  while [[ "${start}" -gt 0 && "${lines[start - 1]}" == "#"* ]]
  do
    start=$((start - 1))
  done
  for ((i = start; i < count; i++))
  do
    printf '%s\n' "${lines[i]}" >>"${to}"
    if [[ "${lines[i]}" == "${guard_line}" ]]
    then
      return 0
    fi
  done
}

# The blocks match this script's own, and each script holds its guard line
# once.
extract_block "${scripts}/exit-guard-test.sh" "${work}/own-block"
: >"${work}/out"
for name in "${guarded[@]}"
do
  extract_block "${scripts}/${name}" "${work}/block"
  if [[ ! -s "${work}/block" ]]
  then
    echo "${name} has no guard block" >>"${work}/out"
  elif ! cmp -s "${work}/own-block" "${work}/block"
  then
    echo "${name} has a guard block that differs" >>"${work}/out"
  fi
  count="$(grep -c -x -F "${guard_line}" "${scripts}/${name}" || true)"
  if [[ "${count}" -ne 1 ]]
  then
    echo "${name} holds the guard line ${count} times" >>"${work}/out"
  fi
done
[[ -s "${work}/own-block" ]] || echo "this test has no guard block of its own" >>"${work}/out"
expect_output
verdict "every guarded script carries the same guard block once" 0 0

# Each guarded script sets finished=1 once, as its last statement: the last
# line that is neither blank nor a comment.
: >"${work}/out"
for name in "${guarded[@]}"
do
  count="$(grep -c -x -F 'finished=1' "${scripts}/${name}" || true)"
  if [[ "${count}" -ne 1 ]]
  then
    echo "${name} sets finished=1 ${count} times" >>"${work}/out"
  fi
  last=""
  while IFS= read -r line
  do
    if [[ -n "${line//[[:space:]]/}" && ! "${line}" =~ ^[[:space:]]*# ]]
    then
      last="${line}"
    fi
  done <"${scripts}/${name}"
  if [[ "${last}" != "finished=1" ]]
  then
    echo "${name} ends with ${last} instead of finished=1" >>"${work}/out"
  fi
done
expect_output
verdict "every guarded script sets finished=1 once, as its last statement" 0 0

# No script under scripts/ names the builtin on a line that is not a comment,
# wherever the word stands on the line, except on a guard line of a guarded
# script. The bodies of the stubs the tests write are searched as well: a stub
# with a cleanup handler would have the same fault, and none has one.
: >"${work}/out"
if ! find "${scripts}" -type f -name '*.sh' -print0 >"${work}/found" ||
  ! LC_ALL=C sort -z "${work}/found" >"${work}/all"
then
  echo "could not list the scripts" >>"${work}/out"
fi
while IFS= read -r -d '' path
do
  name="${path#"${scripts}/"}"
  is_guarded=0
  for guarded_name in "${guarded[@]}"
  do
    if [[ "${name}" == "${guarded_name}" ]]
    then
      is_guarded=1
    fi
  done
  number=0
  while IFS= read -r line
  do
    number=$((number + 1))
    if [[ "${line}" =~ ^[[:space:]]*# ]]
    then
      continue
    fi
    if [[ "${line}" =~ ${word_pattern} ]]
    then
      if [[ "${is_guarded}" -eq 0 ]]
      then
        echo "${name}: line ${number} names the builtin, and the script is not guarded: ${line}" >>"${work}/out"
      elif [[ "${line}" != "${guard_line}" ]]
      then
        echo "${name}: line ${number} names the builtin outside the guard line: ${line}" >>"${work}/out"
      fi
    fi
  done <"${path}"
done <"${work}/all"
expect_output
verdict "no script names the builtin except on a guard line of a guarded script" 0 0

# Copies the named script into its own scripts/ folder with the given lines
# and exit 97 after its guard line, and sets copy to the copy's path and
# guard_at to the number of the guard line.
write_copy()
{
  local name="$1"
  local folder="$2"
  shift 2
  local line
  local number=0
  mkdir -p "${folder}/scripts"
  copy="${folder}/scripts/${name}"
  guard_at=0
  : >"${copy}"
  while IFS= read -r line
  do
    number=$((number + 1))
    printf '%s\n' "${line}" >>"${copy}"
    if [[ "${line}" == "${guard_line}" && "${guard_at}" -eq 0 ]]
    then
      guard_at="${number}"
      printf '%s\n' "$@" "exit 97" >>"${copy}"
    fi
  done <"${scripts}/${name}"
}

# Runs the copy under /bin/bash with the stubs first on PATH and any given
# NAME=value settings, and adds a line to the output for each stub that ran,
# when mktemp did not make the folder, and when the folder is still there. A
# copy without the guard line would run the whole script, which could download
# or run brew, so it does not run. Sets status.
run_copy()
{
  local temp="$1"
  shift
  local calls="${temp}.calls"
  status=0
  if [[ "${guard_at}" -eq 0 ]]
  then
    echo "the copy has no guard line to read the variable after, so it did not run" >"${work}/out"
    return 0
  fi
  (cd "${work}" && GUARD_TEMP="${temp}" GUARD_CALLS="${calls}" PATH="${work}/bin:${PATH}" env "$@" /bin/bash "${copy}") </dev/null >"${work}/out" 2>&1 || status="$?"
  if [[ -e "${calls}" ]]
  then
    sed 's/$/ ran/' "${calls}" >>"${work}/out"
  fi
  [[ -e "${temp}.made" ]] || echo "mktemp did not make the folder" >>"${work}/out"
  [[ ! -e "${temp}" ]] || echo "the temporary folder is still there" >>"${work}/out"
}

# The lines a copy gets after its guard line write a dollar sign through this.
dollar='$'
for name in "${guarded[@]}"
do
  write_copy "${name}" "${work}/scalar/${name%.sh}" ": \"${dollar}{exit_guard_not_set}\""
  run_copy "${work}/scalar/${name%.sh}.temp"
  expect_output "${copy}: line $((guard_at + 1)): exit_guard_not_set: unbound variable"
  verdict "${name}: an unset variable read after the guard line exits 1 and leaves no folder" 1 "${status}"

  # With the name set, the read passes and exit 97 stops the copy at once.
  run_copy "${work}/scalar/${name%.sh}.set.temp" exit_guard_not_set=set
  expect_output
  verdict "${name}: with the variable set, the copy stops at exit 97, runs nothing and leaves no folder" 97 "${status}"

  write_copy "${name}" "${work}/array/${name%.sh}" 'exit_guard_empty=()' ": \"${dollar}{exit_guard_empty[@]}\""
  run_copy "${work}/array/${name%.sh}.temp"
  expect_output "${copy}: line $((guard_at + 2)): exit_guard_empty[@]: unbound variable"
  verdict "${name}: an empty array read after the guard line exits 1 and leaves no folder" 1 "${status}"
done

if [[ "${failures}" -gt 0 ]]
then
  echo "${failures} failed"
  exit 1
fi
echo "all passed"
finished=1
