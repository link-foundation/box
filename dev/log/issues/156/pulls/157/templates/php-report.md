At 648c1083fae78fb7ea4eb5eb2b3975d8e639ea1d, the five workflows using scripts/check-pipeline-status.sh pass github.head_ref as BRANCH_REF. The gate queries refs/heads/$BRANCH_REF on the base repository. On a fork PR named main this can silently excuse a current cancellation when the base main has a different SHA. Conversely a missing base branch prevents recognizing a real supersession.

### Offline reproduction

Run from the PHP template root with Git, Bash and PHP. This simulates a fork still at the tested commit while main has advanced.

```bash
d=$(mktemp -d)
git init -q -b main "$d"
git -C "$d" -c user.name=test -c user.email=test@example.org commit --allow-empty -qm old
export RUN_SHA=$(git -C "$d" rev-parse HEAD)
git -C "$d" update-ref refs/pull/42/head "$RUN_SHA"
git -C "$d" -c user.name=test -c user.email=test@example.org commit --allow-empty -qm new
cat >"$d/fixture.yml" <<'YAML'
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
export WORKFLOW_FILE="$d/fixture.yml" GIT_REMOTE="$d" BRANCH_REF=main
export GITHUB_EVENT_NAME=pull_request GITHUB_REF=refs/pull/42/merge
export NEEDS_JSON='{"build":{"result":"cancelled"}}'
bash scripts/check-pipeline-status.sh
```

I observed exit 0 and a supersession warning. Expected exit 1. Moving refs/pull/42/head to the new commit should allow supersession for this fixture.

### Workaround and proposed change

Pass BRANCH_HEAD_SHA from a verified lookup of refs/pull/42/head. In the shared script derive refs/pull/N/head from the numeric PR merge ref, or pass HEAD_REF as in the Rust template. Match the exact remote ref, keep the branch lookup for pushes and fail closed on a missing PR ref. Test both directions with a same-name branch on the base repo. See [Box PR 157](https://github.com/link-foundation/box/pull/157) for the related investigation.
