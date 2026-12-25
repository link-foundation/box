# box

A Docker container image that contains most popular language runtimes and tools to be reused for multiple software development tasks.

## Overview

This box provides a pre-configured development environment with common language runtimes installed. It is designed to be AI-agnostic and can be used as a base image for various development workflows.

## Included Runtimes & Tools

### Programming Languages
- **Node.js** (current LTS, via NVM) + npm + Bun + Deno
- **Python** (latest stable via pyenv)
- **Go** (latest stable)
- **Rust** (via rustup) + Cargo
- **Java** (current LTS — Eclipse Temurin via SDKMAN)
- **Kotlin** (via SDKMAN)
- **PHP** (latest stable via Homebrew)
- **Perl** (latest stable via Perlbrew)
- **Ruby** (latest stable via rbenv)
- **Swift** (latest release with an Ubuntu 24.04 toolchain)
- **R** (latest stable, from CRAN)
- **.NET SDK** (newest LTS channel available in the archive)
- **Assembly** (GNU Assembler, NASM, LLVM-MC, FASM)

No runtime version is hardcoded: each one is resolved from its upstream release
feed while the image is built (override with `NODE_VERSION`, `JAVA_VERSION`,
`DOTNET_CHANNEL`, `SWIFT_VERSION`, … for a reproducible build), and every image
carries exactly one version per language. See
[`docs/case-studies/issue-112/CASE-STUDY.md`](docs/case-studies/issue-112/CASE-STUDY.md).

### Theorem Provers
- **Lean** (via elan)
- **Rocq/Coq** (via opam)

### Build Tools
- **CMake**
- **Make**
- **GCC/G++**
- **Clang/Clang++**
- **LLVM**
- **LLD Linker**

### Development Tools
- **Git**
- **GitHub CLI (gh)**
- **Homebrew**
- **file** (file type and MIME detection for attachment validation)

## Modular Architecture

The box is split into modular components, allowing you to use only what you need:

```
JS box (konard/box-js)
  └─ Essentials box (konard/box-essentials)
       ├─ box-python     (built in parallel)
       ├─ box-go         (built in parallel)
       ├─ box-rust       (built in parallel)
       ├─ box-java       (built in parallel)
       ├─ box-kotlin     (built in parallel)
       ├─ box-ruby       (built in parallel)
       ├─ box-php        (built in parallel)
       ├─ box-perl       (built in parallel)
       ├─ box-swift      (built in parallel)
       ├─ box-lean       (built in parallel)
       └─ box-rocq       (built in parallel)
            └─ Full box (konard/box) ← merges all via COPY --from

dind-box variants (issue #80, Docker-in-Docker):
  Any of the boxes above also has a "dind" sibling that adds a working
  Docker Engine on top of the source image:

    konard/box-js          → konard/box-js-dind
    konard/box-essentials  → konard/box-essentials-dind
    konard/box-<language>  → konard/box-<language>-dind
    konard/box (full)      → konard/box-dind
```

| Image | Description | Base Image |
|-------|-------------|------------|
| `konard/box` | Full box (all languages) | Assembled from all language images |
| `konard/box-essentials` | Essentials (git identity tools) | Built on JS box |
| `konard/box-js` | JavaScript only | Ubuntu 24.04 |
| `konard/box-python` | Python (pyenv) | Built on essentials |
| `konard/box-go` | Go (latest stable) | Built on essentials |
| `konard/box-rust` | Rust (rustup + cargo) | Built on essentials |
| `konard/box-java` | Java LTS (SDKMAN + Temurin) | Built on essentials |
| `konard/box-kotlin` | Kotlin (SDKMAN) | Built on essentials |
| `konard/box-ruby` | Ruby (rbenv) | Built on essentials |
| `konard/box-php` | PHP (Homebrew) | Built on essentials |
| `konard/box-perl` | Perl (Perlbrew) | Built on essentials |
| `konard/box-swift` | Swift 6.x | Built on essentials |
| `konard/box-lean` | Lean (elan) | Built on essentials |
| `konard/box-rocq` | Rocq/Coq (Opam) | Built on essentials |
| `konard/box-dind` | Full box + Docker-in-Docker (issue #80) | Layered on Full box |
| `konard/box-<lang>-dind` | Any language box + Docker-in-Docker (issue #80) | Layered on each language box |

### Installing Ubuntu packages in downstream images

When all packages come from Ubuntu, use `apt_get_ubuntu` for **both** the
refresh and the install. This keeps a CRAN mirror sync or another optional
repository outage from blocking the build, including in `box-dind`.

```dockerfile
FROM ghcr.io/link-foundation/box-dind:latest
USER root
RUN bash -c 'source /usr/local/share/box/common.sh && \
    apt_get_ubuntu update && \
    apt_get_ubuntu install -y --no-install-recommends tesseract-ocr && \
    rm -rf /var/lib/apt/lists/*'
USER box
```

The Bash helper reads only `/etc/apt/sources.list.d/ubuntu.sources` and keeps
APT's signature and hash checks. It leaves source files unchanged. To update
R from CRAN, use ordinary `apt-get update && apt-get install -y --only-upgrade r-base`
as root when the mirror is healthy.

### Per-Language Install Scripts & Dockerfiles

Each language has its own standalone `install.sh` and `Dockerfile` under `ubuntu/24.04/<language>/`:

| Language | Directory | Key Tools |
|----------|-----------|-----------|
| JavaScript/TypeScript | `ubuntu/24.04/js/` | NVM, Node.js (LTS), Bun, Deno, npm |
| Python | `ubuntu/24.04/python/` | Pyenv, latest stable Python |
| Go | `ubuntu/24.04/go/` | Latest stable Go |
| Rust | `ubuntu/24.04/rust/` | rustup, Cargo |
| Java | `ubuntu/24.04/java/` | SDKMAN, Eclipse Temurin (LTS) |
| Kotlin | `ubuntu/24.04/kotlin/` | SDKMAN, Kotlin |
| .NET | `ubuntu/24.04/dotnet/` | .NET SDK (LTS channel) |
| R | `ubuntu/24.04/r/` | R base (CRAN) |
| Ruby | `ubuntu/24.04/ruby/` | rbenv, latest stable Ruby |
| PHP | `ubuntu/24.04/php/` | Homebrew, latest stable PHP |
| Perl | `ubuntu/24.04/perl/` | Perlbrew, latest Perl |
| Swift | `ubuntu/24.04/swift/` | Swift 6.x |
| Lean | `ubuntu/24.04/lean/` | elan, Lean prover |
| Rocq/Coq | `ubuntu/24.04/rocq/` | Opam, Rocq prover |
| C/C++ | `ubuntu/24.04/cpp/` | CMake, Clang, LLVM, LLD |
| Assembly | `ubuntu/24.04/assembly/` | NASM, FASM (x86_64) |
| Docker-in-Docker | `ubuntu/24.04/dind/` | Docker CE, Buildx, Compose, dockerd entrypoint (issue #80) |

Each install script can be run standalone on Ubuntu 24.04:

```bash
# Install just Go on your Ubuntu 24.04 system
curl -fsSL https://raw.githubusercontent.com/link-foundation/box/main/ubuntu/24.04/go/install.sh | bash
```

## Docker Images

> **Which registry carries which version.** GitHub Container Registry is the
> registry of record: it is written with each run's own `GITHUB_TOKEN`, which
> cannot expire. Docker Hub is a mirror of it. Measured anonymously on
> 2026-09-08, every `ghcr.io/link-foundation/...` reference in the tables below
> carries both architectures at `2.7.0` and at `latest`; on Docker Hub, `2.7.0`
> reached only `konard/box`, and it reached it **linux/amd64 only** — which
> also overwrote `konard/box:latest`, so that one tag does not run on arm64
> today. The other `konard/...:latest` tags are the pre-`2.7.0` images and are
> still multi-arch. Issue #119 is why; the next release repairs the mirror, and
> a release that repeats it now fails.
>
> The tables below head that column "Tag" rather than "Multi-arch", because a
> heading cannot notice the release where it stopped being true. What a given
> release actually published is measured anonymously, per registry and per
> architecture, and printed in that release's notes. See [`docs/RELEASING.md`](docs/RELEASING.md)
> for the credential runbook,
> [`docs/case-studies/issue-117/CASE-STUDY.md`](docs/case-studies/issue-117/CASE-STUDY.md)
> for how a release reached nobody under a green check, and
> [`docs/case-studies/issue-119/CASE-STUDY.md`](docs/case-studies/issue-119/CASE-STUDY.md)
> for how the next one reached half of them.

### Docker Hub - Combo Boxes

| Image | Tag | AMD64 | ARM64 |
|-------|-----|-------|-------|
| Full Box | [`konard/box:latest`](https://hub.docker.com/r/konard/box/tags?name=latest) | [`latest-amd64`](https://hub.docker.com/r/konard/box/tags?name=latest-amd64) | [`latest-arm64`](https://hub.docker.com/r/konard/box/tags?name=latest-arm64) |
| Essentials | [`konard/box-essentials:latest`](https://hub.docker.com/r/konard/box-essentials/tags?name=latest) | [`latest-amd64`](https://hub.docker.com/r/konard/box-essentials/tags?name=latest-amd64) | [`latest-arm64`](https://hub.docker.com/r/konard/box-essentials/tags?name=latest-arm64) |
| JS | [`konard/box-js:latest`](https://hub.docker.com/r/konard/box-js/tags?name=latest) | [`latest-amd64`](https://hub.docker.com/r/konard/box-js/tags?name=latest-amd64) | [`latest-arm64`](https://hub.docker.com/r/konard/box-js/tags?name=latest-arm64) |

### Docker Hub - Language Boxes

| Language | Tag | AMD64 | ARM64 |
|----------|-----|-------|-------|
| Python | [`konard/box-python:latest`](https://hub.docker.com/r/konard/box-python/tags?name=latest) | [`latest-amd64`](https://hub.docker.com/r/konard/box-python/tags?name=latest-amd64) | [`latest-arm64`](https://hub.docker.com/r/konard/box-python/tags?name=latest-arm64) |
| Go | [`konard/box-go:latest`](https://hub.docker.com/r/konard/box-go/tags?name=latest) | [`latest-amd64`](https://hub.docker.com/r/konard/box-go/tags?name=latest-amd64) | [`latest-arm64`](https://hub.docker.com/r/konard/box-go/tags?name=latest-arm64) |
| Rust | [`konard/box-rust:latest`](https://hub.docker.com/r/konard/box-rust/tags?name=latest) | [`latest-amd64`](https://hub.docker.com/r/konard/box-rust/tags?name=latest-amd64) | [`latest-arm64`](https://hub.docker.com/r/konard/box-rust/tags?name=latest-arm64) |
| Java | [`konard/box-java:latest`](https://hub.docker.com/r/konard/box-java/tags?name=latest) | [`latest-amd64`](https://hub.docker.com/r/konard/box-java/tags?name=latest-amd64) | [`latest-arm64`](https://hub.docker.com/r/konard/box-java/tags?name=latest-arm64) |
| Kotlin | [`konard/box-kotlin:latest`](https://hub.docker.com/r/konard/box-kotlin/tags?name=latest) | [`latest-amd64`](https://hub.docker.com/r/konard/box-kotlin/tags?name=latest-amd64) | [`latest-arm64`](https://hub.docker.com/r/konard/box-kotlin/tags?name=latest-arm64) |
| Ruby | [`konard/box-ruby:latest`](https://hub.docker.com/r/konard/box-ruby/tags?name=latest) | [`latest-amd64`](https://hub.docker.com/r/konard/box-ruby/tags?name=latest-amd64) | [`latest-arm64`](https://hub.docker.com/r/konard/box-ruby/tags?name=latest-arm64) |
| PHP | [`konard/box-php:latest`](https://hub.docker.com/r/konard/box-php/tags?name=latest) | [`latest-amd64`](https://hub.docker.com/r/konard/box-php/tags?name=latest-amd64) | [`latest-arm64`](https://hub.docker.com/r/konard/box-php/tags?name=latest-arm64) |
| Perl | [`konard/box-perl:latest`](https://hub.docker.com/r/konard/box-perl/tags?name=latest) | [`latest-amd64`](https://hub.docker.com/r/konard/box-perl/tags?name=latest-amd64) | [`latest-arm64`](https://hub.docker.com/r/konard/box-perl/tags?name=latest-arm64) |
| Swift | [`konard/box-swift:latest`](https://hub.docker.com/r/konard/box-swift/tags?name=latest) | [`latest-amd64`](https://hub.docker.com/r/konard/box-swift/tags?name=latest-amd64) | [`latest-arm64`](https://hub.docker.com/r/konard/box-swift/tags?name=latest-arm64) |
| Lean | [`konard/box-lean:latest`](https://hub.docker.com/r/konard/box-lean/tags?name=latest) | [`latest-amd64`](https://hub.docker.com/r/konard/box-lean/tags?name=latest-amd64) | [`latest-arm64`](https://hub.docker.com/r/konard/box-lean/tags?name=latest-arm64) |
| Rocq | [`konard/box-rocq:latest`](https://hub.docker.com/r/konard/box-rocq/tags?name=latest) | [`latest-amd64`](https://hub.docker.com/r/konard/box-rocq/tags?name=latest-amd64) | [`latest-arm64`](https://hub.docker.com/r/konard/box-rocq/tags?name=latest-arm64) |

### Docker Hub - dind-box (Docker-in-Docker variants, issue #80)

Each row below has the same toolchain as its non-dind sibling **plus** a working Docker Engine (Docker CLI + dockerd + containerd + Buildx + Compose v2). The default is nested Docker-in-Docker — each container has its own daemon, so `docker ps -a` from inside the container only lists containers it created. See the [security model](#docker-in-docker-security-model) section below, the [dind usage guide](docs/dind/USAGE.md), and [docs/case-studies/issue-80](docs/case-studies/issue-80/CASE-STUDY.md).

| Image | Tag | AMD64 | ARM64 |
|-------|-----|-------|-------|
| Full + dind | [`konard/box-dind:latest`](https://hub.docker.com/r/konard/box-dind/tags?name=latest) | [`latest-amd64`](https://hub.docker.com/r/konard/box-dind/tags?name=latest-amd64) | [`latest-arm64`](https://hub.docker.com/r/konard/box-dind/tags?name=latest-arm64) |
| Essentials + dind | [`konard/box-essentials-dind:latest`](https://hub.docker.com/r/konard/box-essentials-dind/tags?name=latest) | [`latest-amd64`](https://hub.docker.com/r/konard/box-essentials-dind/tags?name=latest-amd64) | [`latest-arm64`](https://hub.docker.com/r/konard/box-essentials-dind/tags?name=latest-arm64) |
| JS + dind | [`konard/box-js-dind:latest`](https://hub.docker.com/r/konard/box-js-dind/tags?name=latest) | [`latest-amd64`](https://hub.docker.com/r/konard/box-js-dind/tags?name=latest-amd64) | [`latest-arm64`](https://hub.docker.com/r/konard/box-js-dind/tags?name=latest-arm64) |
| Python + dind | [`konard/box-python-dind:latest`](https://hub.docker.com/r/konard/box-python-dind/tags?name=latest) | [`latest-amd64`](https://hub.docker.com/r/konard/box-python-dind/tags?name=latest-amd64) | [`latest-arm64`](https://hub.docker.com/r/konard/box-python-dind/tags?name=latest-arm64) |
| Go + dind | [`konard/box-go-dind:latest`](https://hub.docker.com/r/konard/box-go-dind/tags?name=latest) | [`latest-amd64`](https://hub.docker.com/r/konard/box-go-dind/tags?name=latest-amd64) | [`latest-arm64`](https://hub.docker.com/r/konard/box-go-dind/tags?name=latest-arm64) |
| Rust + dind | [`konard/box-rust-dind:latest`](https://hub.docker.com/r/konard/box-rust-dind/tags?name=latest) | [`latest-amd64`](https://hub.docker.com/r/konard/box-rust-dind/tags?name=latest-amd64) | [`latest-arm64`](https://hub.docker.com/r/konard/box-rust-dind/tags?name=latest-arm64) |
| Java + dind | [`konard/box-java-dind:latest`](https://hub.docker.com/r/konard/box-java-dind/tags?name=latest) | [`latest-amd64`](https://hub.docker.com/r/konard/box-java-dind/tags?name=latest-amd64) | [`latest-arm64`](https://hub.docker.com/r/konard/box-java-dind/tags?name=latest-arm64) |
| Kotlin + dind | [`konard/box-kotlin-dind:latest`](https://hub.docker.com/r/konard/box-kotlin-dind/tags?name=latest) | [`latest-amd64`](https://hub.docker.com/r/konard/box-kotlin-dind/tags?name=latest-amd64) | [`latest-arm64`](https://hub.docker.com/r/konard/box-kotlin-dind/tags?name=latest-arm64) |
| Ruby + dind | [`konard/box-ruby-dind:latest`](https://hub.docker.com/r/konard/box-ruby-dind/tags?name=latest) | [`latest-amd64`](https://hub.docker.com/r/konard/box-ruby-dind/tags?name=latest-amd64) | [`latest-arm64`](https://hub.docker.com/r/konard/box-ruby-dind/tags?name=latest-arm64) |
| PHP + dind | [`konard/box-php-dind:latest`](https://hub.docker.com/r/konard/box-php-dind/tags?name=latest) | [`latest-amd64`](https://hub.docker.com/r/konard/box-php-dind/tags?name=latest-amd64) | [`latest-arm64`](https://hub.docker.com/r/konard/box-php-dind/tags?name=latest-arm64) |
| Perl + dind | [`konard/box-perl-dind:latest`](https://hub.docker.com/r/konard/box-perl-dind/tags?name=latest) | [`latest-amd64`](https://hub.docker.com/r/konard/box-perl-dind/tags?name=latest-amd64) | [`latest-arm64`](https://hub.docker.com/r/konard/box-perl-dind/tags?name=latest-arm64) |
| Swift + dind | [`konard/box-swift-dind:latest`](https://hub.docker.com/r/konard/box-swift-dind/tags?name=latest) | [`latest-amd64`](https://hub.docker.com/r/konard/box-swift-dind/tags?name=latest-amd64) | [`latest-arm64`](https://hub.docker.com/r/konard/box-swift-dind/tags?name=latest-arm64) |
| Lean + dind | [`konard/box-lean-dind:latest`](https://hub.docker.com/r/konard/box-lean-dind/tags?name=latest) | [`latest-amd64`](https://hub.docker.com/r/konard/box-lean-dind/tags?name=latest-amd64) | [`latest-arm64`](https://hub.docker.com/r/konard/box-lean-dind/tags?name=latest-arm64) |
| Rocq + dind | [`konard/box-rocq-dind:latest`](https://hub.docker.com/r/konard/box-rocq-dind/tags?name=latest) | [`latest-amd64`](https://hub.docker.com/r/konard/box-rocq-dind/tags?name=latest-amd64) | [`latest-arm64`](https://hub.docker.com/r/konard/box-rocq-dind/tags?name=latest-arm64) |

> **GHCR is the registry of record, and it is populated.** It was not until
> `2.7.0`: the release pushed to both registries in a *single* buildx solve, so
> the expired `DOCKERHUB_TOKEN` failed the whole solve and GHCR received
> nothing. Issue #115 split the two pushes and issue #117 made the packages
> public, and `ghcr.io/link-foundation/box:2.7.0` now pulls anonymously with
> both architectures. The tags below are written as plain names rather than
> links because `github.com/link-foundation/box/pkgs/container/...` 404s for a
> package that has never been pushed, and not every image in the matrix has
> been.
>
> Published packages appear at
> [github.com/orgs/link-foundation/packages](https://github.com/orgs/link-foundation/packages).

### GitHub Container Registry - Combo Boxes

| Image | Tag | AMD64 | ARM64 |
|-------|-----|-------|-------|
| Full Box | `ghcr.io/link-foundation/box:latest` | `latest-amd64` | `latest-arm64` |
| Essentials | `ghcr.io/link-foundation/box-essentials:latest` | `latest-amd64` | `latest-arm64` |
| JS | `ghcr.io/link-foundation/box-js:latest` | `latest-amd64` | `latest-arm64` |

### GitHub Container Registry - Language Boxes

| Language | Tag | AMD64 | ARM64 |
|----------|-----|-------|-------|
| Python | `ghcr.io/link-foundation/box-python:latest` | `latest-amd64` | `latest-arm64` |
| Go | `ghcr.io/link-foundation/box-go:latest` | `latest-amd64` | `latest-arm64` |
| Rust | `ghcr.io/link-foundation/box-rust:latest` | `latest-amd64` | `latest-arm64` |
| Java | `ghcr.io/link-foundation/box-java:latest` | `latest-amd64` | `latest-arm64` |
| Kotlin | `ghcr.io/link-foundation/box-kotlin:latest` | `latest-amd64` | `latest-arm64` |
| Ruby | `ghcr.io/link-foundation/box-ruby:latest` | `latest-amd64` | `latest-arm64` |
| PHP | `ghcr.io/link-foundation/box-php:latest` | `latest-amd64` | `latest-arm64` |
| Perl | `ghcr.io/link-foundation/box-perl:latest` | `latest-amd64` | `latest-arm64` |
| Swift | `ghcr.io/link-foundation/box-swift:latest` | `latest-amd64` | `latest-arm64` |
| Lean | `ghcr.io/link-foundation/box-lean:latest` | `latest-amd64` | `latest-arm64` |
| Rocq | `ghcr.io/link-foundation/box-rocq:latest` | `latest-amd64` | `latest-arm64` |

### GitHub Container Registry - dind-box (Docker-in-Docker variants, issue #80)

| Image | Tag | AMD64 | ARM64 |
|-------|-----|-------|-------|
| Full + dind | `ghcr.io/link-foundation/box-dind:latest` | `latest-amd64` | `latest-arm64` |
| Essentials + dind | `ghcr.io/link-foundation/box-essentials-dind:latest` | `latest-amd64` | `latest-arm64` |
| JS + dind | `ghcr.io/link-foundation/box-js-dind:latest` | `latest-amd64` | `latest-arm64` |
| Python + dind | `ghcr.io/link-foundation/box-python-dind:latest` | `latest-amd64` | `latest-arm64` |
| Go + dind | `ghcr.io/link-foundation/box-go-dind:latest` | `latest-amd64` | `latest-arm64` |
| Rust + dind | `ghcr.io/link-foundation/box-rust-dind:latest` | `latest-amd64` | `latest-arm64` |
| Java + dind | `ghcr.io/link-foundation/box-java-dind:latest` | `latest-amd64` | `latest-arm64` |
| Kotlin + dind | `ghcr.io/link-foundation/box-kotlin-dind:latest` | `latest-amd64` | `latest-arm64` |
| Ruby + dind | `ghcr.io/link-foundation/box-ruby-dind:latest` | `latest-amd64` | `latest-arm64` |
| PHP + dind | `ghcr.io/link-foundation/box-php-dind:latest` | `latest-amd64` | `latest-arm64` |
| Perl + dind | `ghcr.io/link-foundation/box-perl-dind:latest` | `latest-amd64` | `latest-arm64` |
| Swift + dind | `ghcr.io/link-foundation/box-swift-dind:latest` | `latest-amd64` | `latest-arm64` |
| Lean + dind | `ghcr.io/link-foundation/box-lean-dind:latest` | `latest-amd64` | `latest-arm64` |
| Rocq + dind | `ghcr.io/link-foundation/box-rocq-dind:latest` | `latest-amd64` | `latest-arm64` |

### Docker-in-Docker security model

> ⚠️ **dind-box variants ship a Docker daemon and require elevated privileges to run.**
>
> - **Default invocation:** `docker run --privileged konard/box-dind` — the inner `dockerd` needs `CAP_SYS_ADMIN` and access to the kernel's overlay/namespace machinery. Each container has its own daemon, so `docker ps -a` from inside lists only that container's children.
> - **Recommended secure invocation:** [`docker run --runtime=sysbox-runc konard/box-dind`](https://github.com/nestybox/sysbox) — Sysbox is a drop-in OCI runtime that runs system containers without `--privileged` and without exposing host devices.
> - **In the default DinD mode, do NOT bind-mount `/var/run/docker.sock`.** Mounting the host socket at the real runtime path switches the model to Docker-outside-of-Docker, gives the container root on the host ([Quarkslab](https://blog.quarkslab.com/why-is-exposing-the-docker-socket-a-really-bad-idea.html), [OWASP](https://cheatsheetseries.owasp.org/cheatsheets/Docker_Security_Cheat_Sheet.html)), and breaks the per-box `docker ps` scoping property. To reuse host images while staying isolated, mount the socket read-only at the **passthrough** path `/var/run/host-docker.sock` instead (see the next bullet).
> - **Docker-outside-of-Docker (DooD) is a supported opt-in mode**, for trusted workloads that need the host's images/build cache with zero copy and zero extra disk. Select it with `-e DIND_SKIP_DAEMON=1 -v /var/run/docker.sock:/var/run/docker.sock --group-add "$(stat -c '%g' /var/run/docker.sock)"`. It trades away DinD's isolation: the in-container Docker controls the **host** daemon. The `--group-add` is required so the box user can read the host socket; if it is missing, the entrypoint prints the exact GID and `--group-add` value to use. See [Docker-outside-of-Docker (DooD)](docs/dind/USAGE.md#docker-outside-of-docker-dood).
> - **Storage:** the inner daemon writes to `/var/lib/docker` inside the container by default. For persistence, mount a volume: `-v box-dind-data:/var/lib/docker`.
> - **Reusing host images:** the nested daemon starts with an empty image store, so a fresh container re-downloads images the host already has. Seed it explicitly at startup with `DIND_PRELOAD_TARBALL` (mount `docker save` tarballs) or `DIND_PRELOAD_IMAGES` (pull from a registry/mirror); see [Reusing Host Images](docs/dind/USAGE.md#reusing-host-images-preload). For automatic seeding, mount the host socket at `-v /var/run/docker.sock:/var/run/host-docker.sock:ro` — host-image passthrough is on by default and copies the host's **public** images (those re-pullable from a public registry, so no local secrets or private credentials leak) into the inner daemon; `DIND_HOST_PASSTHROUGH=all` passes everything and `=off` disables it. To copy only specific images rather than every public one, set `DIND_HOST_PASSTHROUGH_IMAGES` to a space-separated allowlist of names/globs (e.g. `"konard/hive-mind konard/hive-mind-dind"`), composed with the mode filter. Pin a concrete tag/digest (e.g. `konard/hive-mind-dind:2.0.6`) and the entrypoint verifies the image actually landed in the nested daemon after passthrough — if it did not (forgotten socket mount, host missing that ref, or the mode filter dropped it) it warns loudly instead of falsely reporting "complete", so you are not surprised by a multi-GB re-pull on first run (issue #106). The host socket is mounted at a non-default path and read only at startup to seed images, so the inner daemon keeps its own isolated socket. See [Host-Image Passthrough](docs/dind/USAGE.md#host-image-passthrough-dind_host_passthrough).
> - **Usage examples:** see [`docs/dind/USAGE.md`](docs/dind/USAGE.md). Its examples are backed by executable tests under `tests/dind/`.

See [docs/case-studies/issue-80/CASE-STUDY.md](docs/case-studies/issue-80/CASE-STUDY.md) for the full design and threat model.

## Usage

### Quick Start

Pull multi-arch (auto-selects your platform):
```bash
docker pull konard/box:latest
```

Pull specific architecture:
```bash
# AMD64
docker pull konard/box:latest-amd64

# ARM64 (Apple Silicon, Raspberry Pi, etc.)
docker pull konard/box:latest-arm64
```

Pull from GHCR:
```bash
docker pull ghcr.io/link-foundation/box:latest
```

### Run interactively

```bash
docker run -it ghcr.io/link-foundation/box:latest
```

### Use as base image

```dockerfile
FROM ghcr.io/link-foundation/box:latest

# Your additional setup here
COPY . /home/box
RUN npm install
```

### Install npm CLIs at runtime

npm 12 blocks unapproved install scripts. A global install can succeed while
leaving a CLI unusable if its `postinstall` script sets up a native binary.
Box ships an approval for `@anthropic-ai/claude-code` in the `box` user's
`~/.npmrc`, which npm reads even with a custom global prefix.

```bash
npm install --global @anthropic-ai/claude-code
claude --version
```

On older Box images or when using a different npm user config, approve the
script for a single global install with `--allow-scripts`.

```bash
npm install --global --allow-scripts=@anthropic-ai/claude-code @anthropic-ai/claude-code
```

For other trusted CLIs, pass the package names whose scripts npm needs to run
as a comma-separated list. This flag supplies the full list for that install.

### Build locally

```bash
git clone https://github.com/link-foundation/box.git
cd box
docker build -t box .
```

## Architecture Support

The image is built for both `linux/amd64` and `linux/arm64` architectures.

### CI/CD Build Requirements

**IMPORTANT: ARM64 builds MUST use native ARM64 runners.**

| Architecture | Runner | Build Time |
|-------------|--------|------------|
| `linux/amd64` | `ubuntu-latest` | ~5-10 minutes |
| `linux/arm64` | `ubuntu-24.04-arm` (native) | ~30-60 minutes |

Native ARM64 runners provide optimal build performance for compilation-heavy workloads. Emulation would incur a 10-30x performance penalty.

For detailed analysis, see [Case Study: Issue #7](docs/case-studies/issue-7/README.md).

## Environment

The container runs as the `box` user with home directory at `/home/box`. All language runtimes are installed in user-local directories under `/home/box`:

- Node.js: `~/.nvm`
- Python: `~/.pyenv`
- Go: `~/.go`
- Rust: `~/.cargo`
- Java/Kotlin: `~/.sdkman`
- Ruby: `~/.rbenv`
- Swift: `~/.swift`
- Lean: `~/.elan`
- Perl: `~/.perl5`
- OCaml/Rocq: `~/.opam`

<!-- COMPONENT_SIZES_START -->
## Component Sizes

_Last updated: 2026-12-19T12:53:27Z_

**Total installation size: 13209.0 MB**

| Component | Category | Size (MB) |
|-----------|----------|-----------|
| Swift 6.x | Runtime | 3717.91 |
| Lean (via elan) | Runtime | 3547.91 |
| Opam + Rocq/Coq | Runtime | 1030.98 |
| PHP (via Homebrew) | Runtime | 965.48 |
| Rust (via rustup) | Runtime | 674.35 |
| .NET SDK 10.0 | Runtime | 636.81 |
| SDKMAN + Java 25 | Runtime | 465.37 |
| Pyenv + Python (latest) | Runtime | 437.81 |
| Perlbrew + Perl (latest) | Runtime | 372.03 |
| NVM + Node.js 26 | Runtime | 314.0 |
| Go (latest) | Runtime | 296.26 |
| Kotlin (via SDKMAN) | Runtime | 191.1 |
| rbenv + Ruby (latest) | Runtime | 175.43 |
| Bun | Runtime | 159.22 |
| R Language | Runtime | 131.67 |
| Deno | Runtime | 100.51 |
| C/C++ Tools (CMake, Clang, LLVM, LLD) | Build Tools | 58.81 |
| Assembly Tools (NASM, FASM) | Build Tools | 3.92 |
| GitLab CLI | Development Tools | 29.19 |
| gh-setup-git-identity | Development Tools | 6.23 |
| glab-setup-git-identity | Development Tools | 4.42 |
| GitHub CLI | Development Tools | 0.41 |
| Homebrew | Package Manager | 222.16 |
| Python Build Dependencies | Dependencies | 48.61 |
| Bubblewrap | Dependencies | 0.2 |
| Ruby Build Dependencies | Dependencies | 0.0 |
| Essential Tools | System | 1.79 |

_Note: Sizes are measured after cleanup and may vary based on system state and package versions._

<!-- COMPONENT_SIZES_END -->

## Releasing

Releases are produced by `.github/workflows/release.yml`, which builds and pushes images to **both** the GitHub Container Registry (GHCR) and Docker Hub.

That workflow is the entry point; the builds themselves live in one reusable
workflow per image family, called with `uses:` (issue #115):

| Workflow | Builds |
|---|---|
| `.github/workflows/release.yml` | change detection, version and changeset checks, the five family calls, the GitHub Release |
| `.github/workflows/pr-tests.yml` | the pull-request test tier |
| `.github/workflows/release-js.yml` | `box-js` |
| `.github/workflows/release-essentials.yml` | `box-essentials` |
| `.github/workflows/release-languages.yml` | the per-language images |
| `.github/workflows/release-full.yml` | the full box |
| `.github/workflows/release-dind.yml` | the Docker-in-Docker variants |

`bash scripts/ci/list-release-workflows.sh` prints that list from the `uses:`
graph, and `--job <id>` answers which file defines a given job.

The workflow uses two sets of credentials:

| Registry | Credential | Source |
|---|---|---|
| `ghcr.io` | `GITHUB_TOKEN` | Auto-provisioned by GitHub Actions; no rotation required. |
| `docker.io` | `secrets.DOCKERHUB_USERNAME` + `secrets.DOCKERHUB_TOKEN` | Configured at https://github.com/link-foundation/box/settings/secrets/actions. The `DOCKERHUB_TOKEN` is a Docker Hub Personal Access Token (PAT). |

### Rotating the Docker Hub PAT

A missing or rejected required token stops publication on `main` **before the version bump or image builds**. If Docker Hub reports an expired token, create a replacement with **Read & Write** access for the configured username and update the `DOCKERHUB_TOKEN` Actions secret. Follow [the release runbook](docs/RELEASING.md) to retry. PR checks and manual `build-only` runs need no publishing credentials.

## Documentation

- [ARCHITECTURE.md](ARCHITECTURE.md) - System architecture and design decisions
- [REQUIREMENTS.md](REQUIREMENTS.md) - Project requirements and constraints
- [docs/RELEASING.md](docs/RELEASING.md) - Release credentials, trusted publishing, and package visibility
- [docs/LOCAL-CHECKS.md](docs/LOCAL-CHECKS.md) - Running CI's gates locally, and the pre-commit hook
- [Box and t3os](docs/case-studies/issue-149/CASE-STUDY.md) - Image sizes, installed tools and choosing an environment for agent work
- [docs/case-studies/](docs/case-studies/) - Case studies and incident analysis

## License

MIT License - see [LICENSE](LICENSE) for details.
