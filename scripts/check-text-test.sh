#!/bin/bash
# Tests for check-text.sh. Writes sample files from byte escapes, so this file
# holds none of the characters the check rejects. Every case compares the exit
# status and the whole output.
#
# Usage: scripts/check-text-test.sh

set -euo pipefail
# cd runs inside command substitutions below; a CDPATH from the caller would
# make it print the folder and name another one.
unset CDPATH
# No stub setting may come from the caller: each case names the ones it uses.
# Nor may a Perl module setting, which the read error cases set for one run.
unset "${!STUB_@}" PERL5OPT PERL5LIB

script="$(cd -P -- "$(dirname -- "$0")" && pwd -P)/check-text.sh"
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

# Writes the given lines, each a whole line, as the expected output; with no
# lines it is empty. verdict then compares the whole output with it, so a line
# that is missing, merged with another, cut short or extra fails the case.
expect_output()
{
  : >"${work}/expected"
  if [[ "$#" -gt 0 ]]
  then
    printf '%s\n' "$@" >"${work}/expected"
  fi
}

# Passes the case when the run exited with the expected status and printed
# exactly the expected output. The outputs of a failed case are shown byte for
# byte (LC_ALL=C), so bytes that are not UTF-8 cannot stop sed and the run.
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
    LC_ALL=C sed 's/^/    /' "${work}/expected"
    echo
    echo "  output:"
    LC_ALL=C sed 's/^/    /' "${work}/out"
    echo
    failures=$((failures + 1))
  fi
}

# Runs the check on one file. Every argument after the file is a whole line of
# the expected output.
check()
{
  local name="$1"
  local expected_status="$2"
  local file="$3"
  shift 3
  local status=0
  "${script}" "${file}" >"${work}/out" 2>&1 || status="$?"
  expect_output "$@"
  verdict "${name}" "${expected_status}" "${status}"
}

printf 'Write to support@freedom-terminal.com with any question.\n' >"${work}/clean.md"
check "plain text with the support address passes" 0 "${work}/clean.md"

printf 'One idea \xe2\x80\x94 another idea.\n' >"${work}/em-dash.md"
check "an em dash fails" 1 "${work}/em-dash.md" "${work}/em-dash.md:1: em dash or en dash"

printf 'Pages 1\xe2\x80\x932.\n' >"${work}/en-dash.md"
check "an en dash fails" 1 "${work}/en-dash.md" "${work}/en-dash.md:1: em dash or en dash"

printf 'Done \xf0\x9f\x8e\x89\n' >"${work}/emoji.md"
check "an emoji fails" 1 "${work}/emoji.md" "${work}/emoji.md:1: emoji"

printf 'Ready \xe2\x9c\x85\n' >"${work}/symbol-emoji.md"
check "a symbol emoji fails" 1 "${work}/symbol-emoji.md" "${work}/symbol-emoji.md:1: emoji"

# The left right arrow is not an emoji by default and sits outside the blocked
# ranges; only the emoji variation selector after it makes it one.
printf 'Swap \xe2\x86\x94\xef\xb8\x8f sides.\n' >"${work}/variation.md"
check "the emoji variation selector fails" 1 "${work}/variation.md" "${work}/variation.md:1: emoji"

# A keycap, a digit with the combining enclosing keycap, is an emoji with or
# without the variation selector between them.
printf 'Press 1\357\270\217\342\203\243 now.\n' >"${work}/keycap-full.md"
check "a keycap with the variation selector fails" 1 "${work}/keycap-full.md" "${work}/keycap-full.md:1: emoji"
printf 'Press 1\342\203\243 now.\n' >"${work}/keycap-bare.md"
check "a keycap without the variation selector fails" 1 "${work}/keycap-bare.md" "${work}/keycap-bare.md:1: emoji"

# Two other addresses on one line, around the support address: each other one
# is reported. The addresses are built here, so this file holds none.
printf -v first '%s@%s.com' someone example
printf -v second '%s@%s.org' another example
printf 'Mail %s, support@freedom-terminal.com or %s.\n' "${first}" "${second}" >"${work}/other-email.md"
check "every other contact address fails" 1 "${work}/other-email.md" "${work}/other-email.md:1: contact address ${first}" "${work}/other-email.md:1: contact address ${second}"

# The support address is still the support address wherever ordinary text
# puts it: after punctuation, mailto:, a path, a quote, a code span, emphasis,
# strike, a shell comment, "=", "?", a brace, a table bar or text in a script
# without spaces, before such text and a later host name, and at the very start
# and very end of a line.
printf 'Write (support@freedom-terminal.com) or <support@freedom-terminal.com>,\nmailto:support@freedom-terminal.com or https://freedom-terminal.com/help/support@freedom-terminal.com.\n' >"${work}/support-forms.md"
printf '%s\n' "'support@freedom-terminal.com' or \`support@freedom-terminal.com\` or *support@freedom-terminal.com*" "email=support@freedom-terminal.com and mailto:?to=support@freedom-terminal.com" "{support@freedom-terminal.com} and |support@freedom-terminal.com|" >>"${work}/support-forms.md"
printf '%s\n' "~~support@freedom-terminal.com~~ and" "#support@freedom-terminal.com" "support@freedom-terminal.com answers every question" "Write to support@freedom-terminal.com" >>"${work}/support-forms.md"
cjk_before="$(printf '\346\227\245\346\234\254')"
cjk_after="$(printf '\343\201\247\343\201\231')"
printf '%s%s\n%s%s\n' "${cjk_before}" support@freedom-terminal.com support@freedom-terminal.com "${cjk_after}" >>"${work}/support-forms.md"
write_to="$(printf '\350\257\267\345\206\231\344\277\241\345\210\260')"
or_visit="$(printf '\346\210\226\350\256\277\351\227\256')"
printf '%s%s%s%s\n' "${write_to}" support@freedom-terminal.com "${or_visit}" freedom-terminal.com >>"${work}/support-forms.md"
check "the support address in ordinary text passes" 0 "${work}/support-forms.md"

# A decided limit, stated in the header of check-text.sh: a character outside
# the local part set ends the mailbox name, so this address is read from
# "support" and passes. A wider rule broke ordinary text; keep it this way.
printf -v bang '%s!%s' sales support@freedom-terminal.com
printf 'Mail %s today.\n' "${bang}" >"${work}/bang.md"
check "a mailbox that only ends in the support address passes, a decided limit" 0 "${work}/bang.md"

printf 'Use a-b and 1-2 with plain hyphens.\n' >"${work}/hyphens.md"
check "plain hyphens pass" 0 "${work}/hyphens.md"

printf 'Wait \xe2\x8c\x9a\n' >"${work}/watch.md"
check "the watch emoji fails" 1 "${work}/watch.md" "${work}/watch.md:1: emoji"

printf 'Done \xe2\x9c\x93\n' >"${work}/check-mark.md"
check "a check mark fails, on purpose" 1 "${work}/check-mark.md" "${work}/check-mark.md:1: emoji"

printf 'Use the \xe2\x8c\x98 key.\n' >"${work}/command-key.md"
check "the Command key symbol passes" 0 "${work}/command-key.md"

check "a missing file fails" 1 "${work}/missing.md" "${work}/missing.md: cannot read this file"

printf 'Plain text.\n' >"${work}/unreadable.md"
chmod 000 "${work}/unreadable.md"
check "an unreadable file fails" 1 "${work}/unreadable.md" "${work}/unreadable.md: cannot read this file"
chmod 644 "${work}/unreadable.md"

mkdir -p "${work}/folder.md"
check "a folder named as a file fails" 1 "${work}/folder.md" "${work}/folder.md: cannot read this file"

# The check reads UTF-8 text only. A Latin-1 line fails with one line, after
# the findings of the lines before it.
printf 'One idea \342\200\224 another idea.\nCaf\351 au lait.\nPlain text.\n' >"${work}/latin1.md"
check "a file that is not valid UTF-8 fails, after its earlier findings" 1 "${work}/latin1.md" "${work}/latin1.md:1: em dash or en dash" "${work}/latin1.md:2: not valid UTF-8"

# An encoded surrogate and a code point past U+10FFFF are not valid UTF-8.
printf 'Half \355\240\200 a pair.\n' >"${work}/surrogate.md"
check "an encoded surrogate is not valid UTF-8" 1 "${work}/surrogate.md" "${work}/surrogate.md:1: not valid UTF-8"
printf 'Past \364\220\200\200 the end.\n' >"${work}/past-max.md"
check "a code point past U+10FFFF is not valid UTF-8" 1 "${work}/past-max.md" "${work}/past-max.md:1: not valid UTF-8"

# An overlong form, and a sequence cut off at the end of the file, with and
# without a final newline, are not valid UTF-8.
printf 'Slash \300\257 here.\n' >"${work}/overlong.md"
check "an overlong form is not valid UTF-8" 1 "${work}/overlong.md" "${work}/overlong.md:1: not valid UTF-8"
printf 'Plain text.\nCut \342\200\n' >"${work}/cut-newline.md"
check "a sequence cut off before the final newline is not valid UTF-8" 1 "${work}/cut-newline.md" "${work}/cut-newline.md:2: not valid UTF-8"
printf 'Plain text.\nCut \342\200' >"${work}/cut-end.md"
check "a sequence cut off at the very end of the file is not valid UTF-8" 1 "${work}/cut-end.md" "${work}/cut-end.md:2: not valid UTF-8"

# A file longer than one read of 64 KiB. Line 1 (15 bytes) breaks a rule
# inside the first read, lines 2 to 3855 are 3854 clean lines of 17 bytes, and
# line 3856 starts at byte 65,533 with "A " and a two-byte letter whose bytes
# are 65,535 and 65,536, so the first read ends inside that letter, and the
# line breaks a rule after it.
printf 'Begin \342\200\224 end.\n' >"${work}/long.md"
i=0
while [[ "${i}" -lt 3854 ]]
do
  printf 'Plain text here.\n'
  i=$((i + 1))
done >>"${work}/long.md"
printf 'A \303\251t\303\251, one idea \342\200\224 another.\n' >>"${work}/long.md"
status=0
dd if="${work}/long.md" of="${work}/out" bs=1 skip=65535 count=2 2>/dev/null || status="$?"
printf '\303\251' >"${work}/expected"
verdict "the long file has a two-byte letter across the end of the first read" 0 "${status}"
check "a file longer than one read is checked to its end" 1 "${work}/long.md" "${work}/long.md:1: em dash or en dash" "${work}/long.md:3856: em dash or en dash"

# Only a line feed ends a line: a carriage return alone does not, and a carriage
# return and line feed end one line, not two.
printf 'first\r One idea \342\200\224 another idea.\n' >"${work}/lone-cr.md"
check "a carriage return alone does not end a line" 1 "${work}/lone-cr.md" "${work}/lone-cr.md:1: em dash or en dash"
printf 'One\r\nTwo\r\nThree \342\200\224 four.\r\n' >"${work}/crlf.md"
check "a carriage return and line feed end one line" 1 "${work}/crlf.md" "${work}/crlf.md:3: em dash or en dash"

# A file name is printed as its own bytes.
accented_name=$'caf\303\251.md'
printf 'One idea \342\200\224 another idea.\n' >"${work}/${accented_name}"
check "a name with an accent is printed as it is" 1 "${work}/${accented_name}" "${work}/${accented_name}:1: em dash or en dash"
# A PERL_UNICODE setting in the caller's environment changes neither the name
# nor how a file is read.
status=0
PERL_UNICODE=SD "${script}" "${work}/${accented_name}" "${work}/latin1.md" >"${work}/out" 2>&1 || status="$?"
expect_output "${work}/${accented_name}:1: em dash or en dash" "${work}/latin1.md:1: em dash or en dash" "${work}/latin1.md:2: not valid UTF-8"
verdict "a PERL_UNICODE setting changes nothing" 1 "${status}"

# File names given relative to their folder that start with "-" are files, not
# Perl switches: "--version" and "-e", which would take the next argument as code.
printf 'One idea \xe2\x80\x94 another idea.\n' >"${work}/--version"
(cd "${work}" && "${script}" --version >"${work}/out" 2>&1) && status=0 || status="$?"
expect_output "--version:1: em dash or en dash"
verdict "a relative file name like an option is scanned" 1 "${status}"
printf 'One idea \342\200\224 another idea.\n' >"${work}/-e"
(cd "${work}" && "${script}" -e >"${work}/out" 2>&1) && status=0 || status="$?"
expect_output "-e:1: em dash or en dash"
verdict "a relative file named -e is scanned, not run as code" 1 "${status}"

# Every named file is checked, in the order named: a clean one prints nothing,
# and a file that cannot be read does not stop the check of the files after it.
status=0
"${script}" "${work}/clean.md" "${work}/missing.md" "${work}/em-dash.md" "${work}/folder.md" >"${work}/out" 2>&1 || status="$?"
expect_output "${work}/missing.md: cannot read this file" "${work}/em-dash.md:1: em dash or en dash" "${work}/folder.md: cannot read this file"
verdict "every named file is checked, after a clean one and a missing one" 1 "${status}"

# A file that is not valid UTF-8 does not stop the check of the files after it.
printf 'Caf\351.\n' >"${work}/latin1-only.md"
status=0
"${script}" "${work}/clean.md" "${work}/latin1-only.md" "${work}/em-dash.md" >"${work}/out" 2>&1 || status="$?"
expect_output "${work}/latin1-only.md:1: not valid UTF-8" "${work}/em-dash.md:1: em dash or en dash"
verdict "a file that is not valid UTF-8 does not stop the files after it" 1 "${status}"

# A read that fails after the file opened is not taken for the end of the file.
# Perl loads this module through PERL5OPT, as it loads any module. After each
# open succeeds, the module points the file's descriptor at a write-only file,
# so every read of it fails, whichever read call the check uses, the way it
# would on a failing disk. The check has no branch for the test.
mkdir -p "${work}/lib"
cat >"${work}/lib/BreakRead.pm" <<'PERL'
package BreakRead;
use POSIX ();
open(my $write_only, ">>", "/dev/null") or die;
*CORE::GLOBAL::open = sub (*;$@) {
  my $opened = CORE::open($_[0], $_[1], $_[2]);
  POSIX::dup2(fileno($write_only), fileno($_[0])) if $opened;
  return $opened;
};
1;
PERL
status=0
PERL5LIB="${work}/lib" PERL5OPT=-MBreakRead "${script}" "${work}/clean.md" "${work}/em-dash.md" >"${work}/out" 2>&1 || status="$?"
expect_output "${work}/clean.md: cannot read this file" "${work}/em-dash.md: cannot read this file"
verdict "a read that fails after the open fails the check, for every file" 1 "${status}"
# The same way, an error that close reports after a full read fails the file.
cat >"${work}/lib/FailClose.pm" <<'PERL'
package FailClose;
*CORE::GLOBAL::close = sub (;*) {
  CORE::close($_[0]);
  return 0;
};
1;
PERL
status=0
PERL5LIB="${work}/lib" PERL5OPT=-MFailClose "${script}" "${work}/em-dash.md" >"${work}/out" 2>&1 || status="$?"
expect_output "${work}/em-dash.md: cannot read this file"
verdict "an error reported by close fails the check" 1 "${status}"
# A later read that fails while close still succeeds: this module lets the
# first read through, makes the second return undef, as a read that fails part
# way would, and leaves close alone. It counts read and sysread together, so
# the case follows the failure whichever of the two the check calls. The file
# is longer than one read and breaks a rule on line 1, inside the first read,
# so a check that also scanned what it read before the failure would print it.
cat >"${work}/lib/FailSecondRead.pm" <<'PERL'
package FailSecondRead;
my $calls = 0;
*CORE::GLOBAL::read = sub (*\$$;$) {
  return undef if ++$calls > 1;
  return CORE::read($_[0], ${$_[1]}, $_[2], $_[3] // 0);
};
*CORE::GLOBAL::sysread = sub (*\$$;$) {
  return undef if ++$calls > 1;
  return CORE::sysread($_[0], ${$_[1]}, $_[2], $_[3] // 0);
};
1;
PERL
status=0
PERL5LIB="${work}/lib" PERL5OPT=-MFailSecondRead "${script}" "${work}/long.md" >"${work}/out" 2>&1 || status="$?"
expect_output "${work}/long.md: cannot read this file"
verdict "a later read that fails fails the check, though close succeeds" 1 "${status}"

# Runs the check in a folder with the given arguments and an empty standard
# input, and adds any change to the folder's listing to the output, so a name
# that ran a command or was opened for writing fails the case. Sets status.
run_in()
{
  local folder="$1"
  shift
  ls -A "${folder}" >"${work}/before"
  status=0
  (cd "${folder}" && "${script}" "$@" </dev/null) >"${work}/out" 2>&1 || status="$?"
  ls -A "${folder}" >"${work}/after"
  if ! cmp -s "${work}/before" "${work}/after"
  then
    echo "the folder changed:" >>"${work}/out"
    diff "${work}/before" "${work}/after" >>"${work}/out" || true
  fi
}

# Every file name is opened as that file, never as a command, a mode or the
# standard input. Each name below holds a rule break that must be printed.
names=(" lead.md" "trail.md " "touch MARKER |" "| touch OTHER-MARKER" "<less.md" ">more.md" "-")
mkdir -p "${work}/names"
for name in "${names[@]}"
do
  printf 'One idea \xe2\x80\x94 another idea.\n' >"${work}/names/${name}"
done

# Runs the check in the names folder on one name, given relative to it so its
# first character stays first, and expects that name's rule break and exit 1.
check_name()
{
  local case_name="$1"
  local file="$2"
  run_in "${work}/names" "${file}"
  expect_output "${file}:1: em dash or en dash"
  verdict "${case_name}" 1 "${status}"
}

check_name "a named file with a leading space is read as that file" " lead.md"
check_name "a named file with a trailing space is read as that file" "trail.md "
check_name "a named file that ends in a pipe is read, and no command runs" "touch MARKER |"
check_name "a named file that starts with a pipe is read, and no command runs" "| touch OTHER-MARKER"
check_name "a named file that starts with < is read as that file" "<less.md"
check_name "a named file that starts with > is read, and nothing is written" ">more.md"
check_name "a named file called - is read as that file, not the standard input" "-"

# The same names, tracked, in a run with no arguments. git lists them in byte order.
mkdir -p "${work}/tracked-names"
git -C "${work}/tracked-names" init --quiet
for name in "${names[@]}"
do
  printf 'One idea \xe2\x80\x94 another idea.\n' >"${work}/tracked-names/${name}"
done
git -C "${work}/tracked-names" add -- "${names[@]}"
run_in "${work}/tracked-names"
expect_output " lead.md:1: em dash or en dash" "-:1: em dash or en dash" "<less.md:1: em dash or en dash" ">more.md:1: em dash or en dash" "touch MARKER |:1: em dash or en dash" "trail.md :1: em dash or en dash" "| touch OTHER-MARKER:1: em dash or en dash"
verdict "with no arguments, tracked names with spaces, pipes, <, > and - are read as those files" 1 "${status}"

# With no arguments the check covers the whole repository, even from a subfolder.
mkdir -p "${work}/repo/sub"
git -C "${work}/repo" init --quiet
printf 'One idea \xe2\x80\x94 another idea.\n' >"${work}/repo/README.md"
printf 'Plain text.\n' >"${work}/repo/sub/ok.md"
git -C "${work}/repo" add README.md sub/ok.md
(cd "${work}/repo/sub" && "${script}" >"${work}/out" 2>&1) && status=0 || status="$?"
expect_output "README.md:1: em dash or en dash"
verdict "with no arguments, a run from a subfolder checks the whole repository" 1 "${status}"

# Run with no arguments, a repository with no tracked files passes.
mkdir -p "${work}/empty"
git -C "${work}/empty" init --quiet
(cd "${work}/empty" && "${script}" >"${work}/out" 2>&1) && status=0 || status="$?"
expect_output
verdict "with no arguments, a repository with no tracked files passes" 0 "${status}"

# Every tracked file breaks a rule, so any file scanned prints a line. git lists
# them as 1.md, a.md, y.md, z.md.
mkdir -p "${work}/breaks"
git -C "${work}/breaks" init --quiet
for name in 1.md a.md y.md z.md
do
  printf 'One idea \xe2\x80\x94 another idea.\n' >"${work}/breaks/${name}"
done
git -C "${work}/breaks" add 1.md a.md y.md z.md
(cd "${work}/breaks" && "${script}" >"${work}/out" 2>&1) && status=0 || status="$?"
expect_output "1.md:1: em dash or en dash" "a.md:1: em dash or en dash" "y.md:1: em dash or en dash" "z.md:1: em dash or en dash"
verdict "with no arguments, every rule break is found" 1 "${status}"

# git lists a clean file first, then rule breaks on lines 2 and 3 of one file
# and line 1 of the next. A broken file that git does not track is not checked.
mkdir -p "${work}/clean-first"
git -C "${work}/clean-first" init --quiet
printf 'Plain text.\n' >"${work}/clean-first/a.md"
printf 'Plain text.\nOne idea \xe2\x80\x94 another idea.\nDone \xf0\x9f\x8e\x89\n' >"${work}/clean-first/y.md"
printf 'One idea \xe2\x80\x94 another idea.\n' >"${work}/clean-first/z.md"
printf 'One idea \xe2\x80\x94 another idea.\n' >"${work}/clean-first/untracked.md"
git -C "${work}/clean-first" add a.md y.md z.md
(cd "${work}/clean-first" && "${script}" >"${work}/out" 2>&1) && status=0 || status="$?"
expect_output "y.md:2: em dash or en dash" "y.md:3: emoji" "z.md:1: em dash or en dash"
verdict "with no arguments, rule breaks after a clean file are found on their own lines" 1 "${status}"

# A tracked binary file is not UTF-8 text, so it fails by design, and the
# tracked files after it are still checked.
mkdir -p "${work}/binary"
git -C "${work}/binary" init --quiet
printf 'Plain text.\n' >"${work}/binary/a.md"
printf '\211PNG\r\n\032\n\000\000\000\rIHDR\000\000\000\001' >"${work}/binary/image.png"
printf 'One idea \342\200\224 another idea.\n' >"${work}/binary/z.md"
git -C "${work}/binary" add a.md image.png z.md
(cd "${work}/binary" && "${script}" >"${work}/out" 2>&1) && status=0 || status="$?"
expect_output "image.png:1: not valid UTF-8" "z.md:1: em dash or en dash"
verdict "with no arguments, a tracked binary file fails and the files after it are checked" 1 "${status}"

# git ends each path with a NUL only, so a tracked name that holds a newline is
# one file, not two missing ones: its rule break prints under its whole name,
# newline included.
mkdir -p "${work}/newline"
git -C "${work}/newline" init --quiet
newline_name=$'two\nlines.md'
printf 'One idea \342\200\224 another idea.\n' >"${work}/newline/${newline_name}"
printf 'One idea \xe2\x80\x94 another idea.\n' >"${work}/newline/z.md"
git -C "${work}/newline" add -- "${newline_name}" z.md
(cd "${work}/newline" && "${script}" >"${work}/out" 2>&1) && status=0 || status="$?"
expect_output "${newline_name}:1: em dash or en dash" "z.md:1: em dash or en dash"
verdict "with no arguments, a tracked name that holds a newline is one file" 1 "${status}"

# A checkout whose folder name ends with a newline, beside a clean checkout in
# the same name without it: the check scans the checkout it runs in.
mkdir -p "${work}/newline-root/repo"
git -C "${work}/newline-root/repo" init --quiet
printf 'Plain text.\n' >"${work}/newline-root/repo/a.md"
git -C "${work}/newline-root/repo" add a.md
newline_root="${work}/newline-root/repo"$'\n'
mkdir -p "${newline_root}"
git -C "${newline_root}" init --quiet
printf 'One idea \342\200\224 another idea.\n' >"${newline_root}/z.md"
git -C "${newline_root}" add z.md
(cd "${newline_root}" && "${script}" >"${work}/out" 2>&1) && status=0 || status="$?"
expect_output "z.md:1: em dash or en dash"
verdict "with no arguments, a checkout whose folder name ends with a newline is the one checked" 1 "${status}"

# A failure of git itself must stop the check. In a clean repository, with a
# stub git first on PATH, git is the only thing that can fail.
mkdir -p "${work}/clean" "${work}/bin"
git -C "${work}/clean" init --quiet
printf 'Plain text.\n' >"${work}/clean/README.md"
git -C "${work}/clean" add README.md
cp "${script%/*}/git-stub.sh" "${work}/bin/git"
chmod +x "${work}/bin/git"
real_git="$(command -v git)"

# The stub prints a usable root before it fails, so the root case below shows
# that the check stops on git's status, not on an empty path.
status=0
STUB_GIT_FAIL=root STUB_GIT_STATUS=42 STUB_GIT_ROOT="${work}/clean" STUB_GIT_REAL="${real_git}" "${work}/bin/git" rev-parse --show-toplevel >"${work}/out" 2>&1 || status="$?"
expect_output "${work}/clean"
verdict "the stub prints the root before a failed root lookup" 42 "${status}"

# The stub answers only its two exact argument lists. Any other list goes to
# the real git, even with a failure set, and answers as the real git does.
status=0
(cd "${work}/clean" && STUB_GIT_FAIL=root STUB_GIT_STATUS=42 STUB_GIT_ROOT=/wrong STUB_GIT_REAL="${real_git}" "${work}/bin/git" rev-parse --show-toplevel --is-inside-work-tree) >"${work}/out" 2>&1 || status="$?"
(cd "${work}/clean" && "${real_git}" rev-parse --show-toplevel --is-inside-work-tree) >"${work}/expected" 2>&1
verdict "the stub passes a longer rev-parse to the real git" 0 "${status}"
status=0
(cd "${work}/clean" && STUB_GIT_FAIL=ls-files STUB_GIT_STATUS=42 STUB_GIT_LIST=wrong.md STUB_GIT_ROOT="${work}/clean" STUB_GIT_REAL="${real_git}" "${work}/bin/git" ls-files -z --cached) >"${work}/out" 2>&1 || status="$?"
(cd "${work}/clean" && "${real_git}" ls-files -z --cached) >"${work}/expected" 2>&1
verdict "the stub passes a longer ls-files to the real git" 0 "${status}"

# Runs the check with no arguments in a repository, with the stub git failing
# as named: a failed root lookup, or a failed listing after it lists the given
# paths (one per line). The stub fails with the given status, which the check
# must keep, so a fixture error that fails some other way cannot pass. Every
# further argument is a whole line of the expected output, both streams
# together.
check_git_failure()
{
  local name="$1"
  local failure="$2"
  local repository="$3"
  local list="$4"
  local expected_status="$5"
  shift 5
  local status=0
  (cd "${repository}" && STUB_GIT_FAIL="${failure}" STUB_GIT_LIST="${list}" STUB_GIT_STATUS="${expected_status}" STUB_GIT_ROOT="${repository}" STUB_GIT_REAL="${real_git}" PATH="${work}/bin:${PATH}" "${script}") >"${work}/out" 2>&1 || status="$?"
  expect_output "$@"
  verdict "${name}" "${expected_status}" "${status}"
}

check_git_failure "a failed root lookup stops the check" root "${work}/clean" '' 42
# A root lookup that succeeds but prints nothing stops the check with no
# finding printed: exit 1, nothing on standard output, and one line on standard
# error. Every file a scan could reach breaks a rule, the README.md at the root
# and the file in the subfolder the check runs from, so a check that reported
# any file before it stopped would print a finding. The test sees output only,
# so it cannot tell a check that read a file and kept quiet from one that read
# none. The two streams are kept apart and labeled, so each is compared whole.
mkdir -p "${work}/empty-root/sub"
git -C "${work}/empty-root" init --quiet
printf 'One idea \342\200\224 another idea.\n' >"${work}/empty-root/README.md"
printf 'One idea \342\200\224 another idea.\n' >"${work}/empty-root/sub/note.md"
git -C "${work}/empty-root" add README.md sub/note.md
status=0
(cd "${work}/empty-root/sub" && STUB_GIT_FAIL=empty-root STUB_GIT_REAL="${real_git}" PATH="${work}/bin:${PATH}" "${script}") >"${work}/stdout" 2>"${work}/stderr" || status="$?"
{
  echo "standard output:"
  cat "${work}/stdout"
  echo "standard error:"
  cat "${work}/stderr"
} >"${work}/out"
expect_output "standard output:" "standard error:" "check-text: git printed no repository root"
verdict "an empty root stops the check with no finding printed" 1 "${status}"
check_git_failure "a failed git ls-files stops the check, even after part of the list" ls-files "${work}/clean" 'README.md' 42
# git lists nothing, then fails: nothing is scanned, though tracked files
# break a rule, and the run exits with git's status.
check_git_failure "a failed git ls-files with no paths scans nothing and keeps git's status" ls-files "${work}/breaks" '' 43
# git lists two of the files that break a rule, then fails: both rule breaks
# are printed, the unlisted ones are not, and the run exits with git's status.
# The list ends with a newline, which the stub must not turn into a path.
check_git_failure "a failed git ls-files wins over rule breaks, and only listed files are scanned" ls-files "${work}/breaks" 'y.md
z.md
' 42 "y.md:1: em dash or en dash" "z.md:1: em dash or en dash"
# A listed path that starts with a digit stays whole after the path before it.
check_git_failure "a listed path that starts with a digit is scanned whole" ls-files "${work}/breaks" 'a.md
1.md' 42 "a.md:1: em dash or en dash" "1.md:1: em dash or en dash"
# While a merge is unresolved git lists a path once per stage: each listed path
# is checked once, in the order first listed.
check_git_failure "a path listed more than once is checked once" ls-files "${work}/breaks" 'y.md
z.md
y.md' 42 "y.md:1: em dash or en dash" "z.md:1: em dash or en dash"

# The check makes no temporary file: with TMPDIR where no file can be made, it
# still scans, passes a clean tree and fails a broken one.
unusable="${work}/no-such-folder/tmp"
(cd "${work}/clean" && TMPDIR="${unusable}" "${script}" >"${work}/out" 2>&1) && status=0 || status="$?"
expect_output
verdict "with TMPDIR unusable, a clean tree passes" 0 "${status}"
(cd "${work}/repo" && TMPDIR="${unusable}" "${script}" >"${work}/out" 2>&1) && status=0 || status="$?"
expect_output "README.md:1: em dash or en dash"
verdict "with TMPDIR unusable, a broken tree still fails" 1 "${status}"
# macOS mktemp ignores an unusable TMPDIR, so also make every mktemp fail.
mkdir -p "${work}/no-mktemp"
printf '#!/bin/sh\nexit 1\n' >"${work}/no-mktemp/mktemp"
chmod +x "${work}/no-mktemp/mktemp"
(cd "${work}/clean" && PATH="${work}/no-mktemp:${PATH}" "${script}" >"${work}/out" 2>&1) && status=0 || status="$?"
expect_output
verdict "with every mktemp failing, a clean tree passes" 0 "${status}"

if [[ "${failures}" -gt 0 ]]
then
  echo "${failures} failed"
  exit 1
fi
echo "all passed"
finished=1
