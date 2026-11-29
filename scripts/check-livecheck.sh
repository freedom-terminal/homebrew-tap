#!/bin/bash
# Fails when `brew livecheck --cask --json` gave no latest version for a cask,
# and names each such cask with Homebrew's message. A feed that yields no
# version, for example a maintenance page, makes `brew bump` and even
# `brew livecheck --json` exit 0, so the bump job runs this to fail loudly.
#
# Usage: brew livecheck --cask --json --tap=<user>/<tap> | scripts/check-livecheck.sh
#        scripts/check-livecheck.sh <file>

set -euo pipefail

json="$(cat "${1:-/dev/stdin}")"
if [[ -z "${json}" ]]
then
  echo "check-livecheck: brew livecheck printed nothing" >&2
  exit 1
fi

filter='if type != "array" then "brew livecheck did not print a list of results"
  else if length == 0 then "brew livecheck checked no casks"
  else .[] | select((.version.latest // "") == "")
    | "\(.cask // .formula // "unknown"): \((.messages // [.status // "no latest version"]) | join("; "))"
  end end'

if ! problems="$(jq -r "${filter}" <<<"${json}" 2>/dev/null)"
then
  echo "check-livecheck: brew livecheck printed output that is not JSON" >&2
  exit 1
fi

if [[ -n "${problems}" ]]
then
  echo "check-livecheck: no latest version for:" >&2
  echo "${problems}" >&2
  exit 1
fi
echo "check-livecheck: every cask has a latest version"
