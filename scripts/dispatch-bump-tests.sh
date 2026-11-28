#!/bin/bash
# Starts the tests workflow on every open bump pull request whose head commit
# has no tests run yet. GitHub does not start workflows for a pull request that
# a workflow opens with the built-in GITHUB_TOKEN, so the bump workflow runs
# this script after `brew bump` to give each bump pull request its checks.
#
# Needs `gh` and `jq` on PATH and GH_TOKEN with `actions: write`.
# Usage: scripts/dispatch-bump-tests.sh

set -euo pipefail

workflow="${TESTS_WORKFLOW:-tests.yml}"

pull_requests="$(
  gh pr list --state open --app github-actions --limit 100 --json headRefName,headRefOid |
    jq -r '.[] | select(.headRefName | startswith("bump-")) | "\(.headRefName) \(.headRefOid)"'
)"

while IFS=' ' read -r branch sha
do
  [[ -z "${branch}" ]] && continue

  runs="$(gh run list --workflow "${workflow}" --commit "${sha}" --json databaseId | jq 'length')"
  if [[ "${runs}" == "0" ]]
  then
    echo "Starting ${workflow} on ${branch} at ${sha}"
    gh workflow run "${workflow}" --ref "${branch}"
  else
    echo "Skipping ${branch}: ${workflow} already ran on ${sha}"
  fi
done <<<"${pull_requests}"
