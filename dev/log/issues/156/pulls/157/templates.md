# Pipeline comparison for [Box PR 157](https://github.com/link-foundation/box/pull/157)

## Scope

The inventories compare every blob in each recursive tree with Box at 2a7f609. They include tests, configuration, documentation and fixtures alongside the workflow, local action and script categories. Each row gives the path, Git object, byte count, same-path match, role, functional counterpart or reason to exclude, and change since [PR 155](../../../154/pulls/155/templates.md). Most equivalent scripts live under different paths. All four trees are unchanged from that review. Reuse its functional mappings and recheck the code paths involved in this incident, including how the workflows pass event context into the shared gates.

| Tree at review | Inventory | Files | Workflows | Action files | Scripts | Same path in Box | Identical |
| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: |
| [JavaScript](https://github.com/link-foundation/js-ai-driven-development-pipeline-template/tree/aebec09f5ea1d372ef7b4802e9919c60d636d438) | [JS](templates/js.tsv.gz) | 597 | 9 | 12 | 88 | 19 | 2 |
| [Rust](https://github.com/link-foundation/rust-ai-driven-development-pipeline-template/tree/add326b4bc023f38baacb43df80f76b57165c02d) | [Rust](templates/rust.tsv.gz) | 398 | 9 | 3 | 70 | 14 | 1 |
| [Python](https://github.com/link-foundation/python-ai-driven-development-pipeline-template/tree/1faab3bb253f4d5188ad05e21edd1a0a7d399dd2) | [Python](templates/python.tsv.gz) | 359 | 8 | 14 | 38 | 13 | 2 |
| [PHP](https://github.com/link-foundation/php-ai-driven-development-pipeline-template/tree/648c1083fae78fb7ea4eb5eb2b3975d8e639ea1d) | [PHP](templates/php.tsv.gz) | 641 | 7 | 1 | 46 | 10 | 1 |
| Total | | 1,995 | 33 | 30 | 242 | 56 | 6 |

## Reproduction

Run from the repository root. Reuse the [archive comparator](../../../../../../experiments/issue-154/compare.py) with the new input, output and Box revision. It rejects truncated trees, different revisions, missing files, wrong byte counts and different Git blob IDs. It also verifies symlink targets. See [verification counts](templates/verification.txt). The compressed inventories retain the results without vendoring all four repositories.

```bash
dir=$(mktemp -d)
while read -r lang rev; do
  [ "$lang" != hive ] || continue
  repo="link-foundation/$lang-ai-driven-development-pipeline-template"
  gh api "repos/$repo/git/trees/$rev?recursive=1" >"$dir/$lang.json"
  gh api "repos/$repo/tarball/$rev" >"$dir/$lang.tar.gz"
done <dev/log/issues/156/pulls/157/templates/revisions.txt
sed -e 's@154/pulls/155@156/pulls/157@g' -e 's@151/pulls/152@154/pulls/155@g' \
  -e 's/e5b9e79/2a7f609/g' -e 's/152/155/g' experiments/issue-154/compare.py | python3 - "$dir"
```

## Applicable practices and gaps in priority order

1. [JS call sites](templates/js-refs.txt) use the base repository's PR head ref even for forks. Apply that lookup in Box's shared gate for all nine callers. JS also derives mandatory checks per event. Apply that distinction to prerequisite failures and selection within reusable workflows. Keep Box's successful-ancestor comparison, stored CodeQL checks, release identity, safe link rechecks and explicit no-op builds. Electron payload checks, npm packaging and cross-run artifact extraction have no target in this image pipeline.
2. [Rust call sites](templates/rust-refs.txt) give the gate a full ref too. Keep Box's digest and architecture checks and require the results of both architecture jobs and the manifest for each selected image family. A successful summary alone cannot prove those jobs ran. Runner acquisition retries are distinct from retrying a potentially stateful publication. Box already scopes registry retries. Cargo and Codecov configuration do not apply to these shell installers.
3. [Python](templates/python-refs.txt) also converts a PR merge ref to its head ref in the helper. Box can derive this once from GITHUB_REF without duplicating expressions across nine workflows. Keep required-job validation, paginated CodeQL readback, commit-specific release targeting and timeout-aware link validation. The additional release checker uses only Python's standard library on the existing runner.
4. [PHP](templates/php-refs.txt) passes a short branch name to the base repository in five workflows. The [reproduction](templates/php-report.md) returned [success for an unexplained cancellation](templates/php-repro.txt). Filed [PHP 97](https://github.com/link-foundation/php-ai-driven-development-pipeline-template/issues/97) with a control, workaround and proposed change. Keep the PHP distinction between registry readiness and published state. Box checks both write access and anonymous pulls. There is no Composer package to publish here.

No template runs Box's Docker Hub credential, Rocq switch or Perl measurement path. The earlier [gate controls](../../../154/pulls/155/templates/replay.txt) apply to these exact revisions. Related reports already cover [Rust mandatory jobs](https://github.com/link-foundation/rust-ai-driven-development-pipeline-template/issues/365), [PHP mandatory jobs](https://github.com/link-foundation/php-ai-driven-development-pipeline-template/issues/96) and [JS workflow parsing](https://github.com/link-foundation/js-ai-driven-development-pipeline-template/issues/435#issuecomment-8284996351). Python addressed [its skip handling](https://github.com/link-foundation/python-ai-driven-development-pipeline-template/issues/230). The language percentages in the issue describe repository contents. The release products are container images. Shell, HTML and Dockerfiles retain Box's native lint, link and build checks.

## [Hive Mind guide](https://github.com/link-assistant/hive-mind/blob/2d8499940bd2ad0c64cee934f79ffe0fbd0c54c5/docs/CI-CD-BEST-PRACTICES.md)

The [archived guide](templates/best.md.gz) is unchanged in content since PR 155. This table maps its principles to the applicable Box controls.

| Principle | Implementation and evidence |
| --- | --- |
| 1 Relevant inputs | Keep workflow path coverage, PR comparison and successful main baseline selection. Check the build decision explicitly, including intentional draft skips. |
| 2 File sizes | Retain the 1,500-line gate. Store large raw logs compressed. |
| 3 Formatting | Run shfmt with the repository flags and keep the formatting canary. |
| 4 Static analysis | Keep ShellCheck, syntax checks, hadolint and three stored CodeQL analyses. Use actionlint on all three edited workflows. |
| 5 Fast failure | Stop release detection on blocked publication. Require dependent results only once prerequisites pass. See the release replay. |
| 6 Changesets | Supply a patch fragment for the installers. Leave VERSION to the serialized writer. |
| 7 Actual merge | Test the merge result. Compare the PR head commit with the remote PR head for supersession only. See the two-branch fixture. |
| 8 Hooks | Keep shared pre-commit and CI checks, including shell syntax and formatting. |
| 9 Releases | Preserve the version writer's commit, release notes and source-based GitHub release. Check each selected family independently. |
| 10 Concurrency | Preserve separate checks, serialized writes and per-job cancellation policy. An unrelated branch advance cannot excuse a cancellation. |
| 11 Secrets | Keep secretlint, masked failures and opt-in sanitized diagnostics. Use fixtures for PRs. |
| 12 Documentation | Keep required docs, links and complete-data guards before README updates. Dispatch the installer measurement on the branch without writeback. |
| 13 Native images | Keep native amd64 and arm64 builds and require their actual results and manifest output. Preserve anonymous publication verification. |
| 14 Workflow lint | Retain actionlint, zizmor, parsed YAML dependency coverage, checkout and timeout controls. Use declared outputs for reusable jobs. |
| 15 Dependency audit | No package installation or new dependency in the checker. Retain workflow pin, version resolver and scheduled security checks. |
| 16 Publishability | Keep required registry probes before version changes. A failed probe remains fatal on main. |
| 17 External state | Separate expired credentials, unavailable host capabilities and optional cleanup from local scheduling and build defects. See the [evidence](README.md). |
