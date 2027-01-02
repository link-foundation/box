"""Check conditional jobs after check-pipeline-status.sh validates the prerequisites."""

import json
import os
import sys


def require(condition, name):
    if not condition:
        sys.exit(f"::error title=Missing release evidence::Expected {name}")


def check(needs, event, mode):
    def success(job):
        require(needs.get(job, {}).get("result") == "success", f"{job} to succeed")

    def output(job, key):
        return needs.get(job, {}).get("outputs", {}).get(key)

    manual = event == "workflow_dispatch"
    if manual and mode == "preflight-only":
        return
    if event == "push":
        success("apply-changesets")
    elif manual and mode == "bump-and-release":
        success("version-bump")

    success("detect-changes")
    decision = output("detect-changes", "should-build")
    require(decision == "true" or (not manual and decision == "false"), "a valid should-build decision")
    if event == "pull_request" or (manual and mode == "build-only"):
        require(output("pr-tests", "policy-result") == "success", "pr-tests.policy-result")
        if decision == "true":
            require(output("pr-tests", "build-result") == "success", "pr-tests.build-result")
        return

    success("create-release")
    if decision == "false":
        return

    # Every family runs its summary. Only JS and Essentials can skip both
    # architectures and the manifest together on a selective main push.
    def changed(name):
        flag = output("detect-changes", f"{name}-changed")
        require(flag in ("true", "false"), f"{name}-changed")
        return flag == "true"

    js = manual or any(map(changed, ("js", "common", "version")))
    essentials = js or changed("essentials") or changed("scripts")
    for family, selected in (("js", js), ("essentials", essentials), ("languages", True),
                             ("full", True), ("dind", True)):
        success(family)
        expected = "success" if selected else "skipped"
        for key in ("amd64-result", "arm64-result", "manifest-result"):
            require(output(family, key) == expected, f"{family}.{key} to be {expected}")


if __name__ == "__main__":
    check(json.loads(os.environ["NEEDS_JSON"]), os.environ["GITHUB_EVENT_NAME"], os.environ["RELEASE_MODE"])
    print("Verified the selected release workflow results.")
