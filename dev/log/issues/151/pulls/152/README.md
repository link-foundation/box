# [Issue 151](https://github.com/link-foundation/box/issues/151) investigation for [PR 152](https://github.com/link-foundation/box/pull/152)

## Evidence and timeline

The [issue](issue.json) names nine runs. The [draft PR](pr.json), issue comments, sub-issues, PR discussion, inline comments and review snapshots record the initial scope. No additional requests were present. The [branch checks](branch.json) covered only the initial draft. Times below are UTC in December 2026.

[runs/](runs) contains compressed output from `gh run view ID --repo link-foundation/box --log` with 1-based line references, job metadata and check annotations (empty when none). Included are the nine runs, both additional push checks on 743bb5c and four preceding failures. [Artifacts](artifacts.tsv) maps the eight ZIPs to runs with verified sizes and SHA-256 digests. ZIP CRCs and gzip streams passed integrity checks. [Stored analyses](analyses.tsv) shows IDs, categories, time, error, warning, result and rule counts and SHA. Both sets of three CodeQL analyses have empty diagnostics and zero findings.

| Finish | Workflow and log | Finding |
| --- | --- | --- |
| 19 12:26:24 | [Dockerfiles](runs/50487160325.log.gz) | Both checks passed on 0641c77. |
| 19 12:53:45 | [Measure Disk Space](runs/50487160345.log.gz) | All three passed on 0641c77. Two tool diagnostics below. |
| 19 15:30:41 | [Workflows](runs/50505001572.log.gz) | Three passed on 743bb5c including workflow audits. |
| 19 15:30:46 | [Docs](runs/50505001587.log.gz) | Both passed. |
| 19 15:30:54 | [Build and Release Docker Image](runs/50505001760.log.gz) | Preflight failed. Status propagated the failure. |
| 19 15:32:27 | [File sizes](runs/50505001539.log.gz) | Both passed. |
| 19 15:37:28 | [Scripts](runs/50505001566.log.gz) | All eight passed including 109 regression suites at line 1605. |
| 21 13:49:33 | [Security](runs/50814272899.log.gz) | Five passed, as on the [Dec 19 push](runs/50505001581.log.gz). |
| 22 13:36:01 | [Links](runs/51070784280.log.gz) | Both passed. Same summary notice as on the [push](runs/50505001670.log.gz). |

### Why publication stopped

* [Release history](history.tsv) shows a successful Dec 3 push at ec379aea. Docker Hub reported an expired token on [Dec 14](runs/49186131309.log.gz) at 00:36:49 (172), then on Dec 19 at [02:53:00](runs/50434149223.log.gz) (169), [06:30:14](runs/50454629625.log.gz) (169) and [12:26:09](runs/50487160470.log.gz) (170). These observations bound the first observed rejection. The precise expiration date is unknown.
* The merge of PR 148 triggered [run 50505001760](https://github.com/link-foundation/box/actions/runs/50505001760) at 15:28:38. At 15:28:50 GHCR opened an empty upload (HTTP 202, line 170). The probe lacked an unambiguous safe cancellation URL. The log deliberately omits the header, so its exact shape and cancellation remain unverified. The [OCI upload protocol](https://github.com/opencontainers/distribution-spec/blob/main/spec.md#cancel-a-blob-upload) separates write acceptance from cleanup. Use opt-in `BOX_VERBOSE=1` on a trusted check to capture the decision without exposing the signed URL.
* Docker Hub immediately returned HTTP 401 with “personal access token is expired” (171). The two GHCR baseline tags were public (172–173). Remaining permissions were unverified (174). Preflight exited 1 (185). Detection independently chose ec379aea and requested a build (523, 1028). The final gate named preflight at 15:30:51 (1327–1328). Of 15 jobs, one passed, two failed and 12 skipped. The [four failure annotations](runs/50505001760.annotations.tsv) include two process exits. No version, build or publication went ahead.
* [Repository secret metadata](repository-secrets.json) shows a username. The [inherited token](organization-secret.json) was updated Sep 6. [Repository variables](variables.json) show no OIDC selection. The server diagnosis establishes expiry. [Docker](https://docs.docker.com/security/access-tokens/personal-access-tokens/) requires a new token to change expiration. A maintainer with Docker account access must issue a Read & Write token for the configured username and replace the effective Actions secret `DOCKERHUB_TOKEN` through coordinated rotation or a [repository override](https://docs.github.com/en/actions/reference/security/secrets). No replacement was supplied. [Docker OIDC](https://docs.docker.com/security/authentication/oidc-connections/) is an alternative for an organization namespace with a configured connection, requiring an ownership plan for the existing personal namespace.
* Use the [operator guide](../../../../../../docs/RELEASING.md) to check the replacement on main when the new option is available. Rerun **all jobs** for the latest applicable main release push. Verify upload permissions, cleanup, anonymous pull, published tags for all 28 families on both required registries, both platforms and GitHub Release reachability. Live recovery is blocked. PR checks use fixtures and cannot prove that the credential works.

### Measurement diagnostics

At 12:29:32 [OpenSSL rehash](https://docs.openssl.org/3.0/man1/openssl-rehash/) skipped the aggregate CA bundle because each hashed file needs one certificate or CRL (866). Trust hooks completed (867–870). Preserve the bundle. At 12:45:27 Homebrew applied the restrictions available under ABI 8 (2684). Full network isolation needs [Landlock ABI 10](https://docs.kernel.org/userspace-api/landlock.html) on the runner. [Runner images 15467](https://github.com/actions/runner-images/issues/15467) tracks the kernel requirement. Recheck after a hosted image upgrade. Neither diagnostic caused the registry rejection. Both remain visible.

## Requirements and regression coverage

| Request | Cause, implementation and evidence |
| --- | --- |
| Check all failures, errors and warnings on main | Timeline above. Keep the required mirror blocking on a definite rejection. Add a main-only preflight dispatch with independent concurrency, no version or release mutation and an explicit recovery message. See 117-preflight and 117-preflight-gating. |
| Find checks that miss failures | The push filter missed local login, disk and Buildx actions even though change detection treats actions as inputs. Cover all three. Publication interpreted a mistyped mirror policy as optional. Require 0 or 1 as in preflight. See 117-preflight-gating and 117-check-publication. |
| Correct misleading failures and successes | Reading only the first challenge confused missing scope with invalid credentials. Treat authentication as repeatable, trim field padding and reject ambiguous singleton locations. See 117-registry-probe and 125-verbose-secret-redaction. Historical cleanup remains a separate unknown. |
| Verify publication across the codebase | Platform strings alone admitted artifacts, nested indexes, foreign media types and one digest with conflicting labels. Separate JSON documents could supply OS and architecture independently. The shared registry reader now checks document shape and descriptor identity for creation, publication and notes. See 115-manifest-script, 119-platform-coverage, 119-manifest-media-type and 115-release-notes. |
| Compare every file in JS, Rust, Python and PHP, reuse practices and report shared problems | [Full inventories, controls, upstream reports and guidance mapping](templates.md) cover all four in the requested order. |
| Follow the CI/CD guide in one PR | Keep the 17 existing safeguards and additions mapped in the comparison. Include a patch changeset, recovery documentation and automated tests in PR 152. No required sub-issues. |

Replay with `bash experiments/test-issue117-registry-probe.sh` or substitute the suite name in [verification](verification). The five before logs capture failures with the new fixtures on the previous behavior. Fourteen focused suites passed after changes, along with shfmt and ShellCheck on the changed scripts. [The additional workflow audit attempt](verification/local-no-docker.txt) passed its first six checks. The local Docker socket was unavailable for actionlint and zizmor. Use the hosted Workflows checks for both.

## Failure during PR verification

On Dec 25 the [Links run on fd4eec4](https://github.com/link-foundation/box/actions/runs/51855183866) reported one broken link among 478 unique targets. In the [log](pr-checks/51855183866.log.gz), lines 336–338 point to docs/case-studies/issue-78/README.md line 5. The April 6 run 24024582176 returned 404. The archive lookup found no copy (391–400). The final gate propagated that failure (695–698). The [Actions API](pr-checks/24024582176.json) independently returned 404. The exact reason for removal is unknown.

Permanent documentation depended on temporary Actions records. We checked [all 31 Box runs](pr-checks/linked-runs.tsv) cited in the Markdown covered by the link check. The other 30 were still available. Use local transcripts and job summaries for all 31, retaining the original URLs in the inventory. Six runs needed new metadata captures from `gh run view`. The specific GHCR errors remain in the issue 78 transcript. The [new assertion failed](verification/before-115-links-gate.txt) against the original document and [passed](verification/115-links-gate.txt) after correction. The Docker-dependent fragment fixture runs on hosted CI. No URL was added to the ignore list.

Of [30 template run references](templates/linked-runs.tsv) to their own repositories in Markdown outside dev/log, JS run 24395209194 also returned 404. Its local log has a different extension from the inventory. See [JS 389](https://github.com/link-foundation/js-ai-driven-development-pipeline-template/issues/389). The template excludes case studies from lychee. Box continues to check them.
