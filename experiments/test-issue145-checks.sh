#!/usr/bin/env bash
# Exercise the exact concurrency policy the status gate reads from each workflow.
set -euo pipefail
cd "$(dirname "$0")/.."
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
export GITHUB_EVENT_PATH="$work/event.json"
reader=scripts/ci/read-job-cancel-in-progress.sh
count=0
for file in .github/workflows/*.yml; do
  jobs=$(awk '/^  [a-zA-Z0-9_-]+:$/ {job=substr($1,1,length($1)-1)} /group: check-/ {print job}' "$file")
  [ -n "$jobs" ] || continue
  echo "Checking $file"
  export WORKFLOW_FILE="$file" JOB_NAMES="$jobs"
  groups=$(grep 'group: check-' "$file")
  if grep -vF "(github.event_name == 'pull_request' && github.event.action == 'synchronize' && github.ref) || (github.event_name == 'push' && github.sha) || github.run_id" <<<"$groups"; then
    echo "Missing isolated groups in $file"
    exit 1
  fi
  for event in pull_request:synchronize:true pull_request:ready_for_review:false push:push:false workflow_dispatch:workflow_dispatch:false; do
    action=${event#*:}
    printf '{"action":"%s"}\n' "${action%:*}" >"$GITHUB_EVENT_PATH"
    results=$(GITHUB_EVENT_NAME="${event%%:*}" bash "$reader")
    if grep -vF $'\t'"${event##*:}" <<<"$results"; then
      echo "Incorrect cancellation for $event"
      exit 1
    fi
  done
  count=$((count + 1))
done
[ "$count" -ge 8 ]
grep -Fq 'trap-caching: false' .github/workflows/security.yml
grep -Fq 'CODEQL_ACTION_DIFF_INFORMED_QUERIES' .github/workflows/security.yml
echo "Verified cancellation policy in $count workflows and CodeQL configuration"
