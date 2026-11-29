#!/bin/bash
# Starts the tests workflow on each open bump pull request whose head commit
# has no tests run that reached the checks. GitHub holds the pull_request run
# of a pull request that a workflow opened with GITHUB_TOKEN until a person
# approves it, while a workflow_dispatch run starts at once, so the bump
# workflow runs this after `brew bump`.
#
# A run counts when it is requested, queued, waiting, pending or in progress,
# or when it completed with success or failure. A completed failure counts on
# purpose: it is a red check the reviewer sees and can rerun, even when it
# failed before the audit. A run waiting for approval (action_required), or
# one that was cancelled, skipped or stale, does not count.
#
# Pull requests whose branch is in a fork are skipped. A failure on one pull
# request does not stop the others; the script exits non-zero at the end.
#
# A dispatch names a branch, because workflow_dispatch takes only a branch or
# tag. If the branch moves while the run starts, the run tests the new head;
# the script re-reads the head after the dispatch and warns when it moved.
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

# Counts, over every page of runs, the runs that reached or will reach the checks.
counted='[.[].workflow_runs[] | select(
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

  if ! runs="$(gh api --paginate "repos/${repo}/actions/workflows/${workflow}/runs?head_sha=${sha}&per_page=100" | jq -s "${counted}")"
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

  if ! head="$(gh api "repos/${repo}/pulls/${number}" | jq -er '.head.sha')"
  then
    echo "Could not re-read the head of #${number} (${branch}) after starting ${workflow}" >&2
    failures=$((failures + 1))
    continue
  fi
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
