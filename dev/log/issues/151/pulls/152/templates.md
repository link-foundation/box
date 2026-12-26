# [Box PR 152](https://github.com/link-foundation/box/pull/152) pipeline comparison

We compared complete recursive GitHub trees (none truncated) with the Box tree at 89e74c1. The inventories cover all 1,937 files. Each row records the Git blob ID, size, same-path comparison, role, Box counterpart, archive verification and change since [PR 148](../../../147/pulls/148/templates.md). For each extracted file we recomputed its Git blob ID from the bytes, including the link target for symlinks. No mismatch or missing path was found in the archives. An absent path can have a functional equivalent in another directory.

| Archive inventory and upstream revision | Files | Workflows | Action files | Scripts | Same path in Box (identical) |
| --- | ---: | ---: | ---: | ---: | ---: |
| [JS](templates/js.tsv.gz) [72a3856](https://github.com/link-foundation/js-ai-driven-development-pipeline-template/tree/72a3856ce59b7c71ffcc7a791da47fc5e707deaa) | 580 | 9 | 11 | 81 | 19 (2) |
| [Rust](templates/rust.tsv.gz) [73cf342](https://github.com/link-foundation/rust-ai-driven-development-pipeline-template/tree/73cf342af3746784fd4605865765c9b97d1e9574) | 385 | 9 | 3 | 66 | 14 (2) |
| [Python](templates/python.tsv.gz) [d22a817](https://github.com/link-foundation/python-ai-driven-development-pipeline-template/tree/d22a817e26884b15314a2244057d44caa358c09f) | 355 | 8 | 14 | 36 | 12 (2) |
| [PHP](templates/php.tsv.gz) [13d0284](https://github.com/link-foundation/php-ai-driven-development-pipeline-template/tree/13d0284c110d151ca8565ebd31b0c8e6865f1268) | 617 | 7 | 1 | 46 | 10 (1) |

## What transfers

Rust, Python and PHP match the previous inventories byte for byte. The [functional comparison](../../../142/pulls/143/templates.md) still applies. Rust's final-response parser rejects duplicate Location fields and strips padding. Box now applies that rule to the shared upload probe. Keep conservative change detection like Rust and the full comparison and move handling used in Python and PHP. PHP does not publish equivalent Docker images. Its [partial verification case](https://github.com/link-foundation/php-ai-driven-development-pipeline-template/issues/80) illustrates why the baseline failure explicitly names unverified targets.

[JS changed 23 files and added two](https://github.com/link-foundation/js-ai-driven-development-pipeline-template/compare/ad2664ed711fbdbbb777242bd347ea339188bafc...72a3856ce59b7c71ffcc7a791da47fc5e707deaa). Its six changed workflows and four changed scripts cover the following decisions.

* Use raw manifest data and a single JSON document. Extend this to the plain image configuration and check descriptor identity below. The newer JS preflight resolves relative uploads and handles preceding HTTP blocks, both already in Box.
* Box also counts unterminated lines and rejects incomplete file discovery. Keep the existing implementation.
* JS now requires explicit hosted-runner acquisition annotations before automatic retries. Box does not run that rerun bot. Preserve explicit cancellation and supersession rules without granting more permissions.
* Lockfile-only preview installs, the Playwright example fixture and changeset PR action upgrade concern tools outside the Box publishing path. Applying those app dependencies here would add unrelated work.

## Offline controls and reports

[Fixture](templates/index.json) and [outputs](templates/replay.txt) use release.yml lines 979–997 in JS, 1429–1431 in Rust and 1051–1053 in Python. A Bash docker stub returned raw JSON to JS or [Buildx platform lines](https://github.com/docker/buildx/blob/master/util/imagetools/printers.go#L181-L208) from the same document. Removing the second child failed in all three. Two distinct image descriptors passed. All three also passed an arm64 artifact or a single digest labeled with both architectures. Box reported only amd64 or no unambiguous platform respectively. These fixtures establish faulty checks without making claims about any published tag.

The [OCI index specification](https://github.com/opencontainers/image-spec/blob/main/image-index.md) allows other descriptor types. Unknown children, nested indexes and explicit artifacts supply no direct image evidence. Use the existing jq reader shared by creation and readback. [regctl](https://github.com/regclient/regclient) is another option for inspecting manifests and child image configs if deeper content validation is needed. Reading descriptors cannot prove a binary runs.

* Reported [JS 387](https://github.com/link-foundation/js-ai-driven-development-pipeline-template/issues/387) and added cases to [Rust 329](https://github.com/link-foundation/rust-ai-driven-development-pipeline-template/issues/329#issuecomment-8077523477) and [Python 209](https://github.com/link-foundation/python-ai-driven-development-pipeline-template/issues/209#issuecomment-8077523871).
* Two Location fields in one HTTP 202 response made the JS parser choose the last and Python choose the first. Rust and Box returned no candidate. Reported [JS 388](https://github.com/link-foundation/js-ai-driven-development-pipeline-template/issues/388) and followed up on [Python 208](https://github.com/link-foundation/python-ai-driven-development-pipeline-template/issues/208#issuecomment-8077524289). Each report includes a runnable offline reproduction, workaround and code suggestion. See the [earlier issue survey](templates/reports.tsv).

## [CI/CD guidance](https://github.com/link-assistant/hive-mind/blob/e77820aea1fd382d4010a8e39187dda1e7440ffb/docs/CI-CD-BEST-PRACTICES.md) applied to Box

The [archived guide](templates/best.md.gz) covers 17 principles. The mapping below records the implementation or reason to keep the existing policy.

| Principle | Implementation and verification |
| --- | --- |
| 1. Relevant inputs | Track all three publishing actions at the main trigger. Preserve fast drafts, cumulative synchronization ranges and full ready checks. |
| 2. File sizes | Keep the 1,500-line gate with full tracked-file enumeration and record counting. |
| 3. Formatting | Use repository shfmt options and the shared hook runner. |
| 4. Static checks | Keep ShellCheck, hadolint, syntax checks and three CodeQL languages. Check stored results in analyses.tsv. |
| 5. Fast failure | Verify the two registries before versioning. Stop after a failed baseline and state which checks remain. |
| 6. Changesets | Include one patch fragment. The writer owns VERSION. |
| 7. Merge preview | Retain merge-parent comparison and fresh merge checks in PR jobs. |
| 8. Hooks | Keep staged and worktree checks using the same file limits. |
| 9. Releases | Retain the single version writer, push retries and independent publication check. Add a preflight without publishing. |
| 10. Concurrency | Serialize publication. Give the check its own run ID like build-only. Test supersession across workflow modes. |
| 11. Secrets | Keep secretlint and its canary. Exercise redacted tracing. PRs and build-only do not run credential probes. |
| 12. Docs | Add operator steps. Keep required files, links and generated measurements checked. |
| 13. Native architectures | Retain amd64 and arm64 native builds and validate distinct image descriptors on readback. |
| 14. Workflow lint | Use actionlint and zizmor in hosted checks alongside path, budget, status and checkout tests. |
| 15. Dependencies | Preserve image and installer version checks and workflow dependency audits. The templates' package locks and example applications are outside the Box release. |
| 16. Prove publication | Check actual upload acceptance per repository before builds and published tags after release. A token exchange alone cannot verify either. |
| 17. External state | Keep permission, expired credential, outage, missing and unverified outcomes distinct. Record external requirements in the [timeline](README.md). |
