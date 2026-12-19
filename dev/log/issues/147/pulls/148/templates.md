# Comparing the four pipeline templates

Each recursive GitHub tree was complete. The compressed inventories below cover all 1,935 files, including actions, workflows, scripts, tests and archived evidence. For each file we verified the archive content against its Git blob ID and compared its path and blob with Box at f7bad6c. The subsequent trace change is internal to the Box registry probe. All upstream paths and IDs matched the [previous inventories](../../../145/pulls/146/templates.md), so the functional classifications from the [workflow comparison](../../../142/pulls/143/templates.md) still apply. A missing path can have a counterpart elsewhere.

| Template and revision | Files | Workflows | Action files | Scripts | Same path in Box (identical) |
| --- | ---: | ---: | ---: | ---: | ---: |
| [JavaScript](templates/js.tsv.gz) [ad2664e](https://github.com/link-foundation/js-ai-driven-development-pipeline-template/tree/ad2664ed711fbdbbb777242bd347ea339188bafc) | 578 | 9 | 11 | 81 | 19 (2) |
| [Rust](templates/rust.tsv.gz) [73cf342](https://github.com/link-foundation/rust-ai-driven-development-pipeline-template/tree/73cf342af3746784fd4605865765c9b97d1e9574) | 385 | 9 | 3 | 66 | 14 (2) |
| [Python](templates/python.tsv.gz) [d22a817](https://github.com/link-foundation/python-ai-driven-development-pipeline-template/tree/d22a817e26884b15314a2244057d44caa358c09f) | 355 | 8 | 14 | 36 | 12 (2) |
| [PHP](templates/php.tsv.gz) [13d0284](https://github.com/link-foundation/php-ai-driven-development-pipeline-template/tree/13d0284c110d151ca8565ebd31b0c8e6865f1268) | 617 | 7 | 1 | 46 | 10 (1) |

## Findings and upstream status

* JavaScript uses full merge comparisons and conservative checks when discovery fails. Its release detector already accounts for both sides of moves. The upload cleanup case is covered by [report 367](https://github.com/link-foundation/js-ai-driven-development-pipeline-template/issues/367).
* Rust narrows synchronization only with supporting evidence and falls back to full coverage when push history is unverified. Box applies this conservative fallback to release detection. Rust resolves sessions against the request URL. Its [credential scope report](https://github.com/link-foundation/rust-ai-driven-development-pipeline-template/issues/328) remains open.
* Python and PHP use base-to-head comparisons and already account for moves. Like JavaScript, their main checks do not rely on Box's last successful image release. The Python relative upload case is in the [follow-up to 208](https://github.com/link-foundation/python-ai-driven-development-pipeline-template/issues/208#issuecomment-7864793601). PHP has no equivalent Docker cancellation. Its [partial verification report](https://github.com/link-foundation/php-ai-driven-development-pipeline-template/issues/80) remains open.
* The three Docker probes handle post-exchange refusal separately. No equivalent of the stale workflow login fallback or BuildKit retry classifier was identified in the templates.

### Reproduced manifest false positive

[Buildx prints descriptor annotations](https://github.com/docker/buildx/blob/master/util/imagetools/printers.go#L181-L208) alongside platform fields. We ran each verification step with a stub that returned one amd64 child. All three failed for missing arm64 as expected. Adding only an annotation named `com.example.sourcePlatform` with value `linux/arm64` made **all three pass**. The JavaScript pattern matches the suffix of the annotation key. Rust and Python match the value anywhere. PHP has no equivalent gate. [Replay output](templates/manifest-replay.txt) also shows Box reporting arm64 missing from the corresponding raw index. Box checks structured child platforms and now validates the index before accepting them.

The new [JavaScript 371](https://github.com/link-foundation/js-ai-driven-development-pipeline-template/issues/371), [Rust 329](https://github.com/link-foundation/rust-ai-driven-development-pipeline-template/issues/329) and [Python 209](https://github.com/link-foundation/python-ai-driven-development-pipeline-template/issues/209) reports contain exact reproductions, a manual workaround and a tested jq alternative. The [report index](templates/reports.tsv) includes pre-existing reports as well. No published tag was inferred to be incomplete from these synthetic cases.

## Applying the [17 CI principles](https://github.com/link-assistant/hive-mind/blob/040db38cbc0053d05e202cb4370f2c01cf094dbe/docs/CI-CD-BEST-PRACTICES.md)

| Principle | Box implementation and decision |
| --- | --- |
| 1. Relevant changes | Preserve fast drafts. Cover the entire synchronization push and full merge preview on open, reopen or ready. Require verified successful ancestry for releases and JavaScript's rename handling. Other template package suites can run in full on main. |
| 2. File sizes | Use the record-count semantics of Rust lines(). Reject partial discovery. Keep the 1500-line limit and warning threshold. |
| 3. Formatting | Use the repository shfmt settings and pre-commit runner on changed scripts. |
| 4. Static analysis | Retain shellcheck, hadolint, language syntax and portability checks. Follow JavaScript and Python on full CodeQL analysis, PHP on exporting diagnostics and all four on disabling trap caching. |
| 5. Fast failure | Credential baseline precedes the remaining inventory. Prerequisites precede image jobs. Keep independent matrices and budget checks. |
| 6. Changesets | Add one patch fragment. Leave VERSION to the release writer. |
| 7. Merge result | Preserve the merge preview parents at the event SHA for diffing and the fresh-merge action for checks. |
| 8. Hooks | The existing staged and worktree check runner shares the file-size gate. |
| 9. Release automation | Retain serialized publication, version handoff, push retries and separate post-publication verification. Distinguish temporary token outages from expired credentials. |
| 10. Concurrency | Use JavaScript, Python and Rust synchronization keys per job including matrix language. Pushes retain SHA identity, ready/manual runs retain run identity. Keep serialization for writers as in PHP. |
| 11. Secrets | Keep secretlint with its canary and disable raw tracing in both registry consumers. Credentialed jobs only run on trusted publication paths. |
| 12. Documentation | Update the operator guide. Preserve the required-docs and link gates, archive checks and validation of generated measurements. |
| 13. Native architectures | Retain separate amd64 and arm64 publication builds. Validate direct platform evidence for required tags. Preserve GitHub Release creation before the final reachability check. |
| 14. Workflow lint | Keep actionlint, zizmor, checkout, path, budget and status checks. Preserve artifacts on analysis success or failure only when analysis ran. |
| 15. Dependency audit | The template package-manager locks, desktop releases and generated apps do not ship here. Box tests image inputs, installer versions and workflow dependencies. Keep existing checks for the actual build tools. |
| 16. Prove publication | Check the package-specific write decision for the complete inventory. A token response alone never proves a push. |
| 17. Distinguish external changes | Keep unknown, missing, refused and published states separate. Record the expired token as an external blocker. Preserve runner diagnostics and fail required claims without evidence. |
