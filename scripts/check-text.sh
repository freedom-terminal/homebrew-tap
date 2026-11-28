#!/bin/bash
# Fails when a file holds an em dash, an en dash, an emoji, or an email address
# other than support@freedom-terminal.com, and prints each place it found.
# With no arguments it checks every file git tracks.
#
# Usage: scripts/check-text.sh [file ...]

set -euo pipefail

files=("$@")
if [[ "${#files[@]}" -eq 0 ]]
then
  while IFS= read -r -d '' file
  do
    files+=("${file}")
  done < <(git ls-files -z)
fi

# The character classes cover the em dash (U+2014), the en dash (U+2013), the
# emoji blocks and the symbol and dingbat blocks that hold emoji.
perl -CSD -ne '
  BEGIN { $found = 0 }
  sub report { print "$ARGV:$.: $_[0]\n"; $found = 1 }
  report("em dash or en dash") if /[\x{2013}\x{2014}]/;
  report("emoji") if /[\x{1F000}-\x{1FAFF}\x{2600}-\x{27BF}\x{2B00}-\x{2BFF}\x{FE0F}]/;
  while (/([A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,})/g) {
    report("contact address $1") if $1 ne "support\@freedom-terminal.com";
  }
  close ARGV if eof;
  END { exit $found }
' "${files[@]}"
