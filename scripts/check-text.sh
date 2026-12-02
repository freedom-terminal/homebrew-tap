#!/bin/bash
# Fails when a file holds an em dash, an en dash, an emoji, or an email address
# other than support@freedom-terminal.com, and prints each place it found. A
# file that is missing or cannot be read also fails. With no arguments it
# checks every file git tracks, from the repository root, whatever the
# current folder; a path git lists more than once, as it does while a merge
# is unresolved, is checked once.
#
# The check reads UTF-8 text only. A file whose bytes are not valid UTF-8
# (RFC 3629) fails with one line, "<file>:<line>: not valid UTF-8", at its
# first bad line, after any findings on the lines before it, and the check goes
# on with the next file. That covers most binary files; a binary file whose
# bytes happen to be valid UTF-8 passes.
#
# The symbol rule is stricter than the Unicode emoji properties on purpose:
# every character in the symbol and dingbat blocks fails too, the check mark
# included, and so does the combining enclosing keycap, with or without the
# emoji variation selector before it.
#
# An address is a local part, "@" and a domain. The local part takes letters,
# digits, dots and the RFC 5322 atext characters ! # $ % & + - ^ _ ~, so a
# mailbox that only ends in the support address, such as one with "!" before
# it, is another address. The other atext characters, ' * / = ? ` { | }, are
# read as separators, as ":", "(" and "<" are, because quotes, code spans,
# emphasis, paths, URLs, key=value text, templates and tables put them right
# before an address: a support address written after one is still the support
# address. A quoted local part, such as "help desk" in quotes, is out of scope
# by decision. The domain takes letters, marks and digits of any script, so an
# internationalized domain is an address too, before a top-level domain in
# ASCII letters; text in a script without spaces, right before or after the
# support address, does not join it.
#
# The rule against naming AI tools is a review step, not part of this check,
# because the check would have to list those names in the repository.
#
# Usage: scripts/check-text.sh [file ...]

set -euo pipefail

# Checks the named files and returns 1 when one breaks a rule or cannot be read.
#
# Perl opens each name with the three-argument open, so a name is always that
# file, never a command, a mode or the standard input, whatever its first or
# last character. A name that is not a regular file, or that does not open, is
# reported in the same pass, so no file is skipped. File names follow `--`, so
# none is read as an option.
#
# Each file is read whole, as bytes, with read, whose documented result is
# undef when a read fails after the open; that file is then reported as
# unreadable too. A line read with <$fh> gives no such result: measured on
# Perl 5.34, a failed read ends the loop as the end of the file does, after
# which close succeeds and eof is true, and only $! still holds the error.
#
# Each line is decoded with utf8::decode and refused if it holds an encoded
# surrogate or a code point past U+10FFFF, so exactly RFC 3629 UTF-8 passes.
# -C0 keeps a PERL_UNICODE setting from changing how files are read or how
# names print, so a name prints as its own bytes.
#
# Version notes, checked on Perl 5.34 (Unicode 13), the macOS system Perl:
# utf8::decode refuses overlong forms and cut-off sequences there, which older
# Perl versions were not checked for. \p{Emoji_Presentation} needs a Perl whose
# Unicode data has the emoji properties; Perl stops with an error on a property
# it does not know (5.34 does so before it reads any file), which fails the
# check.
#
# The em dash is U+2014 and the en dash U+2013. Emoji are the characters that
# display as emoji by default, the emoji variation selector, the combining
# enclosing keycap U+20E3, and the emoji, symbol and dingbat blocks. In the
# address pattern \$ is "$", so no Perl variable is read, and an address is
# encoded back to UTF-8 before it prints. A name named twice is checked once.
check_files()
{
  if [[ "$#" -eq 0 ]]
  then
    return 0
  fi
  perl -C0 -e '
    $found = 0;
    sub report { print "$name:$line: $_[0]\n"; $found = 1 }
    for $name (@ARGV) {
      next if $seen{$name}++;
      my $fh;
      my $text = "";
      my $got;
      unless (-f $name && open($fh, "<:raw", $name)) {
        print "$name: cannot read this file\n";
        $found = 1;
        next;
      }
      while ($got = read($fh, $text, 65536, length $text)) {
      }
      unless (defined $got && close($fh)) {
        print "$name: cannot read this file\n";
        $found = 1;
        next;
      }
      $line = 0;
      for (split /^/, $text) {
        $line++;
        unless (utf8::decode($_) && !/[\x{D800}-\x{DFFF}]|[^\x{0}-\x{10FFFF}]/) {
          report("not valid UTF-8");
          last;
        }
        report("em dash or en dash") if /[\x{2013}\x{2014}]/;
        report("emoji") if /\p{Emoji_Presentation}|[\x{FE0F}\x{20E3}\x{1F000}-\x{1FAFF}\x{2600}-\x{27BF}\x{2B00}-\x{2BFF}]/;
        while (/([A-Za-z0-9!#\$%&+^_~.-]+@[\p{L}\p{M}\p{N}.-]+\.[A-Za-z]{2,})/g) {
          my $address = $1;
          next if $address eq "support\@freedom-terminal.com";
          utf8::encode($address);
          report("contact address $address");
        }
      }
    }
    exit $found;
  ' -- "$@" || return 1
}

if [[ "$#" -gt 0 ]]
then
  check_files "$@"
  exit 0
fi

# A folder name can end with a newline, which a command substitution would
# strip along with the newline git ends the path with. The x after git's
# output keeps every newline; then the x and git's one newline go. A git
# failure still stops the script with git's status.
root="$(git rev-parse --show-toplevel && echo x)"
root="${root%x}"
root="${root%$'\n'}"
cd "${root}"

# The tracked files go straight from git into the check, with no temporary
# file. The run fails when git ls-files fails, even after it printed part of
# the list. A failed listing means the scan was incomplete, so git's own
# status wins over a rule break; the rule breaks found are still printed.
# Without a git failure, a rule break exits 1.
set +e
git ls-files -z | {
  files=()
  while IFS= read -r -d '' file
  do
    files+=("${file}")
  done
  check_files ${files[@]+"${files[@]}"}
}
statuses=("${PIPESTATUS[@]}")
set -e
if [[ "${statuses[0]}" -ne 0 ]]
then
  exit "${statuses[0]}"
fi
exit "${statuses[1]}"
