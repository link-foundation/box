# CI investigation for [issue 156](https://github.com/link-foundation/box/issues/156) and [PR 157](https://github.com/link-foundation/box/pull/157)

## Findings and scope

One of the nine cited workflows failed. Docker Hub rejected an expired personal access token. This prevented a release before any image push. The runner then spent time on change detection and reported seven more missing jobs that could never have run. Another workflow finished successfully but used 1,987 of its 2,400 seconds, including two OCaml compiler builds for a single switch. The template comparison exposed a separate way to misdiagnose a cancellation on a fork. The [issue and context](issue.json) identify db145d7 as the tested merge and 2a7f609 as the subsequent data commit. They are different revisions.

| Request | Change or decision | Verification |
| --- | --- | --- |
| Check all nine main runs for failures, warnings and misleading results | Inspect jobs, annotations, combined logs, artifacts and stored analyses. Separate registry state, scheduling, runner output and expected negative fixtures. | [Main run index](main.json), [42 checks](checks.tsv), [artifacts](artifacts.tsv), [stored CodeQL results](analyses.tsv), timeline below |
| Remove false positives | Stop detection after failed preflight or version writing. Check unconditional failures before dependent outputs. Require measurement only after validation succeeds. Preserve the actual preflight failure. | [Old gate](verification/before-release.txt), [release scenarios](verification/156-release-results.txt), [preflight gating](verification/117-preflight-gating.txt), [measurement validation](verification/135-measure-workflow.txt) |
| Prevent false negatives | Require event-specific writer, decision, PR checks and release outputs. Compare the tested SHA with the PR head on origin. Preserve the per-job cancellation rule. | [Fork before](verification/before-fork.txt) and [after](verification/fork.txt), [shared gate](verification/121-pipeline-status-gate.txt), [overruns](verification/123-overrun-not-supersede.txt) |
| Address the execution budget warning in every install path | Solve OCaml and Rocq once on a new switch and bound Perl build parallelism. Leave the warning and hard limit active. | [Before](verification/before-builds.txt), [installer fixtures](verification/156-builds.txt), [real opam switch](verification/opam.txt), hosted run below |
| Fix the publication error where possible and preserve a clear operator failure | Keep required registry probes before writes. PRs use fixtures. Live recovery needs Docker Hub account access. | [40 credential checks](verification/117-preflight.txt), [release log](runs/53197718732.log.gz), rotation steps below |
| Review all files in all four templates and apply the guide | Verify 1,995 blobs, map counterparts, inspect all workflow, action and script paths and compare all 17 principles. Report shared issues upstream. | [Inventories, decisions and reproductions](templates.md), [PHP report](https://github.com/link-foundation/php-ai-driven-development-pipeline-template/issues/97) |
| Keep the investigation, implementation, release preparation and regression tests in one PR | Add one patch changeset and offline regression suites to the existing Scripts discovery path. Preserve the automatic VERSION writer. | [Initial PR](pr-initial.json), [issue comments](issues-156-comments.json), [sub-issues](issues-156-sub_issues.json), [PR discussion](issues-157-comments.json), [inline comments](pulls-157-comments.json), [reviews](pulls-157-reviews.json) |

## Timeline in UTC

Line numbers below refer to the decompressed, job-prefixed logs in [runs](runs). Use the timestamps within each job for event order. GitHub groups logs by job. Each run also has a JSON file with step times and conclusions.

| Time | Event and evidence |
| --- | --- |
| 2027-01-01 20:49:59 | The merge of PR 155, db145d75a56b6bab0050472d6c18a78814a84cec, started nine workflows. |
| 20:52:46 | [Release 53197718732](https://github.com/link-foundation/box/actions/runs/53197718732) lines 170–174 and 185 show a GHCR upload session accepted with 202, a Docker Hub 401 explicitly naming token expiry, two public GHCR latest tags, an early stop and exit 1. Remaining package permissions were untested. |
| 20:53:25–20:54:27 | [Dockerfiles](runs/53197718544.json), [Docs](runs/53197718521.json), [File sizes](runs/53197718585.json), [Links](runs/53197718530.json) and [Workflows](runs/53197718611.json) passed. Links lines 292 and 296 report zero timeouts and errors. The notice links to its summary. |
| 20:53:50–20:55:14 | The version writer was skipped. Detection still ran and chose to build, lines 1411, 1644–1665. The terminal gate named seven skips and preflight, lines 1712–1716. Only preflight failed independently. |
| 20:56:09 | [Measurement 53197718581](https://github.com/link-foundation/box/actions/runs/53197718581) lines 891–895 show OpenSSL skipping a combined CA bundle and the trust update completing. |
| 20:57:41 | [Security](runs/53197718537.json) passed secretlint and three CodeQL languages. The word DEPRECATED at lines 843–844, 3013–3014 and 4654–4655 describes extractor options in schema output. Stored analyses have zero results and empty error and warning fields. |
| 21:02:45–21:06:48 | Measurement lines 2566–2581 show the implicit default switch installing OCaml 5.5.2. In parallel [Scripts](runs/53197718524.json) completed at 21:03:27. Its lines 1395–1400 show 115 passing suites, nine skips, zero failures and 341 seconds. |
| 21:07:01–21:18:07 | Measurement lines 2615–2618 show the solver downgrading OCaml, its base compiler and compiler to 5.4.1. Line 2641 records the replacement compiler. Line 2653 records rocq-stdlib 9.2.0. |
| 21:18:33 | Homebrew reported Landlock ABI 8 and used supported restrictions at line 2853. |
| 21:19:43–21:23:37 | Perl fetch through install took 234 seconds, lines 3179–3188. The 70% warning fired at 21:23:35, two seconds before installation completed. |
| 21:24:15–21:28:42 | Ruby already used four jobs, lines 3218–3220. Measurement exited 0 in 1,987 seconds, line 3278. The [artifact](runs/18426302650.zip) is complete with 27 components and 13,166 MB. Ruby dependencies added zero bytes because they were present. The runtime itself added 174.66 MB. |
| 21:28:43–21:29:03 | The measurement writer committed 2a7f609 and the workflow finished successfully. The data update did not rerun the release. |
| 2027-01-02 01:37:22–08:32:05 | Issue 156 opened, the prepared branch began at a1ef837, and draft PR 157 opened. The initial [runs](initial-runs.json) tested the placeholder. |
| 08:38:35–08:46:59 | Installer commit 47d555b triggered the [branch measurement](https://github.com/link-foundation/box/actions/runs/53273357158). The fork change 0b3a142 and release change 7e63e50 followed. [Earlier Scripts](https://github.com/link-foundation/box/actions/runs/53273360648) lines 1234 and 2262 show cancellation after the new push and the gate matching its concurrency policy. Ready for review selected the full image matrix. |

## Root causes, alternatives and reproduction

### Publication and the terminal gate

The [repository secret names](secrets.tsv) include the username. The [inherited secret metadata](org.tsv) lists DOCKERHUB_TOKEN updated on 2026-09-06. The [repository variable query](variables.tsv) returned no matching overrides. The decisive evidence is the registry response, independent of the secret age. Retry, longer job timeouts and wider push scopes on an already expired token cannot authenticate it. GHCR access does not establish Docker Hub readiness. The GHCR probe also declined cleanup because no safe cancellation URL was available. The log does not identify which Location validation failed. Keep the same-origin check and use BOX_VERBOSE=1 for a sanitized rejection reason on a trusted preflight.

The [Docker token documentation](https://docs.docker.com/security/access-tokens/personal-access-tokens/) requires a new token to change expiration. Follow [Box recovery](../../../../../../docs/RELEASING.md) with the account owner.

1. Replace the effective token with a Read & Write PAT for DOCKERHUB_USERNAME, coordinating the shared secret or using a Box repository override. The repository already supports OIDC when the Docker organization provisions a connection.
2. Run `gh workflow run release.yml --repo link-foundation/box --ref main -f release_mode=preflight-only`. Confirm both required registries for all 28 families and inspect the public tags.
3. Rerun all jobs of the applicable current main push after credentials work. A release-only dispatch bypasses pending changesets. Verify both architectures, manifests and anonymous readback. Schedule future rotation or migrate to the existing short-lived login path.

**Blocked** — no replacement credential or provisioned OIDC connection was supplied. The maintainer must restore access. Keep Docker Hub required, keep secrets out of PR jobs and let main fail explicitly until the probe succeeds. No live release, remaining package permission check or token change is claimed.

Reproduce without secrets by running `bash experiments/test-issue117-preflight.sh` and `bash experiments/test-issue156-release-results.sh`. To replay the original gate, copy the new test into a checkout of 2a7f609. Detection accepted two skipped writers even after failed preflight. The final list then required their dependents. Simply removing those requirements would allow a skipped release to pass. The updated workflow gates detection on the appropriate prerequisite, runs the shared checker first and validates the selected results in scripts/ci/check-release-results.py. A push with no selected images still requires source release handling. A manual preflight stops at preflight. Build-only and PR paths use no publishing credentials.

The fifteen architecture and manifest rollups across five families already existed. A reusable workflow with a successful summary could hide skipped work. The replay mutates every rollup, exercises selective base skips, and requires the policy step even on drafts. Explicit step outputs avoid the [actionlint 343](https://github.com/rhysd/actionlint/issues/343) diagnostic for the [GitHub jobs context](https://docs.github.com/en/actions/reference/workflows-and-actions/contexts). See [initial lint output](verification/actionlint-before.txt) and [clean lint](verification/actionlint.txt). The aggregate still checks every PR tier.

### Fork cancellation

Run `bash experiments/test-issue156-fork.sh` against the old and new shared gate. A contributor can call a fork branch main while origin/main points elsewhere. The old lookup treated that unrelated SHA as proof of a newer run. A missing base branch could also obscure an actual newer commit. Resolve refs/pull/N/head from the numeric merge ref and require an exact remote match. Preserve push branch lookup, known-head input and per-job checks. Missing evidence cannot excuse a timeout. This is an offline reproduction of a potential false verdict. The original release had no cancellation.

### Measurement and other warnings

Run `bash experiments/test-issue156-builds.sh` and, with opam installed, `bash experiments/issue-156/opam.sh`. The latter creates an empty local repository and exercises a real switch without compiling a toolchain. [opam init](https://opam.ocaml.org/doc/man/opam-init.html) supports bare initialization and [opam switch](https://opam.ocaml.org/doc/man/opam-switch.html) supports an empty switch. Existing default switches remain usable. Asking the solver for the prover first avoids a discarded compiler without pinning a stale OCaml version or assuming a system compiler. The [perlbrew installer](https://github.com/gugod/App-perlbrew/blob/develop/perlbrew) supports parallel builds. Use four jobs on the standalone measurement runner and two in the server and image installers. This bounds load when other builds share resources. Keep the existing 1,680-second alert and 2,400-second budget to detect future regressions.

[OpenSSL rehash](https://docs.openssl.org/master/man1/openssl-rehash/) expects one certificate or CRL per hashed file. The aggregate CA bundle is retained for bundle consumers. Removing or splitting the distribution-managed file would interfere with trust configuration. The successful update and subsequent downloads show no failed certificate operation here. The [hosted runner report](https://github.com/actions/runner-images/issues/15467) already supplies an ABI test, reproducer and remediation. Keep available Homebrew restrictions and its warning visible. Full network restriction needs a runner kernel exposing Landlock ABI 10 or later. Changing userspace packages cannot provide that kernel feature. Neither line caused the release failure.

## Verification on the pull request

- [Scripts 53273863235](https://github.com/link-foundation/box/actions/runs/53273863235) on 7e63e50 ran all three new suites at lines 1015–1017. Lines 1031–1036 report 118 passes and zero failures in 364 seconds. The [experiment logs](pr-checks/18456147800.zip) include all three fixtures.
- The [draft release workflow](https://github.com/link-foundation/box/actions/runs/53273863285) verified the new policy output without selecting the image matrix. [Security](https://github.com/link-foundation/box/actions/runs/53273863173) passed on the same commit. The downloaded SARIF files for main, the initial PR and both code pushes contain zero results across all three languages.

## Archive conventions

- [Main logs](runs) and [initial PR logs](initial) use GitHub CLI combined output with run IDs. [PR checks](pr-checks) also include combined job logs from Actions ZIP archives, omitting the redundant per-step copies. JSON and TSV metadata identify the corresponding checks, commits and artifacts. The analyses table uses a dash for an empty diagnostic. The ZIP files retain the original GitHub artifacts. No secret value was requested.
- To inspect the failure, run `gzip -dc runs/53197718732.log.gz | sed -n '170,185p;1712,1716p'` in this directory. Restore any original combined log with `gh run view RUN_ID --repo link-foundation/box --log`. Before and after fixtures are in [verification](verification). Failed reproductions and the superseded Scripts run are evidence of the original behavior and run history.
