#!/usr/bin/env bash
# A fork PR and a branch on origin can have the same name but different heads.
set -euo pipefail
cd "$(dirname "$0")/.."
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
export GIT_REMOTE="$work/origin"
git init -q -b main "$GIT_REMOTE"
git -C "$GIT_REMOTE" -c user.name=fixture -c user.email=fixture@example.org commit --allow-empty -qm old
old=$(git -C "$GIT_REMOTE" rev-parse HEAD)
git -C "$GIT_REMOTE" -c user.name=fixture -c user.email=fixture@example.org commit --allow-empty -qm new
new=$(git -C "$GIT_REMOTE" rev-parse HEAD)
git -C "$GIT_REMOTE" update-ref refs/pull/42/head "$old"
export WORKFLOW_FILE="$work/fixture.yml"
cat >"$WORKFLOW_FILE" <<'YAML'
name: CI
on: pull_request
jobs:
  build:
    concurrency:
      group: pr
      cancel-in-progress: true
    runs-on: ubuntu-latest
    steps:
      - run: 'true'
YAML
export NEEDS_JSON='{"build":{"result":"cancelled"}}' RUN_SHA="$old"
export GITHUB_EVENT_NAME=pull_request GITHUB_REF=refs/pull/42/merge BRANCH_NAME=main
unset BRANCH_HEAD_SHA
gate=scripts/ci/check-pipeline-status.sh
if bash "$gate"; then
  echo "FAIL: a different main on origin excused a current fork cancellation"
  exit 1
fi
git -C "$GIT_REMOTE" update-ref refs/pull/42/head "$new"
git -C "$GIT_REMOTE" branch -f topic "$old"
BRANCH_NAME=topic bash "$gate"
echo 'PASS: only movement of the PR head explains a cancellation'
