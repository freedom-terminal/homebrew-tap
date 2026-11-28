#!/bin/bash
# Starts the tests workflow on each open bump pull request whose head commit
# has no tests run that reached the checks. GitHub holds the pull_request run
# of a pull request that a workflow opened with GITHUB_TOKEN until a person
# approves it, while a workflow_dispatch run starts at once, so the bump
# workflow runs this after `brew bump`.
#
# A run counts when it is requested, queued, waiting, pending or in progress,
# or when it completed with success or failure. A run waiting for approval
# (action_required), or one that was cancelled, skipped or stale, does not.
# Pull requests whose branch is in a fork are skipped. A failure on one pull
# request does not stop the others; the script exits non-zero at the end.
#
# Needs `gh` and `jq` on PATH, GH_REPO set to owner/repo, and GH_TOKEN with
# `actions: write` and `pull-requests: read`.
# Usage: scripts/dispatch-bump-tests.sh

set -euo pipefail

workflow="${TESTS_WORKFLOW:-tests.yml}"
repo="${GH_REPO:?GH_REPO must name the repository, for example freedom-terminal/homebrew-tap}"

# Every page of open pull requests that the bump workflow opened on a bump
# branch: number, branch, head commit, and whether the branch is in a fork.
pull_requests="$(
  gh api --paginate "repos/${repo}/pulls?state=open&per_page=100" |
    jq -r '.[]
      | select(.user.login == "github-actions[bot]" and (.head.ref | startswith("bump-")))
      | "\(.number) \(.head.ref) \(.head.sha) \(.head.repo.full_name != .base.repo.full_name)"'
)"

counted='[.[] | select(
  (.status | IN("requested", "queued", "waiting", "pending", "in_progress"))
  or (.status == "completed" and (.conclusion | IN("success", "failure")))
)] | length'

failures=0
while IFS=' ' read -r number branch sha fork
do
  [[ -z "${number}" ]] && continue

  if [[ "${fork}" == "true" ]]
  then
    echo "Skipping #${number} (${branch}): its branch is in a fork"
    continue
  fi

  if ! runs="$(gh run list --workflow "${workflow}" --commit "${sha}" --limit 100 --json status,conclusion | jq "${counted}")"
  then
    echo "Could not list ${workflow} runs for #${number} (${branch}) at ${sha}" >&2
    failures=$((failures + 1))
    continue
  fi

  if [[ "${runs}" != "0" ]]
  then
    echo "Skipping #${number} (${branch}): ${workflow} already reached the checks on ${sha}"
    continue
  fi

  echo "Starting ${workflow} on #${number} (${branch}) at ${sha}"
  if ! gh workflow run "${workflow}" --ref "${branch}"
  then
    echo "Could not start ${workflow} on #${number} (${branch})" >&2
    failures=$((failures + 1))
    continue
  fi

  # A dispatch names a branch, not a commit, so report a branch that moved.
  head="$(gh api "repos/${repo}/pulls/${number}" | jq -r '.head.sha')" || head="unknown"
  if [[ "${head}" != "${sha}" ]]
  then
    echo "::warning::#${number} (${branch}) moved from ${sha} to ${head} while ${workflow} started; that run tests ${head}"
  fi
done <<<"${pull_requests}"

if [[ "${failures}" -gt 0 ]]
then
  echo "${failures} bump pull request(s) could not be checked or started" >&2
  exit 1
fi
