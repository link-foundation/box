# Full-tree and workflow comparison

The recursive GitHub trees returned `truncated=false` for all four repositories. Each compressed TSV lists every blob, path, byte count, path and content match in Box at a2f28f9, role and area of comparison. The only later workflow edit is the CodeQL artifact condition. The four upstream trees are unchanged since the [earlier workflow-by-workflow comparison](../../../142/pulls/143/templates.md). We checked every path and blob against those inventories, reused their role and counterpart classifications and recomputed the Box matches. We reviewed workflow triggers, actions and supporting scripts for the findings below. The inventories include archived evidence, examples, configurations and tests. An absent path can have a functional counterpart elsewhere.

| Template and revision | Files | Workflows | Action files | Scripts | Same path in Box (identical) |
| --- | ---: | ---: | ---: | ---: | ---: |
| [JavaScript](templates/js.tsv.gz) [ad2664e](https://github.com/link-foundation/js-ai-driven-development-pipeline-template/tree/ad2664ed711fbdbbb777242bd347ea339188bafc) | 578 | 9 | 11 | 81 | 19 (2) |
| [Rust](templates/rust.tsv.gz) [73cf342](https://github.com/link-foundation/rust-ai-driven-development-pipeline-template/tree/73cf342af3746784fd4605865765c9b97d1e9574) | 385 | 9 | 3 | 66 | 14 (2) |
| [Python](templates/python.tsv.gz) [d22a817](https://github.com/link-foundation/python-ai-driven-development-pipeline-template/tree/d22a817e26884b15314a2244057d44caa358c09f) | 355 | 8 | 14 | 36 | 12 (2) |
| [PHP](templates/php.tsv.gz) [13d0284](https://github.com/link-foundation/php-ai-driven-development-pipeline-template/tree/13d0284c110d151ca8565ebd31b0c8e6865f1268) | 617 | 7 | 1 | 46 | 10 (1) |

## Shared defects

* JavaScript resolves a session ID against the registry root. [Reproduction](templates/js-reproduction.txt) and [report 367](https://github.com/link-foundation/js-ai-driven-development-pipeline-template/issues/367) show the same upload rejected in relative form and accepted in root-relative form. [Issue 364](https://github.com/link-foundation/js-ai-driven-development-pipeline-template/issues/364) already covers the two line-gate defects. [Issue 366](https://github.com/link-foundation/js-ai-driven-development-pipeline-template/issues/366) covers proxy status handling.
* Python passes a relative URL directly to curl and announces cancellation even if DELETE fails. [Reproduction](templates/python-reproduction.txt) and [follow-up to 208](https://github.com/link-foundation/python-ai-driven-development-pipeline-template/issues/208#issuecomment-7864793601) extend the existing preflight report. [Issue 207](https://github.com/link-foundation/python-ai-driven-development-pipeline-template/issues/207) covers Python's different line boundary error.
* Rust resolves the session against the request URL. PHP has no equivalent Docker upload cancellation in its scripts. The [Rust credential scope report](https://github.com/link-foundation/rust-ai-driven-development-pipeline-template/issues/328) and [PHP partial-verification report](https://github.com/link-foundation/php-ai-driven-development-pipeline-template/issues/80) remain open. No duplicate reports were filed.
* None of these repositories can renew a Box account credential. The Ubuntu bundle and kernel messages reflect documented tool constraints. We found no evidence of a shared regression in those tools.

## Applying the [17 CI principles](https://github.com/link-assistant/hive-mind/blob/040db38cbc0053d05e202cb4370f2c01cf094dbe/docs/CI-CD-BEST-PRACTICES.md)

| Principle | Box implementation and decision |
| --- | --- |
| 1. Relevant changes | Preserve fast draft checks and latest-commit synchronization. Ready covers the full merge diff. Adopt Rust's successful ancestor search for releases and JavaScript's rename handling. Other template package suites can run in full on main. |
| 2. File sizes | Use the record-count semantics of Rust lines(). Reject partial discovery. Keep the 1500-line limit and warning threshold. |
| 3. Formatting | Use the repository shfmt settings and pre-commit runner on changed scripts. |
| 4. Static analysis | Retain shellcheck, hadolint, language syntax and portability checks. Follow JavaScript and Python on full CodeQL analysis, PHP on exporting diagnostics and all four on disabling trap caching. |
| 5. Fast failure | Credential baseline precedes the remaining inventory. Prerequisites precede image jobs. Keep independent matrices and budget checks. |
| 6. Changesets | Add one patch fragment. Leave VERSION to the release writer. |
| 7. Merge result | Preserve the merge preview parents at the event SHA for diffing and the fresh-merge action for checks. |
| 8. Hooks | The existing staged and worktree check runner shares the file-size gate. |
| 9. Release automation | Retain serialized publication, version handoff, push retries and separate post-publication verification. Do not retry an expired credential as a transient outage. |
| 10. Concurrency | Use JavaScript, Python and Rust synchronization keys per job including matrix language. Pushes retain SHA identity, ready/manual runs retain run identity. Keep serialization for writers as in PHP. |
| 11. Secrets | Keep secretlint with its canary and disable raw tracing in both registry consumers. Credentialed jobs only run on trusted publication paths. |
| 12. Documentation | Update the operator guide. Preserve the required-docs and link gates, archive checks and validation of generated measurements. |
| 13. Native architectures | Retain separate amd64 and arm64 publication builds. Validate direct platform evidence for required tags. Preserve GitHub Release creation before the final reachability check. |
| 14. Workflow lint | Keep actionlint, zizmor, checkout, path, budget and status checks. Preserve artifacts on analysis success or failure only when analysis ran. |
| 15. Dependency audit | The template package-manager locks, desktop releases and generated apps do not ship here. Box tests image inputs, installer versions and workflow dependencies. Keep existing checks for the actual build tools. |
| 16. Prove publication | Check the package-specific write decision for the complete inventory. A token response alone never proves a push. |
| 17. Distinguish external changes | Keep unknown, missing, refused and published states separate. Record the expired token as an external blocker. Preserve runner diagnostics and fail required claims without evidence. |
