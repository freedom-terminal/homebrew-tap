#!/bin/bash
# Tests for style-tap.sh. Each case runs a copy of the script in its own
# repository tree with a stub brew first on PATH that records its arguments,
# and compares the exit status and the whole output.
#
# Usage: scripts/style-tap-test.sh

set -euo pipefail
# No stub setting may come from the caller: each case names the ones it uses.
unset "${!STUB_@}"

scripts="$(cd "$(dirname "$0")" && pwd)"
work="$(mktemp -d)"
trap 'rm -rf "${work}"' EXIT
failures=0

mkdir -p "${work}/bin"
cat >"${work}/bin/brew" <<'STUB'
#!/bin/bash
printf '%s\n' "$@" >"${STUB_LOG:?STUB_LOG must name the log}"
exit "${STUB_STATUS:-0}"
STUB
chmod +x "${work}/bin/brew"

# Builds a tree with a cask at the top of Casks/ and one in a folder below it,
# a workflow, a file below .github/workflows/ that is no workflow, Markdown at
# the top and in a folder, and Markdown inside .git.
make_tree()
{
  local tree="$1"
  mkdir -p "${tree}/scripts" "${tree}/Casks/k" "${tree}/.github/workflows/sub" "${tree}/docs" "${tree}/.git"
  cp "${scripts}/style-tap.sh" "${tree}/scripts/"
  printf 'cask "a" do\nend\n' >"${tree}/Casks/a.rb"
  printf 'cask "koegaki" do\nend\n' >"${tree}/Casks/k/koegaki.rb"
  printf 'name: Tests\n' >"${tree}/.github/workflows/tests.yml"
  printf 'not: a workflow\n' >"${tree}/.github/workflows/sub/notes.yml"
  printf '# Readme\n' >"${tree}/README.md"
  printf '# Spec\n' >"${tree}/docs/spec.md"
  printf '# Inside git\n' >"${tree}/.git/notes.md"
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
    echo "  output:"
    sed 's/^/    /' "${work}/out"
    failures=$((failures + 1))
  fi
}

make_tree "${work}/full"
status=0
STUB_LOG="${work}/full.log" PATH="${work}/bin:${PATH}" "${work}/full/scripts/style-tap.sh" >"${work}/out" 2>&1 || status="$?"
expect_output
verdict "brew style runs quietly on the tree" 0 "${status}"
expect_output style Casks/a.rb Casks/k/koegaki.rb .github/workflows/tests.yml README.md docs/spec.md
cp "${work}/full.log" "${work}/out"
verdict "every cask at any depth, every workflow and every Markdown file outside .git go to brew style" 0 0

make_tree "${work}/status"
status=0
STUB_LOG="${work}/status.log" STUB_STATUS=3 PATH="${work}/bin:${PATH}" "${work}/status/scripts/style-tap.sh" >"${work}/out" 2>&1 || status="$?"
expect_output
verdict "the status of brew style is the status of the script" 3 "${status}"

make_tree "${work}/yaml"
printf 'name: Bump\n' >"${work}/yaml/.github/workflows/bump.yaml"
status=0
STUB_LOG="${work}/yaml.log" PATH="${work}/bin:${PATH}" "${work}/yaml/scripts/style-tap.sh" >"${work}/out" 2>&1 || status="$?"
if [[ -e "${work}/yaml.log" ]]
then
  echo "brew ran" >>"${work}/out"
fi
expect_output "style-tap: .github/workflows/bump.yaml is named .yaml; brew style checks a workflow given as a file only when it is named .yml, so rename it"
verdict "a workflow named .yaml stops the script before brew runs" 1 "${status}"

make_tree "${work}/no-casks"
rm "${work}/no-casks/Casks/a.rb" "${work}/no-casks/Casks/k/koegaki.rb"
status=0
STUB_LOG="${work}/no-casks.log" PATH="${work}/bin:${PATH}" "${work}/no-casks/scripts/style-tap.sh" >"${work}/out" 2>&1 || status="$?"
if [[ -e "${work}/no-casks.log" ]]
then
  echo "brew ran" >>"${work}/out"
fi
expect_output "style-tap: found no cask files under Casks/"
verdict "no cask file stops the script before brew runs" 1 "${status}"

make_tree "${work}/no-workflows"
rm "${work}/no-workflows/.github/workflows/tests.yml"
status=0
STUB_LOG="${work}/no-workflows.log" PATH="${work}/bin:${PATH}" "${work}/no-workflows/scripts/style-tap.sh" >"${work}/out" 2>&1 || status="$?"
if [[ -e "${work}/no-workflows.log" ]]
then
  echo "brew ran" >>"${work}/out"
fi
expect_output "style-tap: found no workflow files in .github/workflows/"
verdict "no workflow file stops the script before brew runs" 1 "${status}"

if [[ "${failures}" -gt 0 ]]
then
  echo "${failures} failed"
  exit 1
fi
echo "all passed"
