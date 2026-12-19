# Template comparison

The [hive-mind guide](https://github.com/link-assistant/hive-mind/blob/040db38cbc0053d05e202cb4370f2c01cf094dbe/docs/CI-CD-BEST-PRACTICES.md) supplies the policy. The four source trees supply implementations. Each text inventory starts with the commit and the recursive tree API's truncation flag (false), followed by CI-related paths. Each compressed TSV covers the **entire tree**, including fixtures, hidden files, examples and historical reports. Columns give the path, Git blob, byte count, path and content comparison with Box at dabec56, role and area to compare. Role and area group files by path for review. A missing same-name file does not establish missing functionality.

| Source in issue priority order | All files | Workflows | Action files | Scripts | Findings |
| --- | ---: | ---: | ---: | ---: | --- |
| [JavaScript](templates/js.txt) ad2664e | 578 | 9 | 11 | 81 | Reuse the CodeQL result gate. The write probe misreads proxy headers. [Report 366](upstream/js-report.txt) |
| [Rust](templates/rust.txt) 73cf342 | 385 | 9 | 3 | 66 | Keep tested revision and prerequisite gates. Restrict credential checks to publication. [Report 328](upstream/rust-report.txt) |
| [Python](templates/python.txt) d22a817 | 355 | 8 | 14 | 36 | Proxy headers hide the final status, an unknown target can pass alongside a verified target and probes run on PRs. [Report 208](upstream/python-report.txt) |
| [PHP](templates/php.txt) 13d0284 | 617 | 7 | 1 | 46 | A verified target masks an unknown target. PRs run credential probes. [Report 80](upstream/php-report.txt) |

The [proxy fixtures](upstream/proxy.txt) prepend a CONNECT response to 202 and 403. The [PHP fixture](upstream/php.txt) combines success and timeout. Box already reads the final header block and keeps status and Location together. A 202 now proves upload acceptance separately from the cleanup response. See [upstream links](upstream/reports.txt) for exact revisions and proposed patches.

## Workflow and script coverage

All four templates have release, links, security and workflow checks. Box splits those concerns across 15 workflows, four composite actions and the helpers under scripts/ci and scripts/release. These are the correspondences for the remaining workflows and their supporting scripts.

* JavaScript example-app, JavaScript-first example and gate, Rust JavaScript-first example and gate, Rust desktop-release and PHP templates exercise example applications, cross-language parity, desktop builds and scaffolding. Box ships containers. Its equivalents are the JS → essentials → language → full chain, DinD variants, version-policy tests and examples. There are no desktop binaries, generated package clients or npm release to coordinate.
* JavaScript npm-lock-audit, Rust/Python/PHP dependency-audit and Python dependabot-health target package trees or bot configuration. Box has no active package manifest, lockfile or configured Dependabot feed of those kinds. Archived templates in dev/log are evidence. The actionable checks here cover GitHub Actions dependencies, image definitions, runtime versions and installer behavior.
* Python and PHP docs map to docs.yml and check-required-docs.sh. All four link checks map to links.yml, recheck-broken-links.mjs and check-web-archive.mjs. Box also checks headings and records archive results without silently rewriting sources.
* JavaScript and Python rerun-unacquired and Rust rerun-infrastructure-failures address runner or network interruptions. No cited run failed to acquire a runner. Box already retries narrowly classified reads, Buildx setup and conflicting Git writes. Replaying a whole publisher could repeat version or registry writes.
* Template artifact transports, registry login actions, formatting hooks, source tests, release inventory and status helpers map to GitHub artifact uploads, dockerhub-login, .githooks, scripts.yml, list-release-workflows.sh and check-pipeline-status.sh. Repository-specific disk measurement, Dockerfile checks and architecture validation stay in place.

## Applying the 17 principles

| Guide | Decision for Box |
| --- | --- |
| 1. Relevant changes | Preserve #108 latest-commit checks for active PRs and existing opened/reopened coverage. Draft updates run fast checks. Ready selects images from the whole merge diff, even after a docs-only last commit. An explicit build-only run always selects the matrix. |
| 2. File sizes | Keep file-sizes.yml and the existing line-count ratchet. Store logs compressed and keep the new result checker separate. |
| 3. Formatting | Use the same shfmt options as run-shfmt.sh. The hosted rejection of a fixture demonstrated this gate. |
| 4. Static analysis | Keep shellcheck, awk, heredoc, Python and JavaScript checks, hadolint and three CodeQL languages. Adapt the JS SARIF and interpreter gate with no accepted findings. |
| 5. Fast failure | Require version policy before image tests. Check credentials before any bump or publication. Keep the independent checks and bounded job budgets. |
| 6. Changesets | Include a patch changeset. Leave VERSION and generated release metadata to automation. |
| 7. Merge result | Keep simulate-fresh-merge on PR checkouts. Compare the synthetic merge against its first parent on ready. |
| 8. Local hooks | Keep .githooks/pre-commit backed by the same scripts as CI. A package-manager hook would introduce an unrelated runtime requirement. |
| 9. Releases | Retain automated tagging and per-image notes. Test-only dispatches cannot enter the publisher graph. Check anonymous reachability independently after release. |
| 10. Concurrency | Serialize publication without cancelling an in-flight writer. Preserve requested ready and manual runs. Ordinary supersession is still scoped to the same PR. Refresh main before the measurement push. |
| 11. Secrets | Keep secretlint, explicit checkout credentials and redacted verbose probes. Remove live registry probes from PRs. Limit write and OIDC permissions to jobs using them. |
| 12. Documentation | Repair the two citations, retain fragment validation and document token recovery and the mirror policy. |
| 13. Native architectures | Keep AMD64 and ARM64 native jobs, per-image Buildx caches, manifests and post-release platform checks across all five groups. |
| 14. Workflow lint | Keep actionlint, zizmor and automated checks of paths, time budgets, checkout and aggregate status coverage. |
| 15. Dependencies | Use the applicable action audits and installer/version tests described above. No production npm, Cargo, Composer or Python package dependency graph exists to audit. |
| 16. Proof before publication | Validate an actual, uncommitted upload on main. Reject wrong scope, expired credentials and unknown evidence. Test the same paths with fixtures elsewhere. |
| 17. External changes | Distinguish dead links, network outages, access denial, incomplete mirror data and a recovered Git race. Preserve diagnostic context and fail when evidence required for publishing is absent. |

## Existing components considered

[Lychee](https://github.com/lycheeverse/lychee) validates the document graph. GitHub's [CodeQL action](https://github.com/github/codeql-action) produces SARIF. [actionlint](https://github.com/rhysd/actionlint) validates workflow expressions and [zizmor](https://github.com/zizmorcore/zizmor) checks action security. [docker/login-action](https://github.com/docker/login-action) supports the existing credential flow. A successful login cannot by itself prove a repository accepts uploads. Keep the small OCI session probe for that proof. These tools are already used in Box, so this change adds no package dependency.
