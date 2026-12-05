#!/bin/bash
# Tests for style-tap.sh. Each case runs a copy of the script in its own
# repository tree with a stub brew first on PATH that records the physical
# folder it runs in and its arguments (and in some cases stubs of mktemp, rm,
# find or sort before it), and compares the exit status and the whole output.
#
# Usage: scripts/style-tap-test.sh

set -euo pipefail
# cd runs inside command substitutions below; a CDPATH from the caller would
# make it print the folder and name another one.
unset CDPATH
# No stub setting may come from the caller: each case names the ones it uses.
unset "${!STUB_@}"
# Every run sorts in a locale whose order is not byte order (a capital letter
# sorts among the small ones), so a list the script sorts without LC_ALL=C
# comes out in another order, whatever locale the caller has.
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

mkdir -p "${work}/bin" "${work}/temp-bin" "${work}/rm-bin" "${work}/fail-bin"
# brew writes the physical folder it runs in, followed by a NUL, then how many
# arguments it got and each argument followed by a NUL, so a space or a
# newline inside a name cannot pass for two arguments. The x keeps a newline
# that ends the folder's name, which a command substitution would strip.
cat >"${work}/bin/brew" <<'STUB'
#!/bin/bash
folder="$(pwd -P && echo x)"
folder="${folder%x}"
folder="${folder%$'\n'}"
{
  printf '%s\0' "${folder}"
  echo "$#"
  printf '%s\0' "$@"
} >"${STUB_LOG:?STUB_LOG must name the log}"
exit "${STUB_STATUS:-0}"
STUB
chmod +x "${work}/bin/brew"

# A mktemp, for the cases that put it first on PATH, that makes the folder
# STUB_TEMP names, notes that it did beside it, and prints the folder's name.
cat >"${work}/temp-bin/mktemp" <<'STUB'
#!/bin/bash
set -euo pipefail
mkdir "${STUB_TEMP:?STUB_TEMP must name the folder}"
: >"${STUB_TEMP}.made"
echo "${STUB_TEMP}"
STUB
chmod +x "${work}/temp-bin/mktemp"

# An rm, for the cases that put it first on PATH, that says so and fails.
printf '#!/bin/bash\necho "rm: the stub removes nothing" >&2\nexit 1\n' >"${work}/rm-bin/rm"
chmod +x "${work}/rm-bin/rm"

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
chmod +x "${work}/fail-bin/find" "${work}/fail-bin/sort"

# The Markdown files a tree holds outside .git: one under each of rubocop-md's
# extensions, one three folders down, one in .github, whose name starts like
# .git, so a search that leaves out more than .git itself drops it, and some in
# Casks/, in a folder below it and in .github/workflows/, the folders the cask
# and workflow lists come from, so a Markdown search that leaves those folders
# out drops them. docs/a-b.md and docs/a_b.md differ only in punctuation.
markdown_files=(.github/PULL_REQUEST_TEMPLATE.md .github/workflows/README.md Casks/README.md Casks/k/notes.md README.md docs/a-b.md docs/a_b.md docs/spec.md docs/guides/deep/page.md guide.mkd notes.livemd notes.markdown notes.mdown notes.mdwn notes.mkdn notes.mkdown notes.ronn notes.scd notes.workbook)

# Builds a tree of plain names: casks at the top of Casks/, in a folder below
# it and three folders down, a file under Casks/ that is no cask, workflows, a
# file in .github/workflows/ that is no workflow and one below it, the
# Markdown files above, an empty folder named like each kind of file, and
# Markdown and a symbolic link inside .git. Each list holds a name with a
# capital letter, which byte order puts before the small letters, and two names
# that differ only in punctuation (a-b and a_b), so a sort that merges lines
# whose letters match would drop one.
#
# For each name pattern the script uses, the tree also holds a file that the
# pattern would take if it lost its dot (notesrb, notesmd) or gained a star at
# its end (notes.rb.bak, notes.md.bak); the script passes none of them on. Two
# workflows, notes.yaml.yml and actionlint.yml.yml, are real .yml workflows
# that a stop widened with a star at its end would refuse.
make_tree()
{
  local tree="$1"
  mkdir -p "${tree}/scripts" "${tree}/Casks/k/folder.rb" "${tree}/Casks/a/archive" "${tree}/.github/workflows/sub" "${tree}/.github/workflows/folder.yml" "${tree}/docs/guides/deep" "${tree}/docs/folder.md" "${tree}/.git"
  cp "${scripts}/style-tap.sh" "${tree}/scripts/"
  printf 'cask "a" do\nend\n' >"${tree}/Casks/a.rb"
  printf 'cask "example" do\nend\n' >"${tree}/Casks/a/archive/example.rb"
  printf 'cask "koegaki" do\nend\n' >"${tree}/Casks/k/koegaki.rb"
  printf 'cask "upper" do\nend\n' >"${tree}/Casks/k/Upper.rb"
  printf 'cask "a-b" do\nend\n' >"${tree}/Casks/k/a-b.rb"
  printf 'cask "a_b" do\nend\n' >"${tree}/Casks/k/a_b.rb"
  printf 'not a cask\n' >"${tree}/Casks/k/notes.txt"
  printf 'not a cask\n' >"${tree}/Casks/k/notesrb"
  printf 'not a cask\n' >"${tree}/Casks/k/notes.rb.bak"
  printf 'name: Bump\n' >"${tree}/.github/workflows/bump.yml"
  printf 'name: Tests\n' >"${tree}/.github/workflows/tests.yml"
  printf 'name: Upper\n' >"${tree}/.github/workflows/Upper.yml"
  printf 'name: A-b\n' >"${tree}/.github/workflows/a-b.yml"
  printf 'name: A_b\n' >"${tree}/.github/workflows/a_b.yml"
  printf 'name: Notes\n' >"${tree}/.github/workflows/notes.yaml.yml"
  printf 'name: Not actionlint\n' >"${tree}/.github/workflows/actionlint.yml.yml"
  printf 'not a workflow\n' >"${tree}/.github/workflows/notes.txt"
  local name
  for name in notesyml notesyaml notes.yml.bak notes.yaml.bak
  do
    printf 'not a workflow\n' >"${tree}/.github/workflows/${name}"
  done
  printf 'not: a workflow\n' >"${tree}/.github/workflows/sub/notes.yml"
  local path
  for path in "${markdown_files[@]}"
  do
    printf '# Notes\n' >"${tree}/${path}"
  done
  local extension
  for extension in md livemd markdown mdown mdwn mkd mkdn mkdown ronn scd workbook
  do
    printf 'not Markdown\n' >"${tree}/notes${extension}"
    printf 'not Markdown\n' >"${tree}/notes.${extension}.bak"
  done
  # rubocop-md takes an extension only in small letters, so brew style does
  # not check caps.MD as Markdown, and the script leaves these out.
  for extension in MD LIVEMD MARKDOWN MDOWN MDWN MKD MKDN MKDOWN RONN SCD WORKBOOK
  do
    printf 'not Markdown to rubocop-md\n' >"${tree}/caps.${extension}"
  done
  printf '# Inside git\n' >"${tree}/.git/notes.md"
  ln -s notes.md "${tree}/.git/linked.md"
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

# Writes what the stub logs for brew run in the named tree with the given
# arguments: the tree's physical root followed by a NUL, the count, then each
# argument followed by a NUL.
expect_arguments()
{
  physical_of "$1"
  shift
  {
    printf '%s\0' "${physical_root}"
    echo "$#"
    printf '%s\0' "$@"
  } >"${work}/expected"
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

# Runs the copy of the script in the named tree with the stub brew and keeps
# the whole output; a brew run is noted in the output. Sets status.
run_tree()
{
  local tree="$1"
  shift
  status=0
  (cd "${work}" && STUB_LOG="${tree}.log" PATH="${work}/bin:${PATH}" "$@" "${tree}/scripts/style-tap.sh") >"${work}/out" 2>&1 || status="$?"
}

# Runs a tree that must stop before brew runs, and adds a line when brew ran.
run_stopped()
{
  run_tree "$@"
  if [[ -e "$1.log" ]]
  then
    echo "brew ran" >>"${work}/out"
  fi
}

# What brew style gets for a whole tree, list by list, in byte order.
cask_arguments=(Casks/a.rb Casks/a/archive/example.rb Casks/k/Upper.rb Casks/k/a-b.rb Casks/k/a_b.rb Casks/k/koegaki.rb)
workflow_arguments=(.github/workflows/Upper.yml .github/workflows/a-b.yml .github/workflows/a_b.yml .github/workflows/actionlint.yml.yml .github/workflows/bump.yml .github/workflows/notes.yaml.yml .github/workflows/tests.yml)
markdown_arguments=(.github/PULL_REQUEST_TEMPLATE.md .github/workflows/README.md Casks/README.md Casks/k/notes.md README.md docs/a-b.md docs/a_b.md docs/guides/deep/page.md docs/spec.md guide.mkd notes.livemd notes.markdown notes.mdown notes.mdwn notes.mkdn notes.mkdown notes.ronn notes.scd notes.workbook)
full_arguments=(style -- "${cask_arguments[@]}" "${workflow_arguments[@]}" "${markdown_arguments[@]}")

# What the script says after a path that is not a plain path.
not_plain="is not a plain path; this script passes only paths of ASCII letters, digits, dot, underscore, dash and slash, with no name that starts with -; rename it"

make_tree "${work}/full"
run_tree "${work}/full"
expect_output
verdict "brew style runs quietly on the tree" 0 "${status}"
expect_arguments "${work}/full" "${full_arguments[@]}"
copy_log "${work}/full.log"
verdict "every cask at any depth, every workflow and every Markdown file outside .git follow -- to brew style, each one argument, in byte order" 0 0

# A tap with no Markdown file outside .git: brew style gets the casks and the
# workflows alone.
make_tree "${work}/no-markdown"
for path in "${markdown_files[@]}"
do
  rm "${work}/no-markdown/${path}"
done
run_tree "${work}/no-markdown"
expect_output
verdict "with no Markdown file, brew style runs quietly" 0 "${status}"
expect_arguments "${work}/no-markdown" style -- "${cask_arguments[@]}" "${workflow_arguments[@]}"
copy_log "${work}/no-markdown.log"
verdict "with no Markdown file, the casks and the workflows follow -- to brew style" 0 0

# The temporary folder the script makes is gone after the run.
make_tree "${work}/cleanup"
run_tree "${work}/cleanup" env PATH="${work}/temp-bin:${work}/bin:${PATH}" STUB_TEMP="${work}/cleanup-temp"
[[ -e "${work}/cleanup-temp.made" ]] || echo "mktemp did not make the folder" >>"${work}/out"
[[ ! -e "${work}/cleanup-temp" ]] || echo "the temporary folder ${work}/cleanup-temp is still there" >>"${work}/out"
expect_output
verdict "the temporary folder is removed after the run" 0 "${status}"

make_tree "${work}/status"
run_tree "${work}/status" env STUB_STATUS=3
expect_output
verdict "the status of brew style is the status of the script" 3 "${status}"

# A cleanup that fails changes no status: brew style's 3 stays 3 and its 0
# stays 0. The stub rm's line shows the cleanup ran.
make_tree "${work}/rm-fails"
run_tree "${work}/rm-fails" env PATH="${work}/temp-bin:${work}/rm-bin:${work}/bin:${PATH}" STUB_TEMP="${work}/rm-fails-temp" STUB_STATUS=3
expect_output "rm: the stub removes nothing"
verdict "a cleanup that fails keeps the status of brew style" 3 "${status}"

make_tree "${work}/rm-fails-ok"
run_tree "${work}/rm-fails-ok" env PATH="${work}/temp-bin:${work}/rm-bin:${work}/bin:${PATH}" STUB_TEMP="${work}/rm-fails-ok-temp"
expect_output "rm: the stub removes nothing"
verdict "a cleanup that fails keeps a run that passed at 0" 0 "${status}"

# A listing that fails after one path stops the script before brew runs, so a
# part of a list never reaches brew style. The find calls are, in order, the
# links, the casks, the workflows and the Markdown files; the sort calls are
# the casks, the workflows and the Markdown files. The stub's line says it
# printed one path. The search for links has a link to find, and the script
# reports the failed search, not the link.
make_tree "${work}/links-fail"
ln -s ../a.rb "${work}/links-fail/Casks/k/linked.rb"
run_stopped "${work}/links-fail" env PATH="${work}/fail-bin:${work}/bin:${PATH}" STUB_COUNT="${work}/links-fail.count" STUB_FIND_FAIL=1
expect_output "find: the stub failed after printing 1 path" "style-tap: could not look for links"
verdict "a search for links that fails after one link stops the script before brew runs" 1 "${status}"

# A sorted listing keeps the status of its find as well: find writes to a file
# and the script checks its status before sort reads the file. Sorting the
# output of find through a process substitution would lose that status.
make_tree "${work}/casks-find-fail"
run_stopped "${work}/casks-find-fail" env PATH="${work}/fail-bin:${work}/bin:${PATH}" STUB_COUNT="${work}/casks-find-fail.count" STUB_FIND_FAIL=2
expect_output "find: the stub failed after printing 1 path" "style-tap: could not list the casks"
verdict "a cask search that fails after one path stops the script before brew runs" 1 "${status}"

make_tree "${work}/workflows-find-fail"
run_stopped "${work}/workflows-find-fail" env PATH="${work}/fail-bin:${work}/bin:${PATH}" STUB_COUNT="${work}/workflows-find-fail.count" STUB_FIND_FAIL=3
expect_output "find: the stub failed after printing 1 path" "style-tap: could not list the workflows"
verdict "a workflow search that fails after one path stops the script before brew runs" 1 "${status}"

make_tree "${work}/markdown-find-fail"
run_stopped "${work}/markdown-find-fail" env PATH="${work}/fail-bin:${work}/bin:${PATH}" STUB_COUNT="${work}/markdown-find-fail.count" STUB_FIND_FAIL=4
expect_output "find: the stub failed after printing 1 path" "style-tap: could not list the Markdown files"
verdict "a Markdown search that fails after one path stops the script before brew runs" 1 "${status}"

make_tree "${work}/casks-fail"
run_stopped "${work}/casks-fail" env PATH="${work}/fail-bin:${work}/bin:${PATH}" STUB_COUNT="${work}/casks-fail.count" STUB_SORT_FAIL=1
expect_output "sort: the stub failed after printing 1 path" "style-tap: could not list the casks"
verdict "a cask listing that fails after one path stops the script before brew runs" 1 "${status}"

make_tree "${work}/workflows-fail"
run_stopped "${work}/workflows-fail" env PATH="${work}/fail-bin:${work}/bin:${PATH}" STUB_COUNT="${work}/workflows-fail.count" STUB_SORT_FAIL=2
expect_output "sort: the stub failed after printing 1 path" "style-tap: could not list the workflows"
verdict "a workflow listing that fails after one path stops the script before brew runs" 1 "${status}"

make_tree "${work}/markdown-fail"
run_stopped "${work}/markdown-fail" env PATH="${work}/fail-bin:${work}/bin:${PATH}" STUB_COUNT="${work}/markdown-fail.count" STUB_SORT_FAIL=3
expect_output "sort: the stub failed after printing 1 path" "style-tap: could not list the Markdown files"
verdict "a Markdown listing that fails after one path stops the script before brew runs" 1 "${status}"

make_tree "${work}/yaml"
printf 'name: Bump\n' >"${work}/yaml/.github/workflows/bump.yaml"
run_stopped "${work}/yaml"
expect_output "style-tap: .github/workflows/bump.yaml is named .yaml; this script passes workflows named .yml only; rename it to .yml"
verdict "a workflow named .yaml stops the script before brew runs" 1 "${status}"

# A workflow named actionlint stops the script whatever the case of its
# extension, and the stop for that name comes before the stops for the
# extension, so its message gives a name that passes: renamed as the message
# says, the tree is checked with the renamed workflow.
actionlint_case=0
for actionlint_name in actionlint.yml actionlint.yaml actionlint.YML
do
  actionlint_case=$((actionlint_case + 1))
  make_tree "${work}/actionlint-${actionlint_case}"
  printf 'name: actionlint\n' >"${work}/actionlint-${actionlint_case}/.github/workflows/${actionlint_name}"
  run_stopped "${work}/actionlint-${actionlint_case}"
  expect_output "style-tap: .github/workflows/${actionlint_name} is named actionlint; this script passes no workflow by that name; rename it, for example to lint-workflows.yml"
  verdict "a workflow named ${actionlint_name} stops the script before brew runs" 1 "${status}"

  mv "${work}/actionlint-${actionlint_case}/.github/workflows/${actionlint_name}" "${work}/actionlint-${actionlint_case}/.github/workflows/lint-workflows.yml"
  run_tree "${work}/actionlint-${actionlint_case}"
  expect_arguments "${work}/actionlint-${actionlint_case}" style -- "${cask_arguments[@]}" .github/workflows/Upper.yml .github/workflows/a-b.yml .github/workflows/a_b.yml .github/workflows/actionlint.yml.yml .github/workflows/bump.yml .github/workflows/lint-workflows.yml .github/workflows/notes.yaml.yml .github/workflows/tests.yml "${markdown_arguments[@]}"
  copy_log "${work}/actionlint-${actionlint_case}.log"
  verdict "${actionlint_name} renamed to lint-workflows.yml, as the message says, is checked with the other workflows" 0 "${status}"
done

make_tree "${work}/no-casks"
for path in "${cask_arguments[@]}"
do
  rm "${work}/no-casks/${path}"
done
run_stopped "${work}/no-casks"
expect_output "style-tap: found no cask files under Casks/"
verdict "no cask file stops the script before brew runs, though another file is under Casks/" 1 "${status}"

make_tree "${work}/no-workflows"
for path in "${workflow_arguments[@]}"
do
  rm "${work}/no-workflows/${path}"
done
run_stopped "${work}/no-workflows"
expect_output "style-tap: found no workflow files in .github/workflows/"
verdict "no workflow file stops the script before brew runs, though another file is in .github/workflows/" 1 "${status}"

# A symbolic link stops the script before brew runs: a link to a file that
# exists (this case and the next two), a dangling link (the fourth) and a link
# to a folder (the fifth).
make_tree "${work}/cask-link"
ln -s ../a.rb "${work}/cask-link/Casks/k/linked.rb"
run_stopped "${work}/cask-link"
[[ -f "${work}/cask-link/Casks/k/linked.rb" ]] || echo "the fixture link does not reach an existing file" >>"${work}/out"
expect_output "style-tap: Casks/k/linked.rb is a symbolic link; replace it with what it points to, or remove it"
verdict "a symbolic link to an existing file under Casks/ stops the script before brew runs" 1 "${status}"

make_tree "${work}/workflow-link"
ln -s tests.yml "${work}/workflow-link/.github/workflows/linked.yml"
run_stopped "${work}/workflow-link"
[[ -f "${work}/workflow-link/.github/workflows/linked.yml" ]] || echo "the fixture link does not reach an existing file" >>"${work}/out"
expect_output "style-tap: .github/workflows/linked.yml is a symbolic link; replace it with what it points to, or remove it"
verdict "a symbolic link in .github/workflows/ stops the script before brew runs" 1 "${status}"

make_tree "${work}/markdown-link"
ln -s ../README.md "${work}/markdown-link/docs/linked.md"
run_stopped "${work}/markdown-link"
[[ -f "${work}/markdown-link/docs/linked.md" ]] || echo "the fixture link does not reach an existing file" >>"${work}/out"
expect_output "style-tap: docs/linked.md is a symbolic link; replace it with what it points to, or remove it"
verdict "a symbolic link with a Markdown name stops the script before brew runs" 1 "${status}"

make_tree "${work}/dangling-link"
ln -s missing.rb "${work}/dangling-link/Casks/k/dangling.rb"
run_stopped "${work}/dangling-link"
[[ ! -e "${work}/dangling-link/Casks/k/dangling.rb" ]] || echo "the fixture link is not dangling" >>"${work}/out"
expect_output "style-tap: Casks/k/dangling.rb is a symbolic link; replace it with what it points to, or remove it"
verdict "a dangling symbolic link under Casks/ stops the script before brew runs" 1 "${status}"
# A dangling link points to nothing to put in its place; removed, as the
# message allows, it lets the tree through.
rm "${work}/dangling-link/Casks/k/dangling.rb"
run_tree "${work}/dangling-link"
expect_arguments "${work}/dangling-link" "${full_arguments[@]}"
copy_log "${work}/dangling-link.log"
verdict "with the dangling link removed, as the message says, the tree is checked" 0 "${status}"

# This link sits three folders down and its name matches no cask, workflow or
# Markdown name.
make_tree "${work}/folder-link"
ln -s ../../k "${work}/folder-link/Casks/a/archive/shared"
run_stopped "${work}/folder-link"
[[ -d "${work}/folder-link/Casks/a/archive/shared" ]] || echo "the fixture link does not reach a folder" >>"${work}/out"
expect_output "style-tap: Casks/a/archive/shared is a symbolic link; replace it with what it points to, or remove it"
verdict "a link to a folder three folders down, its name matching no pattern, stops the script before brew runs" 1 "${status}"

# .github linked to another folder stops the script at the link guard. The
# walks from the root do not follow links, so without that guard the workflow
# list would be empty and the stop for an empty list would fire instead.
make_tree "${work}/github-link"
mv "${work}/github-link/.github" "${work}/github-link/real-github"
ln -s real-github "${work}/github-link/.github"
run_stopped "${work}/github-link"
expect_output "style-tap: .github is a symbolic link; replace it with what it points to, or remove it"
verdict ".github linked to another folder stops the script before brew runs" 1 "${status}"

# Casks linked to another folder stops the script as well.
make_tree "${work}/casks-link"
mv "${work}/casks-link/Casks" "${work}/casks-link/real-casks"
ln -s real-casks "${work}/casks-link/Casks"
run_stopped "${work}/casks-link"
expect_output "style-tap: Casks is a symbolic link; replace it with what it points to, or remove it"
verdict "Casks linked to another folder stops the script before brew runs" 1 "${status}"

# A file named .rubocop at the checkout's root stops the script before brew
# runs, whatever it holds; a folder by that name is fine.
make_tree "${work}/rubocop-file"
printf -- '--changed\n' >"${work}/rubocop-file/.rubocop"
run_stopped "${work}/rubocop-file"
expect_output "style-tap: .rubocop is at the checkout's root; this script does not run with a file named .rubocop there; remove it"
verdict "a file named .rubocop at the root stops the script before brew runs" 1 "${status}"

# The stop does not depend on the kind of file or its mode: RuboCop reads any
# .rubocop that exists and is not a folder, so an executable file, an empty
# file, a file its owner may not read and a named pipe stop the script too.
make_tree "${work}/rubocop-executable"
printf -- '--changed\n' >"${work}/rubocop-executable/.rubocop"
chmod +x "${work}/rubocop-executable/.rubocop"
run_stopped "${work}/rubocop-executable"
[[ -x "${work}/rubocop-executable/.rubocop" ]] || echo "the fixture .rubocop is not executable" >>"${work}/out"
expect_output "style-tap: .rubocop is at the checkout's root; this script does not run with a file named .rubocop there; remove it"
verdict "an executable file named .rubocop at the root stops the script before brew runs" 1 "${status}"

make_tree "${work}/rubocop-empty"
: >"${work}/rubocop-empty/.rubocop"
run_stopped "${work}/rubocop-empty"
expect_output "style-tap: .rubocop is at the checkout's root; this script does not run with a file named .rubocop there; remove it"
verdict "an empty file named .rubocop at the root stops the script before brew runs" 1 "${status}"

make_tree "${work}/rubocop-unreadable"
printf -- '--changed\n' >"${work}/rubocop-unreadable/.rubocop"
chmod 000 "${work}/rubocop-unreadable/.rubocop"
run_stopped "${work}/rubocop-unreadable"
# The superuser may read any file, so the fixture is checked as another user
# only.
if [[ "${EUID}" -ne 0 && -r "${work}/rubocop-unreadable/.rubocop" ]]
then
  echo "the fixture .rubocop is readable" >>"${work}/out"
fi
expect_output "style-tap: .rubocop is at the checkout's root; this script does not run with a file named .rubocop there; remove it"
verdict "a file named .rubocop that its owner may not read stops the script before brew runs" 1 "${status}"

make_tree "${work}/rubocop-pipe"
mkfifo "${work}/rubocop-pipe/.rubocop"
run_stopped "${work}/rubocop-pipe"
expect_output "style-tap: .rubocop is at the checkout's root; this script does not run with a file named .rubocop there; remove it"
verdict "a named pipe named .rubocop at the root stops the script before brew runs" 1 "${status}"

# A .rubocop that is a symbolic link to a file gets the .rubocop stop, not the
# link stop, so doing what the message says (remove it) lets the tree through.
make_tree "${work}/rubocop-link"
ln -s README.md "${work}/rubocop-link/.rubocop"
run_stopped "${work}/rubocop-link"
expect_output "style-tap: .rubocop is at the checkout's root; this script does not run with a file named .rubocop there; remove it"
verdict "a .rubocop that links to a file stops the script with the .rubocop message before brew runs" 1 "${status}"
rm "${work}/rubocop-link/.rubocop"
run_tree "${work}/rubocop-link"
expect_arguments "${work}/rubocop-link" "${full_arguments[@]}"
copy_log "${work}/rubocop-link.log"
verdict "with the linked .rubocop removed, as the message says, the tree is checked" 0 "${status}"

make_tree "${work}/rubocop-folder"
mkdir -p "${work}/rubocop-folder/.rubocop"
run_tree "${work}/rubocop-folder"
expect_arguments "${work}/rubocop-folder" "${full_arguments[@]}"
copy_log "${work}/rubocop-folder.log"
verdict "a folder named .rubocop at the root is fine" 0 "${status}"

# This script passes plain paths only: each listed path holds only ASCII
# letters, digits, dot, underscore, dash and slash, and no folder or file name
# in it starts with -. Every other path stops it, whatever character breaks
# the rule and wherever it stands, in the file's name or in a folder's name.
# Each kind of character has a case of its own, and each list has one.
# A tilde and an at sign are put in through these, so that the source holds
# no word that starts with a tilde and no text that looks like a mail address.
tilde="~"
at_sign="@"
plain_case=0
for plain_name in '--except-cops=Cask,notes.md' 'docs/deep/-x.md' 'docs/-x/page.md' 'docs/a b.md' 'docs/a b/page.md' $'docs/new\nline.md' $'docs/a\tb.md' "${tilde}/notes.md" "docs/a${tilde}b.md" 'docs/a*b.md' 'docs/a?b.md' 'docs/a[b.md' 'docs/a]b.md' 'docs/a{b.md' 'docs/a}b.md' 'docs/a\b.md' 'docs/[s]*.md' 'docs/a*b/page.md' 'docs/a+b.md' 'docs/a,b.md' 'docs/a=b.md' "docs/a${at_sign}b.md" 'docs/a%b.md' "docs/a'b.md" $'docs/caf\xc3\xa9.md' 'Casks/k/with space.rb' 'Casks/k/a*b.rb' '.github/workflows/a b.yml' '.github/workflows/a[b].yml'
do
  plain_case=$((plain_case + 1))
  make_tree "${work}/plain-${plain_case}"
  if [[ "${plain_name}" == */* ]]
  then
    mkdir -p "${work}/plain-${plain_case}/${plain_name%/*}"
  fi
  printf 'a name that is not plain\n' >"${work}/plain-${plain_case}/${plain_name}"
  run_stopped "${work}/plain-${plain_case}"
  expect_output "style-tap: ${plain_name} ${not_plain}"
  verdict "$(printf '%q' "${plain_name}") stops the script before brew runs" 1 "${status}"
done

# A name that is not plain stops the script even beside a plain name that
# differs from it only in a character that does not print (here the byte 1),
# in every list; a sort that merged the two and kept the plain one would leave
# the other out unchecked.
twin_case=0
for twin_name in $'Casks/k/ko\x01egaki.rb' $'.github/workflows/no\x01tes.yml' $'docs/no\x01tes.md'
do
  twin_case=$((twin_case + 1))
  make_tree "${work}/twin-${twin_case}"
  : >>"${work}/twin-${twin_case}/${twin_name//$'\x01'/}"
  printf 'a name that is not plain\n' >"${work}/twin-${twin_case}/${twin_name}"
  run_stopped "${work}/twin-${twin_case}"
  expect_output "style-tap: ${twin_name} ${not_plain}"
  verdict "$(printf '%q' "${twin_name}") stops the script before brew runs, beside $(printf '%q' "${twin_name//$'\x01'/}")" 1 "${status}"
done

# A file whose own name starts with a dot stops the script, in every list,
# whether the name is only a dot and an extension (.rb) or has more
# (.hidden.rb). A file in a folder whose name starts with a dot, such as
# .github/PULL_REQUEST_TEMPLATE.md in every tree, is not affected.
dot_case=0
for dot_name in Casks/k/.rb Casks/k/.hidden.rb .github/workflows/.yml .github/workflows/.hidden.yml docs/.md docs/.hidden.md
do
  dot_case=$((dot_case + 1))
  make_tree "${work}/dot-${dot_case}"
  printf 'a name that starts with a dot\n' >"${work}/dot-${dot_case}/${dot_name}"
  run_stopped "${work}/dot-${dot_case}"
  expect_output "style-tap: ${dot_name} starts with a dot; this script passes no file whose name starts with a dot; rename it"
  verdict "${dot_name}, whose name starts with a dot, stops the script before brew runs" 1 "${status}"
done

# The script passes casks named .rb and workflows named .yml only, in small
# letters: a cask or a workflow whose extension has a capital letter stops it.
make_tree "${work}/caps-cask"
printf 'cask "caps" do\nend\n' >"${work}/caps-cask/Casks/k/caps.RB"
run_stopped "${work}/caps-cask"
expect_output "style-tap: Casks/k/caps.RB is named .RB; this script passes casks named .rb only; rename it to .rb"
verdict "a cask named .RB stops the script before brew runs" 1 "${status}"

make_tree "${work}/caps-workflow"
printf 'name: Caps\n' >"${work}/caps-workflow/.github/workflows/caps.YML"
run_stopped "${work}/caps-workflow"
expect_output "style-tap: .github/workflows/caps.YML is named .YML; this script passes workflows named .yml only; rename it to .yml"
verdict "a workflow named .YML stops the script before brew runs" 1 "${status}"

make_tree "${work}/caps-yaml"
printf 'name: Caps\n' >"${work}/caps-yaml/.github/workflows/caps.YAML"
run_stopped "${work}/caps-yaml"
expect_output "style-tap: .github/workflows/caps.YAML is named .YAML; this script passes workflows named .yml only; rename it to .yml"
verdict "a workflow named .YAML stops the script before brew runs" 1 "${status}"

# Mixed case stops the script as well, so the listing cannot be narrowed to
# the small and the capital spellings alone.
make_tree "${work}/mixed-cask"
printf 'cask "example" do\nend\n' >"${work}/mixed-cask/Casks/k/example.Rb"
run_stopped "${work}/mixed-cask"
expect_output "style-tap: Casks/k/example.Rb is named .Rb; this script passes casks named .rb only; rename it to .rb"
verdict "a cask named .Rb stops the script before brew runs" 1 "${status}"

make_tree "${work}/mixed-yml"
printf 'name: Mixed\n' >"${work}/mixed-yml/.github/workflows/x.Yml"
run_stopped "${work}/mixed-yml"
expect_output "style-tap: .github/workflows/x.Yml is named .Yml; this script passes workflows named .yml only; rename it to .yml"
verdict "a workflow named .Yml stops the script before brew runs" 1 "${status}"

make_tree "${work}/mixed-yaml"
printf 'name: Mixed\n' >"${work}/mixed-yaml/.github/workflows/x.yAml"
run_stopped "${work}/mixed-yaml"
expect_output "style-tap: .github/workflows/x.yAml is named .yAml; this script passes workflows named .yml only; rename it to .yml"
verdict "a workflow named .yAml stops the script before brew runs" 1 "${status}"

# A checkout folder whose path holds one of * ? [ ] { } or \ stops the script
# before brew runs; each character has a case of its own. The script judges
# the folder's physical path (the temporary folder's own path goes through
# the /var link on macOS, so the message names the physical one). A space in
# that path is fine, and so is a newline at its end (the case after these).
root_case=0
for root_name in 'tap[1]*' 'a*b' 'a?b' 'a[b' 'a]b' 'a{b' 'a}b' 'a\b'
do
  root_case=$((root_case + 1))
  root_tree="${work}/roots-${root_case}/${root_name}"
  make_tree "${root_tree}"
  run_stopped "${root_tree}"
  physical="$(cd "${root_tree}" && pwd -P)"
  expect_output "style-tap: the checkout folder ${physical} has one of * ? [ ] { } or \\ in its path; this script does not run brew style from such a folder; move the checkout"
  verdict "a checkout folder named $(printf '%q' "${root_name}") stops the script before brew runs" 1 "${status}"
done

space_tree="${work}/with space/tree"
make_tree "${space_tree}"
run_tree "${space_tree}"
expect_arguments "${space_tree}" "${full_arguments[@]}"
copy_log "${space_tree}.log"
verdict "a checkout folder with a space in its path is checked" 0 "${status}"

# A plain symbolic link on the way to the checkout does not hide its physical
# path: a checkout named tap[1]* reached through a link named tap stops the
# script, and an ordinary checkout reached through a link is checked.
mkdir -p "${work}/real"
make_tree "${work}/real/tap[1]*"
ln -s "real/tap[1]*" "${work}/tap"
run_stopped "${work}/tap"
physical="$(cd "${work}/real/tap[1]*" && pwd -P)"
expect_output "style-tap: the checkout folder ${physical} has one of * ? [ ] { } or \\ in its path; this script does not run brew style from such a folder; move the checkout"
verdict "a checkout named tap[1]* reached through a link named tap stops the script before brew runs" 1 "${status}"

make_tree "${work}/real/plain"
ln -s "real/plain" "${work}/plain-link"
run_tree "${work}/plain-link"
expect_arguments "${work}/plain-link" "${full_arguments[@]}"
copy_log "${work}/plain-link.log"
verdict "an ordinary checkout reached through a link is checked" 0 "${status}"

# A folder renamed only in case (Casks to casks, .github to .GitHub, workflows
# to Workflows) leaves its list empty, so the stop for an empty list fires:
# each list is built from a walk from the root, spelled as on disk, with folder
# tests in exact case. This holds on every disk; on a disk that ignores case,
# as the macOS runners' does (measured Dec 5, 2026), the renamed folder can
# still be reached through its old spelling, which is how a walk started from
# a named folder would let its files through. .GitHub is renamed whole, so a
# walk started from ./.github fails the case too.
make_tree "${work}/renamed-workflows"
mv "${work}/renamed-workflows/.github/workflows" "${work}/renamed-workflows/.github/Workflows"
run_stopped "${work}/renamed-workflows"
expect_output "style-tap: found no workflow files in .github/workflows/"
verdict "a folder spelled .github/Workflows stops the script before brew runs" 1 "${status}"

make_tree "${work}/renamed-github"
mv "${work}/renamed-github/.github" "${work}/renamed-github/.GitHub"
run_stopped "${work}/renamed-github"
expect_output "style-tap: found no workflow files in .github/workflows/"
verdict "a folder spelled .GitHub/workflows stops the script before brew runs" 1 "${status}"

make_tree "${work}/renamed-casks"
mv "${work}/renamed-casks/Casks" "${work}/renamed-casks/casks"
run_stopped "${work}/renamed-casks"
expect_output "style-tap: found no cask files under Casks/"
verdict "a folder spelled casks stops the script before brew runs" 1 "${status}"

# A checkout whose folder name ends with a newline, beside one with the same
# name without it: the script checks the checkout it lives in.
newline_tree="${work}/newline/tree"$'\n'
make_tree "${newline_tree}"
make_tree "${work}/newline/tree"
printf 'cask "sibling" do\nend\n' >"${work}/newline/tree/Casks/sibling.rb"
run_tree "${newline_tree}"
expect_arguments "${newline_tree}" "${full_arguments[@]}"
copy_log "${newline_tree}.log"
verdict "a checkout whose folder name ends with a newline is the one checked" 0 "${status}"

# Run by a relative path while CDPATH names another folder that holds a
# scripts/ folder, the script still checks its own tree.
make_tree "${work}/cdpath"
mkdir -p "${work}/decoy/scripts"
status=0
(cd "${work}/cdpath" && CDPATH="${work}/decoy" STUB_LOG="${work}/cdpath.log" PATH="${work}/bin:${PATH}" scripts/style-tap.sh) >"${work}/out" 2>&1 || status="$?"
expect_output
verdict "with CDPATH set, a run by a relative path is quiet" 0 "${status}"
expect_arguments "${work}/cdpath" "${full_arguments[@]}"
copy_log "${work}/cdpath.log"
verdict "with CDPATH set, a run by a relative path checks its own tree" 0 0

# Run from inside another tree that holds other files, the script checks its
# own tree: brew runs in its own physical root and gets its own files.
make_tree "${work}/own"
make_tree "${work}/other"
printf 'cask "other" do\nend\n' >"${work}/other/Casks/other.rb"
printf '# Other\n' >"${work}/other/docs/other.md"
status=0
(cd "${work}/other" && STUB_LOG="${work}/own.log" PATH="${work}/bin:${PATH}" "${work}/own/scripts/style-tap.sh") >"${work}/out" 2>&1 || status="$?"
expect_output
verdict "run from inside another tree, the script is quiet" 0 "${status}"
expect_arguments "${work}/own" "${full_arguments[@]}"
copy_log "${work}/own.log"
verdict "run from inside another tree, brew runs in the script's own root on its own files" 0 0

# Called through a link followed by .., as <layout>/work/current/../tap/
# scripts/style-tap.sh where current links to <layout>/trees/base, the script
# checks the tree it was opened in, <layout>/trees/tap, and not <layout>/work/
# tap, which a path read without the link would name; that tree holds an extra
# cask.
layout="${work}/layout"
mkdir -p "${layout}/trees/base" "${layout}/work"
make_tree "${layout}/trees/tap"
make_tree "${layout}/work/tap"
printf 'cask "wrong" do\nend\n' >"${layout}/work/tap/Casks/wrong.rb"
ln -s "${layout}/trees/base" "${layout}/work/current"
status=0
(cd "${work}" && STUB_LOG="${work}/layout.log" PATH="${work}/bin:${PATH}" "${layout}/work/current/../tap/scripts/style-tap.sh") >"${work}/out" 2>&1 || status="$?"
expect_output
verdict "called through a link followed by .., the script is quiet" 0 "${status}"
expect_arguments "${layout}/trees/tap" "${full_arguments[@]}"
copy_log "${work}/layout.log"
verdict "called through a link followed by .., the script checks the tree it was opened in" 0 0

# Run as bash -- with a relative path that starts with - (the kernel cannot
# start such a path itself: bash would read it as options), from the folder
# that holds a checkout named -tap, the script still finds its own tree; a
# dirname without -- would print nothing, and the root would become /.
mkdir -p "${work}/dash-parent"
make_tree "${work}/dash-parent/-tap"
status=0
(cd "${work}/dash-parent" && STUB_LOG="${work}/dash-root.log" PATH="${work}/bin:${PATH}" /bin/bash -- -tap/scripts/style-tap.sh) >"${work}/out" 2>&1 || status="$?"
expect_output
verdict "called by a relative path that starts with -, the script is quiet" 0 "${status}"
expect_arguments "${work}/dash-parent/-tap" "${full_arguments[@]}"
copy_log "${work}/dash-root.log"
verdict "called by a relative path that starts with -, the script checks its own tree" 0 0

# A scripts folder linked to the scripts of a clean copy of the tap, at
# vendor/tap/scripts, stops the script before brew runs: a physical step to
# the root would land in vendor/tap and check that copy, not this checkout.
make_tree "${work}/vendored"
make_tree "${work}/vendored/vendor/tap"
mv "${work}/vendored/scripts" "${work}/vendored/scripts-moved"
ln -s vendor/tap/scripts "${work}/vendored/scripts"
run_stopped "${work}/vendored"
expect_output "style-tap: ${work}/vendored/scripts is a symbolic link; this script does not run from a scripts folder that is a symbolic link"
verdict "a scripts folder linked to vendor/tap/scripts stops the script before brew runs" 1 "${status}"

# The same, called as the tests workflow calls it: from the tree's root, by
# the relative path scripts/style-tap.sh.
make_tree "${work}/vendored-relative"
make_tree "${work}/vendored-relative/vendor/tap"
mv "${work}/vendored-relative/scripts" "${work}/vendored-relative/scripts-moved"
ln -s vendor/tap/scripts "${work}/vendored-relative/scripts"
status=0
(cd "${work}/vendored-relative" && STUB_LOG="${work}/vendored-relative.log" PATH="${work}/bin:${PATH}" scripts/style-tap.sh) >"${work}/out" 2>&1 || status="$?"
[[ ! -e "${work}/vendored-relative.log" ]] || echo "brew ran" >>"${work}/out"
expect_output "style-tap: scripts is a symbolic link; this script does not run from a scripts folder that is a symbolic link"
verdict "called from the root as scripts/style-tap.sh, a scripts folder linked to vendor/tap/scripts stops the script before brew runs" 1 "${status}"

# An ordinary tree called the same way, from its root as scripts/style-tap.sh,
# is checked with every file.
make_tree "${work}/relative-call"
status=0
(cd "${work}/relative-call" && STUB_LOG="${work}/relative-call.log" PATH="${work}/bin:${PATH}" scripts/style-tap.sh) >"${work}/out" 2>&1 || status="$?"
expect_output
verdict "called from the root as scripts/style-tap.sh, an ordinary tree is quiet" 0 "${status}"
expect_arguments "${work}/relative-call" "${full_arguments[@]}"
copy_log "${work}/relative-call.log"
verdict "called from the root as scripts/style-tap.sh, an ordinary tree is checked with every file" 0 0

# The script does not run through a symbolic link to it: a link at
# B/bin/style-tap to A/scripts/style-tap.sh, kept in a folder outside both
# trees so no link check inside a tree sees it, stops it before brew runs, and
# so does scripts/style-tap.sh itself being a link inside the checkout.
make_tree "${work}/helper-target"
mkdir -p "${work}/helper-links"
ln -s "${work}/helper-target/scripts/style-tap.sh" "${work}/helper-links/style-tap"
status=0
(cd "${work}" && STUB_LOG="${work}/helper-links.log" PATH="${work}/bin:${PATH}" "${work}/helper-links/style-tap") >"${work}/out" 2>&1 || status="$?"
[[ ! -e "${work}/helper-links.log" ]] || echo "brew ran" >>"${work}/out"
expect_output "style-tap: ${work}/helper-links/style-tap is a symbolic link; this script does not run through a symbolic link"
verdict "run through a link to the script, kept outside any tree, the script stops before brew runs" 1 "${status}"

make_tree "${work}/helper-link-inside"
mkdir -p "${work}/helper-link-inside/tools"
mv "${work}/helper-link-inside/scripts/style-tap.sh" "${work}/helper-link-inside/tools/style-tap.sh"
ln -s ../tools/style-tap.sh "${work}/helper-link-inside/scripts/style-tap.sh"
run_stopped "${work}/helper-link-inside"
expect_output "style-tap: ${work}/helper-link-inside/scripts/style-tap.sh is a symbolic link; this script does not run through a symbolic link"
verdict "scripts/style-tap.sh being a link inside the checkout stops the script before brew runs" 1 "${status}"

if [[ "${failures}" -gt 0 ]]
then
  echo "${failures} failed"
  exit 1
fi
echo "all passed"
finished=1
