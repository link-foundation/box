# CI investigation for [issue 145](https://github.com/link-foundation/box/issues/145) and [PR 146](https://github.com/link-foundation/box/pull/146)

**Publication is blocked by an expired Docker Hub credential.** The nine listed runs have one failing workflow and one underlying rejection. Correcting a CI verdict cannot renew a credential. The repository changes address independent defects reproduced while checking how reliably green and red results describe the work.

## Scope and evidence

[Issue text](issue.txt), [initial PR](pr.txt), the comments, reviews and sub-issue JSON files record intake. There were no additional requirements there. The table covers all nine links, including the older Workflows run. Each row has a run JSON, jobs TSV (ID, name, conclusion, start, end, failed step), annotations and compressed log under [runs](runs). Line references count the decompressed lines starting from one. For example, run `gzip -dc runs/50454629625.log.gz | sed -n '162,182p'` here.

| Workflow and log | Result and supporting evidence on December 19, 2026 (UTC) |
| --- | --- |
| [Workflows](runs/50434149083.log.gz) | fc46ef5, 02:51:49–02:57:01. Both workflow linters and status passed. |
| [Release](runs/50454629625.log.gz) | 1dad5ee, 06:30:03–06:30:46. Preflight and terminal gate failed. See sequence below. |
| [Docs](runs/50454629510.log.gz) | Same push, finished 06:30:25. Required documentation passed. |
| [File sizes](runs/50454629489.log.gz) | 06:30:26. Existing files passed. Boundary and partial-discovery gaps reproduced separately. |
| [Dockerfiles](runs/50454629615.log.gz) | 06:30:34. Hadolint and status passed. |
| [Links](runs/50454629424.log.gz) | 06:30:41. Report notice only. Line 350 records 36 passing fixture checks. |
| [Security](runs/50454629475.log.gz) | 06:31:39. Secretlint and three clean CodeQL reports at lines 1762, 3846 and 5595. |
| [Scripts](runs/50454629668.log.gz) | 06:36:00. All 106 suites passed at line 1839. Negative test messages are expected assertions. |
| [Disk measurement](runs/50454629385.log.gz) | 06:55:40. Two tool warnings, then successful validation and README update a89a061 (13210.0 MB). |

Across the nine runs, 28 jobs passed, 12 were skipped, two failed. The only annotations were four errors from the release and a Links report notice. Budget thresholds printed at startup, schema fields marked deprecated and simulated failures in tests are distinct from emitted diagnostics. [Artifact metadata](artifacts.tsv) identifies the original experiment and measurement ZIPs by ID, size and verified SHA-256. [Branch intake](branch.json) and [first implementation checks](first-checks.tsv) identify the other PR logs. The latter ran at 7e18b11 before the additional file-size and malformed-input fixes. See the [current checks](https://github.com/link-foundation/box/pull/146/checks) for the final revision.

## Release sequence and recovery

1. [Release history](push-history.tsv) places the last successful main push at ec379aea on December 3. The [December 14 run](runs/49186131309.log.gz) line 172 and [December 19 earlier run](runs/50434149223.log.gz) line 169 already show the expiry. The older log is the archived copy from issue 142. This predates the package mirror changes in PR 144.
2. At 06:30:03 merging PR 144 started eight workflows. The long merge title in the issue is the release run name. Lines 162–163 of 50454629625 show no OIDC connection and a required Docker Hub target. At 06:30:14 GHCR accepted a write session (202, line 168), Docker Hub rejected the token exchange (401, explicitly expired, line 169), and both GHCR base tags were public (170–171).
3. Preflight exited 1 (182). Detection compared 171a06e with HEAD (498) and selected builds (536). The release correctly skipped version writes and publishers. Lines 831–834 propagate the preflight failure. No image build failed in this run.
4. A maintainer with access to the Docker Hub account must create a new **Read & Write** PAT for the configured username, replace the Actions secret `DOCKERHUB_TOKEN` and rerun **all jobs** on the latest applicable main push. Check the per-package summary and both architectures on the published tags. [Docker documents token replacement](https://docs.docker.com/security/for-developers/access-tokens/) because expiry cannot be edited. The [release guide](../../../../../../docs/RELEASING.md) also covers organization trusted publishing where supported. No credential was supplied or changed, no mirror requirement relaxed, no version published. Live recovery remains unverified.

## Warnings and cleanup

* Line 865 in 50454629385 comes from Ubuntu updating ca-certificates. [OpenSSL rehash](https://docs.openssl.org/3.0/man1/openssl-rehash/) expects a single certificate or CRL per indexed file. The combined ca-certificates.crt contains many. Lines 866–869 show successful trust store updates. Keep the aggregate bundle and the individual certificates. Removing the bundle or filtering stderr would impair clients or hide genuine failures.
* At line 2711 during Homebrew PHP installation, the hosted kernel supports Landlock ABI 8. [Kernel documentation](https://docs.kernel.org/userspace-api/landlock.html) places UDP controls at ABI 10. Homebrew applied the available restrictions. Full denial requires a runner with ABI 10 or later. Changing a container package cannot upgrade the host kernel. Keep the sandbox enabled and recheck this message on a newer runner. Neither of these external messages has been suppressed or claimed eliminated.
* GHCR reported no safe cleanup URL at line 168. The historical log lacks the Location and cannot distinguish an absent header, a different origin and a rejected session ID. [OCI upload sessions](https://github.com/opencontainers/distribution-spec/blob/main/spec.md#post-then-put) allow relative locations. [HTTP Location](https://www.rfc-editor.org/rfc/rfc9110.html#section-10.2.2) resolves them against the request URI. Box now handles relative and dotted session IDs and preserves signed queries within the original repository. It keeps the 202 verdict separate from DELETE status. Foreign or unsafe destinations are skipped. The default-off repository variable `BOX_VERBOSE=1` adds method, status and skip reason without printing credentials or upload URLs. [Regclient](https://github.com/regclient/regclient/blob/main/scheme/reg/blob.go) also handles cancellation. Bash, curl and jq suffice here, with no new registry service or SDK.

## Requirements, fixes and verification

[Verification output](verification) includes failing before cases and corresponding passing runs. Run each named suite with `bash experiments/test-issue<name>.sh`. Hosted Scripts discovers them automatically.

| Requirement or risk | Cause, chosen solution and evidence |
| --- | --- |
| Preserve truthful release failures and keep PRs independent of operator secrets | Keep live preflight on publishing events and use offline fixtures on PRs. 117-preflight and 117-preflight-gating cover expiry, missing credentials, OIDC, visibility, optional mirror and job prerequisites. |
| Verify every publication target | A successful base write hid denial for another package. Reuse the image inventory after the baseline checks. Test 28 GHCR writes and anonymous visibility checks plus 28 required Docker Hub writes, including DinD. Stop the expansion when baseline fails. 117-preflight and 127-release-inventory verify target selection. |
| Reject false pull and architecture results | HTTP 200 could be a login page. Text scanning accepted nested decoys. Check token, schema and descriptor shape, direct platforms and config blobs with jq. Require evidence for mandatory coverage. Keep unknown separate from confirmed missing and retain optional mirror semantics. 117-registry-probe, 119-platform-coverage, 119-check-publication and 119-manifest-media-type cover malformed input, unsafe cleanup, attestations and missing data. |
| Keep diagnostics safe | Shell tracing exposed bearer tokens in both release notes and verification. Use the shared request tracer. 125-verbose-secret-redaction and 115-release-notes exercise both callers. |
| Preserve checks and pending changes | Ref-only concurrency could evict unrelated checks. A push-only diff could omit a failed predecessor. Isolate synchronization, push and full runs and verify the cancellation expression against the event. Compare with the last successful release push ancestor of the previous tip. Keep the full push when the API cannot verify a base and inspect all tracked files if history is unavailable. Cover both sides of renames. 145-checks, 123-overrun-not-supersede, 145-release-range and 108-detect-changes exercise these decisions. |
| Find missed file-size violations | Counting newlines missed the last record. Process substitution ignored partial Git failure. Count records and verify Git status before reading paths. 115-line-limits and 123-discovery-fail-closed exercise both problems and input discovery. |
| Preserve analysis evidence | Disable diff-only analysis and trap caching. Export diagnostics and retain CodeQL reports and interpreter logs even on failure. [Hosted log](runs/50471678964.log.gz) lines 1625, 3228 and 5365 show three clean gates followed by artifact uploads. |
| Compare the four full trees, reuse CI practices and report shared faults | [Comparison and guide mapping](templates.md) includes complete path and blob inventories, reproductions and upstream links. [Static checks](verification/lint.txt) cover all workflows and changed scripts. |
| Single PR and release preparation | One patch changeset follows the repository release process. The version writer remains gated on publication access. This PR stays unmerged. |

## PR test feedback

[Scripts 50471678992](runs/50471678992.log.gz) at 7e18b11 failed lines 2054 and 2056. The new security artifact upload used only `!cancelled()`, which also allowed an upload after skipped analysis. The existing 123-artifact-upload-fail-closed regression reproduced both failures locally. Commit 1e2759a checks for an actual success or failure of the analysis step before collection and records its outcome. All 35 assertions passed in [the rerun](verification/123-artifact.txt).

## Warning during full review at ad6cc9a

Among 97 checks, the final check-run annotations contained two notices (the draft build decision and Links report) and one warning. In [DinD full](https://github.com/link-foundation/box/actions/runs/50473056212/job/155741447281), the [job log](runs/50473056212-job-155741447281.log.gz) shows a real 70% budget warning at line 7980. Line 7993 records a successful 2,270-second chain with 730 seconds left. The [step times](runs/50473056212-job-155741447281.tsv) also show successful DinD build and smoke tests.

All 11 independent language layers were built in sequence. The Rocq layer alone took about 698 seconds from lines 6743 to 7003, including compiling OCaml and the standard library. The final export then took 317 seconds and used almost all available RAM. Both the full and DinD full jobs now start Rocq after Essentials and build the other languages one at a time alongside it. They join before the memory-intensive export and propagate failures from either build. Local calls still default to serial. No timeouts or alert thresholds changed. The [offline regression](verification/145-parallel-chain.txt) reproduces the [original lack of overlap](verification/before-145-parallel-chain.txt) and tests both failure paths.
