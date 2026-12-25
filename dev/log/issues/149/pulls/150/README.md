# Evidence for [issue 149](https://github.com/link-foundation/box/issues/149) and [PR 150](https://github.com/link-foundation/box/pull/150)

Collected 2026-12-25 UTC. The [request](issue.json) had no comments or sub-issues. The PR had no conversation comments, inline comments or reviews at intake. The comparison uses the latest public releases at collection time. Box main was `743bb5c89a34e3059ba656303998d0ec334cf05c`. Changes since release include nested cgroup setup and APT source handling. Use the tagged sources below to interpret the measured images.

## Box 2.10.7

[Release and image list](https://github.com/link-foundation/box/releases/tag/v2.10.7) · [source at 9702df8](https://github.com/link-foundation/box/tree/9702df88e5868b0a1418c51b9a37ec1cc7ef3d29) · [release run](https://github.com/link-foundation/box/actions/runs/47015684871)

1. Expand the 14 entries in the [DinD matrix](https://github.com/link-foundation/box/blob/v2.10.7/.github/workflows/release-dind.yml) into plain and `-dind` names. Full maps to `box`. For each, read the GHCR index for `ghcr.io/link-foundation/NAME:2.10.7` and select the two Linux descriptors by architecture. Fetch each child manifest by digest. Verify SHA-256 over the **original response bytes** before parsing JSON.
2. [box-images.tsv](box-images.tsv) records those platform digests, the corresponding Docker Hub `images[].size` and the ordered layer references. The Hub platform digests matched GHCR in all 56 cases. [box-layers.tsv](box-layers.tsv) assigns a local ID per distinct blob digest, with the [OCI descriptor](https://github.com/opencontainers/image-spec/blob/main/descriptor.md) byte count. All layers used gzip. Count every occurrence to reproduce Hub sizes. Count each digest once to model a shared cache. Neither figure includes the config, index, transport overhead or writable storage.
3. [box-history.txt](box-history.txt) records both full config digests and selected build steps. Match non-empty `history` entries to the layers in order, starting at 1. Config response hashes matched the manifests. A step can change many files. Its layer size cannot identify the saving from removing a single command.
4. [box-smoke.txt](box-smoke.txt) preserves selected version lines from the [full amd64 smoke test](https://github.com/link-foundation/box/actions/runs/47015684871/job/143974294079) and the [full DinD amd64 build](https://github.com/link-foundation/box/actions/runs/47015684871/job/143991285890) (last four lines). The [test driver](https://github.com/link-foundation/box/blob/v2.10.7/scripts/ci/test-box.sh) gives the order of the unlabeled outputs, including Node, Bun, npm and .NET. Claude Code was installed **during** the test. The full digest in the output matches the measured manifest.

To repeat a single query with `crane`, `curl` and `jq` (no layer downloads), substitute any name and architecture in the table.

```sh
name=box
arch=amd64
image=ghcr.io/link-foundation/$name
digest=$(crane digest --platform "linux/$arch" "$image:2.10.7")
crane manifest "$image@$digest" | jq '[.layers[].size] | add'
curl -fsSL "https://hub.docker.com/v2/repositories/konard/$name/tags/2.10.7" |
  jq --arg arch "$arch" '.images[] | select(.os=="linux" and .architecture==$arch) | {digest,size}'
```

## t3os alpha 0.0.4

[Release](https://github.com/pingdotgg/t3os/releases/tag/v0.0.4) · [source at dcbf156](https://github.com/pingdotgg/t3os/tree/dcbf1566c10c0ebd4874b773055e65405cc8fd53) · [release install test](https://github.com/pingdotgg/t3os/actions/runs/51825577622/job/160222376546)

- [t3os-release.json](t3os-release.json) retains all five asset names, sizes and digests from `gh api repos/pingdotgg/t3os/releases/tags/v0.0.4`. Its VERSION asset identifies the commit above. The release API lists the same five asset names in each of v0.0.1 through v0.0.4.
- [t3os-packages.txt](t3os-packages.txt) is the upstream release's unmodified package data. Fetch with `gh release download v0.0.4 -R pingdotgg/t3os -p t3os-packages.txt`. Columns are binary package, version, source package and source version. [layer.sh](https://github.com/pingdotgg/t3os/blob/v0.0.4/stick/layer.sh#L170-L175) uses `comm -13` on sorted dpkg records before and after the overlay. New versions count, removed and unchanged rows disappear, and first-boot software is absent.
- [ubuntu-iso.txt](ubuntu-iso.txt) pairs HTTP HEAD fields for `ubuntu-26.04-live-server-amd64.iso` with its row in `SHA256SUMS` from the [Ubuntu release directory](https://releases.ubuntu.com/26.04/). The published hash agrees with [build.sh](https://github.com/pingdotgg/t3os/blob/v0.0.4/stick/build.sh#L47-L48). No ISO was downloaded or flashed.
- [t3os-install.txt](t3os-install.txt) contains selected output from `gh run view 51825577622 -R pingdotgg/t3os --log` (job and step prefixes and trailing spaces removed). Use the produced ISO sector count for the image estimate. The separate write count includes padding. [vm-install.sh](https://github.com/pingdotgg/t3os/blob/v0.0.4/tests/vm-install.sh#L178-L219) runs `df -h` and explicitly expects desktop MCP setup to be incomplete at this stage. The two T3 bind mounts share one filesystem.

## Publication search

| Online check on 2026-12-25 | Observation |
| --- | --- |
| Recursive GitHub trees and source search of v0.0.4 and main `645097dae013c8c38349aa93dfb32b1096b6169b` | No Dockerfile, Containerfile or OCI publish step. [Release workflow](https://github.com/pingdotgg/t3os/blob/v0.0.4/.github/workflows/release.yml) builds installer assets. [PR 49](https://github.com/pingdotgg/t3os/pull/49) changes CI and layer construction after the release. |
| `gh search code --repo pingdotgg/t3os docker` | Four hits in the installer README, security guide, firewall rules and firewall test. [PR 18](https://github.com/pingdotgg/t3os/pull/18) explains why Docker was removed from the doctor checklist. |
| `gh search repos --owner pingdotgg t3os` and GitHub repository search for `t3os docker` | Only pingdotgg/t3os for the first query, zero for the second. |
| [Public packages linked to t3os](https://github.com/orgs/pingdotgg/packages?repo_name=t3os) | Zero listed. The package API and anonymous GHCR token request returned 403, which cannot establish absence. |
| Docker Hub `/v2/search/repositories/?query=t3os&page_size=100` and `/v2/repositories/pingdotgg/t3os` | Zero search results and HTTP 404 for the exact name. |

These observations concern official public distribution at this date. They cannot exclude private images, other names or downstream ports.
