#!/bin/bash
# Tests the guard that makes a script fail when it stops before its end. On
# bash 3.2 an EXIT trap runs with status 0 after a set -u stop, and the script
# exits with the trap's status, so each script with a trap carries one guard
# block: it sets finished to an empty string, and its trap removes the
# temporary folder and exits 1 when the status is 0 and finished is still
# empty. No shipped script can reach an unset variable on purpose, so this test
# works on copies.
#
# For each guarded script, a copy that reads an unset variable right after the
# trap line, once as a scalar and once as an empty array, must exit 1 under
# /bin/bash, print only bash's unbound message, and leave no temporary folder.
# The guard blocks must be byte-identical, each script must carry its block
# once, and every script under scripts/ that sets a trap must be a guarded one.
#
# Usage: scripts/exit-guard-test.sh

set -euo pipefail
# cd runs inside command substitutions below; a CDPATH from the caller would
# make it print the folder and name another one.
unset CDPATH

scripts="$(cd "$(dirname "$0")" && pwd)"
work="$(mktemp -d)"
# On bash 3.2 a stop by set -u runs the EXIT trap with status 0, so the trap
# exits 1 unless the script reached its end and set finished there. A cleanup
# that fails changes no status.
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

# The scripts that carry the guard, this one included.
guarded=(changed-casks-test.sh check-livecheck-test.sh check-text-test.sh dispatch-bump-tests-test.sh exit-guard-test.sh lint-scripts-test.sh lint-scripts.sh style-tap-test.sh style-tap.sh)
# The first and the last line of the guard block.
block_start="# On bash 3.2 a stop by set -u runs the EXIT trap with status 0, so the trap"
block_end="trap 'on_exit \"\$?\"' EXIT"

mkdir -p "${work}/bin"
# A mktemp that makes the folder GUARD_TEMP names, notes that it did beside
# it, and prints the folder's name. The tests clear STUB_ settings before
# their trap, so the name does not start with STUB_.
cat >"${work}/bin/mktemp" <<'STUB'
#!/bin/bash
set -euo pipefail
mkdir "${GUARD_TEMP:?GUARD_TEMP must name the folder}"
: >"${GUARD_TEMP}.made"
echo "${GUARD_TEMP}"
STUB
chmod +x "${work}/bin/mktemp"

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

# Writes the guard block of the named script, from its first line to the trap
# line, to the named file; the file stays empty when the script has no block.
extract_block()
{
  local script="$1"
  local to="$2"
  local line
  local inside=0
  : >"${to}"
  while IFS= read -r line
  do
    if [[ "${line}" == "${block_start}" ]]
    then
      inside=1
    fi
    if [[ "${inside}" -eq 1 ]]
    then
      printf '%s\n' "${line}" >>"${to}"
      if [[ "${line}" == "${block_end}" ]]
      then
        return 0
      fi
    fi
  done <"${script}"
}

# The blocks match this script's own, and each script holds its trap line once.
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
  count="$(grep -c -x -F "${block_end}" "${scripts}/${name}" || true)"
  if [[ "${count}" -ne 1 ]]
  then
    echo "${name} holds the trap line ${count} times" >>"${work}/out"
  fi
done
[[ -s "${work}/own-block" ]] || echo "this test has no guard block of its own" >>"${work}/out"
expect_output
verdict "every guarded script carries the same guard block once" 0 0

# Every script under scripts/ that sets a trap is a guarded script, and the
# guard's trap line is the only trap it sets.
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
  while IFS= read -r line
  do
    if [[ "${line}" =~ ^[[:space:]]*trap[[:space:]] ]]
    then
      if [[ "${is_guarded}" -eq 0 ]]
      then
        echo "${name} sets a trap but is not a guarded script: ${line}" >>"${work}/out"
      elif [[ "${line}" != "${block_end}" ]]
      then
        echo "${name} sets another trap: ${line}" >>"${work}/out"
      fi
    fi
  done <"${path}"
done <"${work}/all"
expect_output
verdict "every script that sets a trap is guarded, and sets no other trap" 0 0

# Copies the named script into its own scripts/ folder with the given lines
# after its trap line, and sets copy to the copy's path and trap_at to the
# number of the trap line.
write_copy()
{
  local name="$1"
  local folder="$2"
  shift 2
  local line
  local number=0
  mkdir -p "${folder}/scripts"
  copy="${folder}/scripts/${name}"
  trap_at=0
  : >"${copy}"
  while IFS= read -r line
  do
    number=$((number + 1))
    printf '%s\n' "${line}" >>"${copy}"
    if [[ "${line}" == "${block_end}" && "${trap_at}" -eq 0 ]]
    then
      trap_at="${number}"
      printf '%s\n' "$@" >>"${copy}"
    fi
  done <"${scripts}/${name}"
}

# Runs the copy under /bin/bash with the stub mktemp first on PATH, and adds a
# line to the output when mktemp did not make the folder or the folder is
# still there. A copy without the trap line would run the whole script, which
# could download or run brew, so it does not run. Sets status.
run_copy()
{
  local temp="$1"
  status=0
  if [[ "${trap_at}" -eq 0 ]]
  then
    echo "the copy has no trap line to read the variable after, so it did not run" >"${work}/out"
    return 0
  fi
  (cd "${work}" && GUARD_TEMP="${temp}" PATH="${work}/bin:${PATH}" /bin/bash "${copy}") </dev/null >"${work}/out" 2>&1 || status="$?"
  [[ -e "${temp}.made" ]] || echo "mktemp did not make the folder" >>"${work}/out"
  [[ ! -e "${temp}" ]] || echo "the temporary folder is still there" >>"${work}/out"
}

# The lines a copy gets after its trap line write a dollar sign through this.
dollar='$'
for name in "${guarded[@]}"
do
  write_copy "${name}" "${work}/scalar/${name%.sh}" ": \"${dollar}{exit_guard_not_set}\""
  run_copy "${work}/scalar/${name%.sh}.temp"
  expect_output "${copy}: line $((trap_at + 1)): exit_guard_not_set: unbound variable"
  verdict "${name}: an unset variable read after the trap exits 1 and leaves no folder" 1 "${status}"

  write_copy "${name}" "${work}/array/${name%.sh}" 'exit_guard_empty=()' ": \"${dollar}{exit_guard_empty[@]}\""
  run_copy "${work}/array/${name%.sh}.temp"
  expect_output "${copy}: line $((trap_at + 2)): exit_guard_empty[@]: unbound variable"
  verdict "${name}: an empty array read after the trap exits 1 and leaves no folder" 1 "${status}"
done

if [[ "${failures}" -gt 0 ]]
then
  echo "${failures} failed"
  exit 1
fi
echo "all passed"
finished=1
