#!/bin/bash
# Fails when a file holds an em dash, an en dash, an emoji, or an email address
# other than support@freedom-terminal.com, and prints each place it found. A
# file that is missing or cannot be read also fails. With no arguments it
# checks every file git tracks, from the repository root, whatever the
# current folder.
#
# The symbol rule is stricter than the Unicode emoji properties on purpose:
# every character in the symbol and dingbat blocks fails too, the check mark
# included.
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
# none is read as an option, and -CSD reads every file as UTF-8. This needs
# Perl 5.8.1 or later, for -C; the macOS system Perl has been newer since 2007
# and is 5.34 on current macOS.
#
# The em dash is U+2014 and the en dash U+2013. Emoji are the characters that
# display as emoji by default, the emoji variation selector, and the emoji,
# symbol and dingbat blocks.
check_files()
{
  if [[ "$#" -eq 0 ]]
  then
    return 0
  fi
  perl -CSD -e '
    $found = 0;
    sub report { print "$name:$.: $_[0]\n"; $found = 1 }
    for $name (@ARGV) {
      my $fh;
      unless (-f $name && open($fh, "<", $name)) {
        print "$name: cannot read this file\n";
        $found = 1;
        next;
      }
      while (<$fh>) {
        report("em dash or en dash") if /[\x{2013}\x{2014}]/;
        report("emoji") if /\p{Emoji_Presentation}|[\x{FE0F}\x{1F000}-\x{1FAFF}\x{2600}-\x{27BF}\x{2B00}-\x{2BFF}]/;
        while (/([A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,})/g) {
          report("contact address $1") if $1 ne "support\@freedom-terminal.com";
        }
      }
      close $fh;
    }
    exit $found;
  ' -- "$@" || return 1
}

if [[ "$#" -gt 0 ]]
then
  check_files "$@"
  exit 0
fi

root="$(git rev-parse --show-toplevel)"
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
