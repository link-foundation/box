# [Issue 147](https://github.com/link-foundation/box/issues/147) investigation for [PR 148](https://github.com/link-foundation/box/pull/148)

## Scope and evidence

[Issue text](issue.txt) and [initial PR](pr.txt) record the request. The accompanying API snapshots contain no issue comments, required sub-issues, conversation comments, inline reviews or review decisions at intake. The nine runs are for the merge of PR 146 at 0641c77. The later main tip 93858c8 records generated disk measurements. See [check counts](checks.tsv), [release history](history.tsv) and [initial branch runs](branch.json).

Each row links to the compressed output of `gh run view ID --repo link-foundation/box --log`. Line numbers count from 1 after decompression. The [runs directory](runs) also contains job metadata, annotations and the three preceding failures. [Artifacts](artifacts.tsv) lists all five downloaded ZIPs by ID, size and verified SHA-256. These include the experiment logs, measurements and three CodeQL reports.

| Workflow | Dec 19 UTC finish | Evidence and verdict |
| --- | --- | --- |
| [Dockerfiles](runs/50487160325.log.gz) | 12:26:24 | hadolint passed |
| [Docs](runs/50487160395.log.gz) | 12:26:24 | required documents present |
| [File sizes](runs/50487160463.log.gz) | 12:26:30 | line gate passed |
| [Build and Release Docker Image](runs/50487160470.log.gz) | 12:26:38 | credential refused, status propagated correctly |
| [Workflows](runs/50487160329.log.gz) | 12:26:39 | actionlint and zizmor passed |
| [Links](runs/50487160398.log.gz) | 12:26:52 | 36 passed at line 350, one summary notice |
| [Security](runs/50487160331.log.gz) | 12:27:28 | secretlint and all three CodeQL analyses passed, see lines 2311, 3716 and 5325 |
| [Scripts](runs/50487160423.log.gz) | 12:32:23 | syntax, formatting, static checks and 109 suites passed, see line 410 |
| [Measurements](runs/50487160345.log.gz) | 12:53:45 | measurements recorded, two tool diagnostics below |

## Sequence and recovery

* Dec 3 at 01:56 UTC was the last successful release push in the sample (ec379aea). Dec 14 at 00:36 and Dec 19 at 02:51 and 06:30 saw the same expired-token response. The exact expiry time is unknown.
* Dec 19 at 12:25:59–12:26:00 the nine runs started. At 12:26:08 GHCR accepted a write session (202, line 169). Cancellation lacked a safe destination. The response URL is intentionally absent. Reproduce with the registry fixtures and set `BOX_VERBOSE=1` on a trusted rerun to distinguish missing, malformed, nested, encoded and off-origin destinations. Never send credentials to an unverified destination. The [OCI upload protocol](https://github.com/opencontainers/distribution-spec/blob/main/spec.md#cancel-a-blob-upload) distinguishes creating a session from canceling it. Neither proves publication.
* At 12:26:09 Docker Hub returned HTTP 401 with “personal access token is expired” (line 170). The two GHCR base tags were public. The other targets remained unverified after the baseline failure (171–173). Preflight exited 1 (184). Detection independently selected the range from ec379aea (521) and required builds (936). At 12:26:36 pipeline-status reported preflight (1233–1234). Of 42 checks, 28 passed, 12 skipped and two failed. Four error annotations represent the original failure, its propagation and two process exits. No versions or images were published by this run.
* No OIDC connection was configured. The repository has a username and inherits [organization token metadata](organization-secret.json). Its September update date alone cannot establish expiry. The server message does. [Docker](https://docs.docker.com/security/for-developers/access-tokens/) requires creating a new token to change expiry. An operator with account access must create a Read & Write PAT for the configured username and replace the organization secret or set a [repository override](https://docs.github.com/en/actions/reference/security/secrets) named `DOCKERHUB_TOKEN`. Rerun **all jobs** for the latest applicable main release push. Verify permissions, both registries, 28 families, platform coverage and release reachability. [Operator instructions](../../../../../../docs/RELEASING.md) also cover trusted publishing. PR checks cannot establish live recovery. No replacement was available and the required mirror remains enabled.
* At 12:29:32 Ubuntu updated ca-certificates. [OpenSSL rehash](https://docs.openssl.org/3.0/man1/openssl-rehash/) expects one certificate or CRL per file. Skipping the aggregate bundle at line 866 is expected. Trust hooks completed at 867–870. Preserve the bundle and visible diagnostics. At 12:45:27 Homebrew reported partial network sandboxing during PHP measurement (2684). ABI 8 lacks the [ABI 10 network controls](https://docs.kernel.org/userspace-api/landlock.html). Full enforcement requires a compatible host kernel, tracked in [runner-images 15467](https://github.com/actions/runner-images/issues/15467). No sandbox bypass or output filter was applied. Both messages can recur.

## Requirements, defects and verification

The logged rejection is real. To check for **false passes and false failures**, vary inputs independently in the existing offline suites. These additional cases were reproduced locally, with no evidence that they caused the Dec 19 rejection. Run `bash experiments/test-issue<name>.sh` for each suite in [verification](verification). Files prefixed with `before-` show failing cases against pre-change implementations. The remaining outputs cover the fixes and adjacent behavior.

| Case and risk | Cause and correction | Regression suites |
| --- | --- | --- |
| Image edit then docs in one PR push skipped builds | A single head commit omitted earlier commits. Use both synchronization endpoints when provable, otherwise the complete merge diff. Preserve draft deferral and cheap later docs pushes. | 108-detect-changes, 115-language-coverage |
| Failed release then unavailable history skipped pending work | The latest push alone cannot prove coverage. Select all tracked inputs when the successful ancestor cannot be verified. | 145-release-range |
| Move a shipped script into docs or add a Git-quoted path without a changeset | Rename collapsing hid the deletion and quoting hid prefixes. Include both sides, recognize quoted paths and protect untrusted output. | 123-pr-diff-range, 108-detect-changes |
| Failed or skipped workflow login passed with old CLI credentials | Require current successful trusted login for workflow config fallback. Retain local CLI use and explicit secrets. | 117-preflight, 117-preflight-gating |
| Valid user with insufficient push scope told to rotate credentials | Read the registry's explicit 401 scope challenge. Retain separate expired credential, scope, missing and unknown results. | 117-registry-probe, 117-preflight |
| Network or service failure blamed on a permanent credential error | [BuildKit](https://github.com/moby/buildkit/blob/master/util/resolver/authorizer.go#L392-L401) wraps temporary token errors too. Retry recognized transient causes through the shared bounded push, buildx and manifest logic. Remove unconditional mirror expiry advice. | 115-push-retry-classifier, 115-registry-split |
| Inspection outage reported as missing or malformed readback accepted as proof | Distinguish missing tags from inspection failures. Keep stderr separate, check schema and descriptors before matching platform labels. | 115-base-image-preflight, 115-manifest-script, 119-manifest-media-type, 119-platform-coverage |
| Unknown GHCR cleanup destination | Classify rejected shapes only in opt-in traces. [regclient](https://github.com/regclient/regclient/blob/main/scheme/reg/blob.go) is a possible Go alternative for registry operations. Existing shell probes already share the checks without an additional runtime. | 117-registry-probe, 125-verbose-secret-redaction |
| Compare every template, apply the guide and report shared findings | [File inventories, upstream reports and decisions](templates.md) cover all four trees. [Search results](upstream-search.tsv) also cover tool warnings. | shfmt, ShellCheck, existing hosted workflows and the patch changeset in this PR |

The [PR](https://github.com/link-foundation/box/pull/148) tracks hosted verification. Keep release recovery separate from the credential-free PR verdict.
