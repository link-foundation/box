# Pipeline comparison for [Box PR 155](https://github.com/link-foundation/box/pull/155)

## Scope and method

The four inventories below cover 1,995 files, including 33 workflows, 30 action files and 242 scripts. Each row records the template path, blob ID, bytes, same-path comparison with Box at e5b9e79, role, functional counterpart or reason for exclusion, and delta from [the preceding review](../../../151/pulls/152/templates.md). "Absent" is a path comparison only. For example, Box keeps most equivalent scripts under scripts/ci or scripts/release. The baselines supply mappings for existing paths. The comparison also covers new paths, including the upload and required-job helpers.

| Template and tree | Inventory | Files | Workflows | Action files | Scripts | Same path (identical) | Added / changed since PR 152 |
| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: |
| [JavaScript](https://github.com/link-foundation/js-ai-driven-development-pipeline-template/tree/aebec09f5ea1d372ef7b4802e9919c60d636d438) | [JS](templates/js.tsv.gz) | 597 | 9 | 12 | 88 | 19 (2) | 17 / 100 |
| [Rust](https://github.com/link-foundation/rust-ai-driven-development-pipeline-template/tree/add326b4bc023f38baacb43df80f76b57165c02d) | [Rust](templates/rust.tsv.gz) | 398 | 9 | 3 | 70 | 14 (1) | 13 / 82 |
| [Python](https://github.com/link-foundation/python-ai-driven-development-pipeline-template/tree/1faab3bb253f4d5188ad05e21edd1a0a7d399dd2) | [Python](templates/python.tsv.gz) | 359 | 8 | 14 | 38 | 13 (2) | 4 / 49 |
| [PHP](https://github.com/link-foundation/php-ai-driven-development-pipeline-template/tree/648c1083fae78fb7ea4eb5eb2b3975d8e639ea1d) | [PHP](templates/php.tsv.gz) | 641 | 7 | 1 | 46 | 10 (1) | 24 / 66 |

To repeat from the repository root, fetch each pinned recursive tree and archive. The [comparison](../../../../../../experiments/issue-154/compare.py) checks truncation, the revision, file set, size and Git blob identity for every entry, including symlink payloads. [Verification totals](templates/verification.txt) show no removed paths. The archives are reproducible and the inventories keep the repository small.

```bash
dir=$(mktemp -d)
while read -r lang rev; do
  [ "$lang" != hive ] || continue
  repo="link-foundation/$lang-ai-driven-development-pipeline-template"
  gh api "repos/$repo/git/trees/$rev?recursive=1" >"$dir/$lang.json"
  gh api "repos/$repo/tarball/$rev" >"$dir/$lang.tar.gz"
done <dev/log/issues/154/pulls/155/templates/revisions.txt
python3 experiments/issue-154/compare.py "$dir"
```

## What changed and what applies

- **JavaScript** supplies mandatory jobs, stored analysis checks and explicit release identity. JS also protects the last successful comparison base, scopes retries to actual acquisition failures, checks packaging and protects artifact extraction. Box already widens main comparisons to a verified successful ancestor or selects everything. It does not extract untrusted cross-run artifacts or ship an Electron app, npm package or Pages preview. Keep native image inspection and credential checks. The JS line parser missed a quoted required key and rejected a complete multiline flow list. Box now reads YAML syntax nodes offline via Psych, the parser already used in workflow validation. No object construction or alias expansion is needed.
- **Rust** verifies platform descriptors by digest and media type, pins version tags to commits, separates script dependency audits and uses narrowly scoped runner recovery. Box already inspects raw manifests and plain-image configurations in registry-probe.sh and checks both architectures after publishing. Keep publication serialized and replay only recoverable push failures. Retrying arbitrary stateful jobs after a cancellation risks duplicate publication. Cargo, Rust extractor counters and Codecov trust files belong to that template's build.
- **Python** supplied the closest implementation of the mandatory-job environment and paginated stored CodeQL check. Box adds a clean warning field and zero results to its existing local SARIF and interpreter checks. The Python release tool supplies a commit for automatic tags. Box now binds all five image families, release notes and new tags to the version writer's commit or the triggering SHA. Existing tags stay intact. The templates' link retry work is relevant too. Box already counts Errors and Timeouts, compares reported rows to parsed entries, rejects Unknown and preserves parentheses inside autolinks in check-web-archive.mjs.
- **PHP** checks the version commit and tag before push, distinguishes registry readiness from publication and verifies stable release state. Keep the independent Box version reader and post-release anonymous image checks. A missing credential, insufficient push scope and an unavailable registry require different operator responses. The preflight fixtures cover those outcomes. No Composer or Packagist release runs here.
- **Tools considered** include [actions/setup-node](https://github.com/actions/setup-node), [NVM](https://github.com/nvm-sh/nvm/tree/v0.42.0), [Psych](https://ruby.github.io/psych/), [actionlint](https://github.com/rhysd/actionlint), [zizmor](https://github.com/zizmorcore/zizmor) and [GitHub CLI](https://cli.github.com/manual/gh_release_create). A runner-wide Node tool cache cannot measure the installer under the box login. Keep NVM and validate the binary it activated. Psych understands quoted keys and flow sequences. Retain actionlint for schema and shell checks, zizmor for workflow security and gh for paginated analysis readback and release targets.

## Offline controls and reports

For each template root run the following with each [recorded input](templates/replay.txt). The two variable names cover the different template interfaces.

```sh
NEEDS_JSON='{"actionlint":{"result":"skipped"}}' REQUIRED_JOBS=actionlint REQUIRED_SUCCESS_JOBS=actionlint bash scripts/check-pipeline-status.sh
```

JS and Python reject empty and skipped evidence. Rust accepts the skipped job. PHP accepts both. All four accept success. A different job succeeding in place of actionlint also passed Rust and PHP. The workflow declares actionlint unconditionally in each template. These are controlled gate tests, with no claim that a hosted run skipped that job. Reports include reproductions, controls, workarounds and proposed fixes.

- [Rust 365](https://github.com/link-foundation/rust-ai-driven-development-pipeline-template/issues/365) and [PHP 96](https://github.com/link-foundation/php-ai-driven-development-pipeline-template/issues/96) also note the gap between local and stored CodeQL results.
- [JS 435 follow-up](https://github.com/link-foundation/js-ai-driven-development-pipeline-template/issues/435#issuecomment-8284996351) adds the missed quoted key to the existing multiline report. The mutation in test-issue121-pipeline-status-gate.sh reproduces both. Python already addressed [mandatory skips](https://github.com/link-foundation/python-ai-driven-development-pipeline-template/issues/230). No template installs NVM under a second login in this measurement path.

## [Hive Mind guide](https://github.com/link-assistant/hive-mind/blob/494f274156ac6f9a67fa83983254a85938eeab83/docs/CI-CD-BEST-PRACTICES.md)

[Archived revision](templates/best.md.gz). The mapping covers the 17 principles and preserves Box's existing release policy.

| Principle | Box implementation and verification |
| --- | --- |
| 1 Relevant inputs | Add the JS installer and NVM fixture to measurement validation. Preserve cumulative PR comparisons, full ready checks and successful-ancestor main selection. Check workflow path coverage. |
| 2 File sizes | Retain the 1,500-line tracked-file limit and its boundary fixtures. Store raw logs compressed. |
| 3 Formatting | Use shfmt -i 2 -ci -bn and the formatting canary. The first PR run caught a continuation indentation difference. |
| 4 Static analysis | Keep ShellCheck, syntax checks, hadolint and three CodeQL languages. Require stored analyses for the upload and commit. |
| 5 Fast failure | Require event-specific checks. Verify registry access before changing versions or building. |
| 6 Changesets | Add one patch fragment. The release writer owns VERSION. |
| 7 Actual merge | Retain fresh merge validation and the PR merge SHA. Keep branch head SHA for supersession decisions. |
| 8 Hooks | Use the existing shared pre-commit gates and offline syntax tests. |
| 9 Releases | Capture the landed version commit after push retries. Carry it alongside the version. Use the same target when creating a tag. |
| 10 Concurrency | Keep serialized publication, separate read-only builds and preflight dispatches, and per-job cancellation classification. |
| 11 Secrets | Keep secretlint and its canary. Retain redacted registry tracing. No PR job probes registry secrets. |
| 12 Documentation | Keep required documents, link validation and README guards. Reject incomplete output before rendering. |
| 13 Images | Native amd64 and arm64 jobs remain separate. Check manifest digests and reader-visible tags. |
| 14 Workflow lint | Parse dependencies as YAML and preserve actionlint, zizmor, checkout and timeout tests. |
| 15 Dependencies | No tracked application package lock is installed in CI. Retain workflow dependency and installer version checks. The security schedule covers changes outside pushes. |
| 16 Publishability | Keep upload-session probes for each repository and independent anonymous publication verification. Block on uncertain required writes. |
| 17 External state | Distinguish expired credentials, permission failures, unavailable registries and host kernel limits. See [timeline and evidence](README.md). |
