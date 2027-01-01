# CI investigation for [issue 154](https://github.com/link-foundation/box/issues/154) and [PR 155](https://github.com/link-foundation/box/pull/155)

## Scope and acceptance

[Issue](issue.json) and [opening PR](pr.json) capture the starting point. The paginated issue discussion, sub-issue list, PR conversation, inline comments and reviews had no entries at intake. Empty JSON Lines files record these responses. There were no additional issues or UI reproductions to implement.

| Requested work | Evidence and outcome |
| --- | --- |
| Audit all nine main runs, including green jobs, false alarms, missed errors and warnings | [Run selection](main.json), individual jobs, annotations, logs and artifacts below. Also checked the two push counterparts of the scheduled runs and the initial PR jobs. |
| Fix measurement across the codebase | Target the login home in all three bootstraps, verify the actual Node binary, preserve failed evidence and guard consumers. [NVM](verification/154-nvm.txt) and [measurement](verification/135-measure-workflow.txt) regression results. |
| Recover release CI and distinguish operator action from a pipeline failure | Keep explicit main failures, verify PR and dispatch policy, pin releases to the selected source. [Preflight](verification/117-preflight.txt), [gating](verification/117-preflight-gating.txt), [registry](verification/117-registry-probe.txt), [publication](verification/117-check-publication.txt), [release identity](verification/154-release-source.txt). **Live recovery is blocked on Docker Hub token rotation.** |
| Compare all files in the four language templates in priority order, reuse relevant practices, report shared defects | [Full inventories, transfer decisions, upstream reports and all 17 Hive Mind principles](templates.md). |
| Check all workflow dependencies and actual security verdicts | Mandatory jobs for all nine entry workflows. YAML coverage across all 15 workflow files. CodeQL readback for JS, Python and Actions. [Gate](verification/121-pipeline-status-gate.txt), [syntax](verification/123-workflow-yaml.txt), [cancellations](verification/123-overrun-not-supersede.txt), [stored reports](verification/142-codeql.txt). |
| Keep it in one PR with tests and usable diagnostics | [PR 155](https://github.com/link-foundation/box/pull/155) includes a patch changeset. Existing verbose controls remain off by default. Release and measurement writeback stay off PRs. |

## Timeline in UTC

Each run ID links to the original run. In [runs](runs/) the matching .json has the commit, event, conclusion and individual steps. Read the .log.gz with gzip -dc and line numbers with nl -ba. TSV companions contain check annotations and artifact metadata. Artifact ZIPs have their original numeric IDs. [Digest checks](verification/artifacts.txt) compare the archives to GitHub's SHA-256 metadata. [PR checks](pr-checks/) include job transcripts without duplicate per-step copies.

| Start | Run | Finding |
| --- | --- | --- |
| Dec 19 2026 12:25:59 | [50487160325 Dockerfiles](https://github.com/link-foundation/box/actions/runs/50487160325) | Two successful jobs at 0641c77. This was the latest applicable Dockerfiles run in the issue. |
| Dec 26 03:12:58 | [51888787495 Docs](https://github.com/link-foundation/box/actions/runs/51888787495) | Required files and gate passed at e5b9e79, the merge of PR 152. |
| Dec 26 03:12:59 | [51888787512 Workflows](https://github.com/link-foundation/box/actions/runs/51888787512) | actionlint, zizmor and gate passed. Subsequent mutations found holes outside the old fixtures. |
| Dec 26 03:12:59 | [51888787521 Measurement](https://github.com/link-foundation/box/actions/runs/51888787521) | Validation passed. The login-user install failed and the gate confirmed failure at 03:35:27. |
| Dec 26 03:12:59 | [51888787561 File sizes](https://github.com/link-foundation/box/actions/runs/51888787561) | 360 files checked. Line 526 describes the warning threshold. No warning annotation. |
| Dec 26 03:12:59 | [51888787573 Scripts](https://github.com/link-foundation/box/actions/runs/51888787573) | All eight jobs succeeded. Line 1145 reports 112 passing suites. Old fixtures omitted a foreign NVM directory. |
| Dec 26 03:12:59 | [51888787623 Release](https://github.com/link-foundation/box/actions/runs/51888787623) | Preflight failed, detection still ran, 12 jobs skipped and the final gate failed by 03:13:36. |
| Dec 28 15:01:21 | [52321162262 Security](https://github.com/link-foundation/box/actions/runs/52321162262) | Scheduled and [push](https://github.com/link-foundation/box/actions/runs/51888787566) runs both passed. [Six stored analyses](analyses.tsv) have no errors, warnings or findings. The word DEPRECATED appears in tool option definitions. |
| Dec 29 14:37:54 | [52543196354 Links](https://github.com/link-foundation/box/actions/runs/52543196354) | Scheduled and [push](https://github.com/link-foundation/box/actions/runs/51888787539) checks both passed. The annotations link to summaries. |
| Jan 1 2027 15:29:54 | [154](https://github.com/link-foundation/box/issues/154) | Issue opened. The prepared draft started checks at 15:42:44. |
| Jan 1 15:50:49 | [53161474301 Scripts](https://github.com/link-foundation/box/actions/runs/53161474301) | Formatting diff at lines 193–211. The same continuation failed the suite at 1166, then the gate at 2362. Commit 8a659bb normalized it. [53162527558](https://github.com/link-foundation/box/actions/runs/53162527558) passed all 113 suites at line 1262. |

## Why measurement failed

1. [December 19 log](../../../151/pulls/152/runs/50487160345.log.gz), lines 719, 2253 and 2263, already contains the foreign NVM directory diagnostic for v0.42.0 and then a 314 MB success. The old installer ran as a function in an if condition. Bash [errexit rules](https://www.gnu.org/software/bash/manual/html_node/The-Set-Builtin.html) let a later successful command mask bootstrap failure. PR 152 propagated installer errors, exposing the underlying path problem.
2. December 26, 03:15:12, line 723, resolved Node 26 and NVM v0.42.0. Lines 2248–2255 at 03:16:13 show the installer using /home/runner/.nvm under the box login. The runner's [image recipe](https://github.com/actions/runner-images/blob/3d8475659fdb1dd8d916b36210cc758e3907ef73/images/ubuntu/scripts/build/install-nvm.sh) sets a system NVM_DIR and installs into the skeleton. The wrong value is observed directly. The exact expansion step and whether the runner's directory was absent or inaccessible were not logged. See [runner report 15625](https://github.com/actions/runner-images/issues/15625) and [prior environment report](runner5744.json).
3. [NVM path selection](https://github.com/nvm-sh/nvm/blob/v0.42.0/install.sh#L34-L44) honors NVM_DIR. Its [directory guard](https://github.com/nvm-sh/nvm/blob/v0.42.0/install.sh#L476-L493) rejects a missing custom path. Simply unsetting the variable under XDG_CONFIG_HOME would install into the config tree. Export and create HOME/.nvm before the installer, check nvm.sh before treating an existing directory as installed and verify the selected major and executable in measurement. The [before replay](verification/before-nvm.txt) failed all 12 directory cases.
4. The script continued to collect other components. Lines 3143–3145 and 3386–3389 show the propagated failure. [Artifact 17889722175](17889722175.zip) contained 27 components totaling 12,899 MB with zero for Node. The [old standalone validator](verification/before-partial.txt) accepted it. The failed workflow step prevented publication. Rejecting all zero deltas would wrongly flag small or already installed dependencies. The new writer starts with complete=false and finalizes true only on success. Validator and renderer refuse incomplete data. The summary marks it partial. Legacy files without this field still require the originating job result to establish completeness.
5. Line 870 concerns [Ubuntu's combined certificate bundle](https://manpages.ubuntu.com/manpages/noble/en/man8/update-ca-certificates.8.html). [OpenSSL rehash](https://docs.openssl.org/3.0/man1/openssl-rehash/) indexes one certificate per file. Skipping the combined file preserves individual indexes. Line 2706 reports Homebrew enforcing the subset of network restrictions supported by Landlock ABI 8. Full coverage requires ABI 10. Keep the available restrictions, track [runner-images 15467](https://github.com/actions/runner-images/issues/15467) and use a verified newer kernel where full network isolation is required. Neither message is evidence of the Node failure.

## Why publication stopped

At 03:13:09 the GHCR baseline accepted a session (line 170, HTTP 202). Cleanup could not identify a safe URL. No bytes were committed. Keep the same-origin and session checks on DELETE. BOX_VERBOSE=1 reports the rejection category without printing the signed URL. Lines 172–173 confirmed both sampled GHCR tags were public.

Docker Hub explicitly reported an expired personal access token (line 171, HTTP 401). This precedes all image work. Line 174 says the other package permissions remain unverified. Lines 185 and 1484–1487 show the failure reaching the terminal check. The [repository](secrets.tsv) and [inherited](org.tsv) metadata show a configured username and an organization token last updated September 6. That timestamp alone cannot prove expiration. The registry response supplies the diagnosis. No replacement credential or OIDC connection was provided.

The owner can create a [Read & Write token](https://docs.docker.com/security/for-developers/access-tokens/) for DOCKERHUB_USERNAME, replace the effective DOCKERHUB_TOKEN and run the following after rotation. See [release procedure](../../../../../../docs/RELEASING.md) for the repository override and organization options.

```sh
gh workflow run release.yml --repo link-foundation/box --ref main -f release_mode=preflight-only
```

Verify all repository writes, then rerun all jobs of the latest applicable release push and check public image readback. This remains unverified. A PR cannot renew a Docker Hub token. Suppressing the required mirror or probing production from a PR would invalidate the verdict.

## Additional regression controls

- The [old gate](verification/before-gate.txt) accepted empty, malformed, missing and skipped evidence. The shared gate now checks the expected jobs for the event. Conditional skips remain valid, including no publication on PRs. YAML parsing fixes both a missed quoted job and a false omission on multiline needs. PIPELINE_STATUS_VERBOSE=1 enables job traces.
- A successful local SARIF check did not verify the report saved by GitHub. [The API](https://docs.github.com/en/rest/code-scanning/code-scanning#list-code-scanning-analyses-for-a-repository) supports filtering by SARIF ID. Check every page against the exact commit. Reject API failure, missing rows, mismatches, errors, warnings and findings. [PR observations](pr-analyses.tsv) use the merge SHA.
- A later main push between version selection and release creation could change any of 15 image and manifest checkouts and the default GitHub tag target. The [old wiring](verification/before-source.txt) lacked a post-push commit. Both version writers now capture HEAD after retries. The checkout output feeds every called workflow, release notes and the explicit [new tag target](https://cli.github.com/manual/gh_release_create). This is a regression risk from code inspection. No historical mistag is assumed.
- To repeat a focused check, run bash experiments/test-issue followed by the corresponding [verification](verification/) filename with .sh in place of .txt, for example `bash experiments/test-issue154-nvm.sh`. The hosted branch measurement exercises the real login and download sequence. Its commit step only runs on main.

## Hosted replay on January 1

[Branch dispatch 53161475628](https://github.com/link-foundation/box/actions/runs/53161475628) started at 15:50:50 on 269508a. The [measurement job](https://github.com/link-foundation/box/actions/runs/53161475628/job/164622976885) finished successfully at 16:26:43. In [the artifact](18412421893.zip), measurement.log lines 1202–1250 show NVM updating /home/box/.nvm and activating Node v26.15.1. The script recorded 320.75 MB for Node. The validator and README update succeeded. The JSON now reports complete=true and 13,168 MB across 27 components. The commit step was skipped on the branch.

The same combined certificate and Landlock messages occur at lines 134 and 1725. At line 2098 the early warning accurately described 1,680 seconds elapsed. Line 2151 confirms exit 0 after 1,708 of 2,400 seconds. The notification worked as intended. There was no timeout or reason to relax the budget.

The workflow gate passed at 17:55:33 after waiting in the runner queue. See [the job records](runs/53161475628.json) for the distinction between queue time and execution time.

## Review of the release change

Two checks on a860e3d detected the same defect in the manual bump step at release.yml line 289. [Workflows](https://github.com/link-foundation/box/actions/runs/53163738830) reports SC2129 on line 216 and gate failure on 733. [Scripts](https://github.com/link-foundation/box/actions/runs/53163738840) repeats it through test-issue115-ci-policy.sh on lines 639 and 650, then fails the gate at 2377. Adding a third adjacent append to GITHUB_OUTPUT crossed the ShellCheck threshold. Extract the version-bump job's last run block and run shellcheck -s bash against it to [reproduce](verification/before-bump-lint.txt). Commit 75b7ddf redirects the group once. The same check with ShellCheck 0.12.0 then passed, as did all 86 version checks and the release source test.

At 17:51:41 [the older image run](https://github.com/link-foundation/box/actions/runs/53163738987) detected a newer head and canceled itself. See [its transcript](pr-checks/53163738987.log.gz), line 209. GitHub's individual log lookup failed for a canceled job that never ran. The run archive contains the five jobs that produced logs. The ready-for-review matrix is independent of this supersession policy.

## Verification of 75b7ddf

The eight non-image workflows succeeded. [Scripts](pr-checks/53167380924.log.gz) line 2318 confirms 114 passing suites. [The experiment logs](18417440499.zip) include the eight CI policy checks and release source regression. [Workflows](pr-checks/53167380931.log.gz) passed actionlint and zizmor. [Security](pr-checks/53167380938.log.gz) passed secretlint and all three analyses. [Stored reports](pr-analyses.tsv) for merge commit 48259cf have zero findings, errors or warnings. [Links](pr-checks/53167380914.log.gz) lines 512–519 report 692 references, 15 exclusions and no timeouts, unknowns or errors. [Files](pr-checks/53167380978.log.gz), [Docs](pr-checks/53167381004.log.gz), [Dockerfiles](pr-checks/53167380949.log.gz) and [measurement validation](pr-checks/53167380935.log.gz) also had no warning or error annotations in their logs.

## Full review image logs

The [ready-for-review run](https://github.com/link-foundation/box/actions/runs/53162583872) finished at 18:36:55 with [39 successes and nine intended skips](pr-checks/53162583872.tsv). [Complete job transcripts](pr-checks/53162583872.tar.xz) retain original file names and line numbers. The only warning annotation (dind-rocq line 5553) was the warning at 945 seconds. The command completed at 1,060 of 1,350 seconds on line 5578. Queue delays are outside those budgets.

Scanning the raw output uncovered two more sources of noise even in successful jobs.

* dind-js line 4621 reports [InvalidDefaultArgInFrom](https://docs.docker.com/reference/build-checks/invalid-default-arg-in-from/). The sudoers extension example only supplied BASE_IMAGE at build time. BuildKit validates the Dockerfile without overrides too. Use the default from tests/dind/lib.sh and keep DIND_IMAGE as the explicit override for CI. The [mock build](verification/154-dind.txt) checks both paths. The hosted Docker test continues to check sudo behavior.
* js line 3639 and all 31 other fresh builds echoed Git's initial-branch advice. [NVM v0.42.0](https://github.com/nvm-sh/nvm/blob/v0.42.0/install.sh#L211) initializes a Git repository in a build layer outside the workflow's Git configuration. Set init.defaultBranch in the bootstrap subshell when no environment overrides are present. [The fixture](verification/154-nvm.txt) checks the default and preserves caller overrides. ShellCheck 0.12.0 also flagged the installer header pipeline as a possible early-exit race. Compare the first line directly in Bash in all three copies.

The js transcript also shows Ubuntu tmpfiles rules referencing systemd-network and systemd-journal before those accounts resolve (2127) and update-alternatives skipping missing manual pages in the stripped image (3409). The package manager finished successfully, and the installed commands passed their tests. Creating service identities or installing manual pages just for the build output would change image contents. Keep the package diagnostics. The example suite deliberately exercises the VFS space warning and missing Docker socket. Removing those warnings would break the documented checks.

## Hosted replay of the final installer code

The branch moved from 75b7ddf to 6483d10 at 18:43. [The older matrix](https://github.com/link-foundation/box/actions/runs/53167381056) was canceled while building. GitHub CLI refused the per-job fallback because it would need too many requests. [All 13 available job transcripts](pr-checks/53167381056.log.gz) came from the run archive. The earlier green full review remains independent.

[Scripts](pr-checks/53182451636.log.gz) line 1211 reports all 115 suites passing, including [the new Dockerfile and NVM checks](18418519056.zip). [CodeQL](pr-checks/53182451692.log.gz) stored all three clean reports on merge commit 4094c34. Dockerfiles, file sizes, docs, links, workflow lint and measurement validation all passed. No warning or error annotations appeared in any of those eight job archives.

[Repeat measurement 53182459573](https://github.com/link-foundation/box/actions/runs/53182459573) passed at 19:19:39, including the final gate. [The archive](18420697326.zip) shows /home/box/.nvm at line 1203 of measurement.log, Node v26.15.1 at 1247 and 320.77 MB at 1250. The final line reports 1,339 seconds and exit 0. The JSON again has complete=true, 27 components and 13,168 MB total. All [18 artifact digests](verification/artifacts.txt) matched. The inherited Docker Hub token metadata still showed September 6.

## Image verification on 6483d10

The [image matrix](https://github.com/link-foundation/box/actions/runs/53182451852) finished on January 1 at 20:08:06 UTC. [Job results](pr-checks/53182451852.tsv) show 39 successes and nine skipped release jobs. All [39 transcripts](pr-checks/53182451852.tar.xz) were checked for warning and error annotations, InvalidDefaultArgInFrom and the initial Git branch advice. None appeared. The dind-js log at line 4629 confirms the derived image successfully ran the sudoers test. The dind-rocq log at line 5560 reports 779 seconds out of 1,350 with exit 0.

[Branch history](verification/branch.json) covers all 49 runs through the last code change, including both successful measurements, three intermediate failures and two superseded runs. The remaining commits only archive evidence. Live Docker Hub recovery and publication are still blocked as described above.
