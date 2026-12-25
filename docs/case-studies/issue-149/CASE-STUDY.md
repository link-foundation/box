# Box and t3os for development and agent work

[Issue 149](https://github.com/link-foundation/box/issues/149) · [PR 150](https://github.com/link-foundation/box/pull/150) · [Evidence and reproduction](../../../dev/log/issues/149/pulls/150/README.md)

**Keep Box as the development environment.** For a CI job or an agent working on a repository, start with the smallest Box image that runs the job. All variants already include browser automation. Use full Box when one process needs several toolchains, and add DinD only for jobs that need Docker. A team handing agents an entire spare x86 machine, including remote access and interactive desktops, gets more of that workflow ready-made with t3os.

**No official public t3os Docker image was found on 2026-12-25.** The [release](https://github.com/pingdotgg/t3os/releases/tag/v0.0.4) distributes tools to build a personalized Ubuntu installer and an optional SquashFS package layer. Neither is a runnable OCI image. There is no common ISO to pull. Separately, the [installer documentation](https://github.com/pingdotgg/t3os/blob/v0.0.4/stick/README.md) explicitly excludes Docker from the installed system. An operator can add it later. The [publication search](../../../dev/log/issues/149/pulls/150/README.md#publication-search) covers releases, source, workflows, GitHub Packages and Docker Hub.

The strongest ideas to take from t3os are its read-only health report and the way it gives simultaneous agents separate screens. Keep machine provisioning, agent accounts and unattended updates outside the shared Box images. This study proposes options only.

## What runs where

The snapshot compares [Box 2.10.7](https://github.com/link-foundation/box/releases/tag/v2.10.7) and [t3os alpha 0.0.4](https://github.com/pingdotgg/t3os/tree/v0.0.4). Versioned releases let us match the recipes to actual registry and VM observations. Unreleased changes on either default branch are outside these numbers.

| Decision | Box | t3os |
| --- | --- | --- |
| Unit of deployment | Ubuntu 24.04 userspace on a container host. Pull from GHCR or the Docker Hub mirror. | Ubuntu 26.04 Server on a dedicated PC or VM. Build on a Mac or Linux machine, flash USB or attach the ISO to a VM. Installation repartitions the target. |
| Hardware | Linux amd64 and arm64 for every published variant. Host supplies the kernel and devices. | Intel/AMD x86-64. The release VM booted Linux 7.3.0-23 and retained 7.0.0-56. Includes firmware, network and power-management choices. |
| Start and recovery | Start a shell or command as `box`. Replace the container from a pinned digest. Keep projects and state in explicitly managed mounts. | Unattended install, networked first boot, reboot and SSH setup. Steps record completion for retry. A watchdog and systemd services keep the machine available. |
| Concurrent work | Use one container and workspace per job. Set limits and choose mounts at launch. A browser can run headless or under Xvfb. | A session gets an X display on demand via desktop MCP. Its apps close with the session. Desktop-launched apps have a per-screen 6 GB memory and 1 GB swap limit. Sessions share the user and files. |
| Access and trust | No fleet login service required. The user has sudo access inside the container. Privileged DinD and mounting a host Docker socket expand trust to the host. | Key-based SSH, optional Tailscale, T3 Code pairing and VNC. Agents share credentials and passwordless sudo on the PC. The disk is unencrypted. The installer can contain host and network secrets. |
| Data and privacy | Choose what to mount and inject per run. A writable mount can survive deletion of the container. | Persistent home and separate T3 data volume when space allows. One install-completion ping by default, disabled with `T3OS_INSTALL_PING=0`. Tools have their own policies. |
| Upgrades | Rebuild and publish new images. Reuse an old digest for the old filesystem. Stable or latest channels at build time can move. | Hourly Claude Code and Codex updates, daily security and selected package updates. T3 Code and the owner-approved t3os update have separate paths. File backups cannot undo package upgrades. |
| Verification | Release smoke tests, architecture and anonymous publication checks. | VM install, boot, service and storage assertions, plus local and SSH doctor probes. Real hardware, sign-in and remote desktop setup need separate validation. |
| Project licensing | [Public domain dedication](../../../LICENSE) | [MIT](https://github.com/pingdotgg/t3os/blob/v0.0.4/LICENSE). Both projects include software with its own licenses. |

Sources include the [Box entrypoint](https://github.com/link-foundation/box/blob/v2.10.7/scripts/entrypoint.sh), [DinD modes](https://github.com/link-foundation/box/blob/v2.10.7/docs/dind/USAGE.md), [t3os security model](https://github.com/pingdotgg/t3os/blob/v0.0.4/docs/security.md), [daily operation](https://github.com/pingdotgg/t3os/blob/v0.0.4/docs/daily-use.md) and [first boot](https://github.com/pingdotgg/t3os/blob/v0.0.4/stick/root/usr/local/sbin/t3os-firstboot). A private display prevents window collisions. It does not isolate files or accounts. For unrelated trust domains use separate machines or VMs and separate credentials.

## Size and contents of every published Box variant

Values are **GiB of compressed layers**, rounded to three decimals. Each row gives two repositories. Append `-dind` to the plain name for the second one. Both use `ghcr.io/link-foundation/` or `konard/` and tag `2.10.7`. The [56 manifest records](../../../dev/log/issues/149/pulls/150/box-images.tsv) agree with Docker Hub byte counts on both architectures. One GiB is 2³⁰ bytes.

| Plain name | Adds to its parent | amd64 | amd64 DinD | arm64 | arm64 DinD |
| --- | --- | ---: | ---: | ---: | ---: |
| box-js | JS runtimes and browsers on Ubuntu | 1.599 | 1.723 | 1.059 | 1.174 |
| box-essentials | Build tools, development headers and Git service CLIs on JS | 2.504 | 2.628 | 1.957 | 2.070 |
| box-python | pyenv, Python and pip | 2.613 | 2.737 | 2.065 | 2.178 |
| box-go | Go toolchain | 2.571 | 2.694 | 2.020 | 2.133 |
| box-rust | rustup, Rust and Cargo | 2.795 | 2.919 | 2.215 | 2.327 |
| box-java | SDKMAN and Java LTS | 2.770 | 2.893 | 2.221 | 2.333 |
| box-kotlin | SDKMAN, Java LTS and Kotlin | 2.940 | 3.063 | 2.391 | 2.504 |
| box-ruby | rbenv and Ruby | 2.552 | 2.675 | 2.004 | 2.117 |
| box-php | PHP via Homebrew with APT fallback | 3.034 | 3.157 | 2.485 | 2.598 |
| box-perl | Perlbrew and Perl | 2.587 | 2.710 | 2.040 | 2.152 |
| box-swift | Swift toolchain | 3.573 | 3.696 | 3.020 | 3.132 |
| box-lean | elan and Lean | 3.306 | 3.429 | 2.765 | 2.877 |
| box-rocq | opam and Rocq/Coq | 2.948 | 3.072 | 2.412 | 2.524 |
| box | Combined toolchains and full-only tools | 6.619 | 6.742 | 6.019 | 6.132 |

Each language image inherits Essentials independently. [Full](https://github.com/link-foundation/box/blob/v2.10.7/Dockerfile) starts from Essentials and copies selected toolchains from the language builds. The standalone install directories for C++, assembly, R and .NET do not imply four additional repositories in this release.

**What drives the size?** The [build history](../../../dev/log/issues/149/pulls/150/box-history.txt) and [layer catalog](../../../dev/log/issues/149/pulls/150/box-layers.tsv) answer three practical questions.

- **Choosing per-job images.** With a shared local content store, the union of Python, Go and Rust blobs is 2.971 GiB on amd64 and 2.386 GiB on arm64. That is 55% and 60% less than the respective full images. These are three environments. A build that invokes all three compilers together still needs a combined environment. Independent CI machines without a shared cache each pay for the common layers.
- **Choosing DinD.** The additional unique blobs cost 126–127 MiB on amd64 and 115–117 MiB on arm64 when rounded to whole MiB. Budget separately for the nested daemon's image store and build cache.
- **Choosing what to optimize.** In full amd64, the JS install step contributes 1.280 GiB and the Swift and Lean copies together contribute 1.870 GiB. The Essentials step installing `acl` and recursively applying permissions contributes another 775 MiB. It accounts for most of the JS-to-Essentials increase. That is a reason to measure how many existing files the permission change copies into a new layer. It is not a measured saving.

## t3os size by stage

| Stage | Observation | Interpretation |
| --- | ---: | --- |
| [Setup archive](../../../dev/log/issues/149/pulls/150/t3os-release.json) | 282,583 bytes | Scripts, configuration and guides |
| [Ubuntu Server amd64 ISO](../../../dev/log/issues/149/pulls/150/ubuntu-iso.txt) | 2,918,598,656 bytes | Base install media |
| Optional package layer | 1,204,457,472 bytes | Compressed additions and updates relative to that specific ISO |
| Three principal downloads | 4,123,338,711 bytes (3.840 GiB) | Cold setup with the layer, before first-boot downloads and excluding small metadata requests |
| [Release VM installer](../../../dev/log/issues/149/pulls/150/t3os-install.txt) | About 3.840 GiB | xorriso produced 2,013,151 sectors of 2,048 bytes. This is the output of the build, so do not add it to the downloads. |
| Release VM after first boot | About 11.2 GiB used | Rounded `df -h` readings of 5.3 GiB on root, 4.7 on home and 1.2 on T3 data, counted once. Excludes swap and any other mounts. |
| [Hardware planning](https://github.com/pingdotgg/t3os/blob/v0.0.4/README.md) | 8 GB RAM, 128 GB target disk, 8 GB USB, about 10 GB free on builder | Upstream guidance for a spare PC. These are capacities rather than measured usage. |

The package layer saves first-boot work. Without it the builder can add kernel packages separately and the target downloads more software. Even with it, first boot checks for updates and fetches browsers and agents. The VM test reached SSH readiness roughly 14 minutes after ISO creation. It used a test configuration without Tailscale enrollment or the final desktop setup. This single run cannot predict end-to-end provisioning time.

For comparison, the [December 19 Box measurement](https://github.com/link-foundation/box/blob/743bb5c89a34e3059ba656303998d0ec334cf05c/data/disk-space-measurements.json) reports 13,209 in `total_size_mb`. The [measurement script](https://github.com/link-foundation/box/blob/743bb5c89a34e3059ba656303998d0ec334cf05c/scripts/measure-disk-space.sh) subtracts two `df --block-size=1M` readings on a runner, giving **12.90 GiB of added usage**. This excludes the runner baseline. The t3os reading includes the guest OS. Neither measures Docker's unpacked storage for the tagged image. Ranking installed footprints by subtracting these numbers would be misleading.

## Software a job can expect

Box versions below come from the [full amd64 release tests](../../../dev/log/issues/149/pulls/150/box-smoke.txt). The [JS installer](https://github.com/link-foundation/box/blob/v2.10.7/ubuntu/24.04/js/install.sh), [Essentials installer](https://github.com/link-foundation/box/blob/v2.10.7/ubuntu/24.04/essentials-box/install.sh) and [DinD installer](https://github.com/link-foundation/box/blob/v2.10.7/ubuntu/24.04/dind/install.sh) establish which tools carry over. A version observed in full is not a pin for an independently built sibling.

The [759 t3os package records](../../../dev/log/issues/149/pulls/150/t3os-packages.txt) are a **delta** from the Ubuntu ISO, including upgrades. They do not count every installed package. The [package groups](https://github.com/pingdotgg/t3os/blob/v0.0.4/stick/root/usr/local/lib/t3os/packages.sh) describe system dependencies. The [user installer](https://github.com/pingdotgg/t3os/blob/v0.0.4/stick/install-linux-user.sh) and first boot add more tools over the network. Some downloads can fail with a warning and versions may drift. The table covers intentionally supplied capabilities, without inferring the absence of transitive packages.

| Workload | Box 2.10.7 | t3os 0.0.4 |
| --- | --- | --- |
| JavaScript | NVM, Node 26.14.0, npm 12.2.3, Bun 1.4.5, Deno 2.9.8 | Vite+ supplies Node/npm/npx. Also fnm, pnpm and Bun. |
| Python | Python image or full includes pyenv, Python 3.15.2 and pip 26.2.2 | System Python, venv, pip, PIL and user-installed uv. Layer has Python 3.14.4. |
| Go, Rust and C/C++ | Go 1.27.4, rustc and Cargo 1.100.1 in full. Essentials brings build-essential. Full has GCC 13.3, CMake 3.28.3, Clang, LLVM and LLD. | Layer has Go 1.26.8, rustc and Cargo 1.93.1, GCC 15.2, build-essential and pkg-config. Includes Electron development dependencies. |
| Other toolchains | Java 25, Kotlin 2.5.0, Ruby 4.0.10, PHP 8.6.0, Perl 5.44.0, Swift 6.4.3, Lean 4.36.0 and Rocq 9.3.0. Full adds .NET SDK 10.0.115, R 4.6.2, NASM, FASM (amd64 only) and bubblewrap. | No equivalent curated set of SDKs and proof assistants. Budget additional setup for these workloads. |
| Source control and shell | Git from JS onward. Essentials adds gh 2.106.0, glab 1.36.0, both identity helpers, file, expect, GNU Screen and ACLs. | Git, Git LFS, gh 2.108.0, delta, lazygit, tig, tmux, jq, ripgrep, fd, btop, file and just. |
| Data, media and profiling | Browser libraries, fonts and codecs in JS. Add task-specific CLI tools downstream. | SQLite, ImageMagick, FFmpeg, yt-dlp, hyperfine, cloc, tokei and ccusage. |
| Web and GUI | Playwright, @playwright/test, @puppeteer/browsers, Xvfb, Chromium, headless shell, Firefox and WebKit. Also Chrome and Edge on amd64. | Chrome and Playwright Chromium, TigerVNC, Openbox, tint2, Xvfb, xdotool, accessibility and desktop MCP tools. |
| Agents | AI-agnostic. The smoke test installs Claude Code in a temporary prefix to exercise npm policy. The image does not ship that installation. | First boot targets Claude Code, Codex, T3 Code and OpenCode. Account setup and pairing are separate. |
| Containers and remote administration | DinD siblings add Engine/CLI, containerd, Buildx, Compose and fuse-overlayfs. Full DinD amd64 reported Docker 29.10.1, Buildx 0.39.1 and Compose 5.8.1. Can also use a trusted host daemon. | OpenSSH server, Avahi, Tailscale, nftables and systemd services. Docker would be an operator addition. |

## Lessons and proposed experiments

The decision depends on the work that fails today. [Box requirements](../../../REQUIREMENTS.md) call for both architectures, non-root execution and keeping agent-specific packages downstream. A machine installer would solve a different deployment problem. None of the following proposals changes this release.

1. **Make failures diagnosable first.** Adapt the idea behind [t3os doctor](https://github.com/pingdotgg/t3os/blob/v0.0.4/bin/t3os-doctor) to the existing [Box smoke checks](../../../scripts/ci/test-box.sh). Select expected tools by variant. Report user, writable workspace, free space, command paths in non-interactive shells and browser launch results in redacted JSON. Keep the probe offline and read-only. Verify a missing required runtime fails, a plain image passes without Docker and the report omits account data. The [t3os VM log](../../../dev/log/issues/149/pulls/150/t3os-install.txt) illustrates why the setup phase matters. Its known missing desktop integration is expected at that stage.
2. **Measure size before trimming tools.** Track per-platform blob changes using [crane](https://github.com/google/go-containerregistry/tree/main/cmd/crane). Compare the current Essentials build against applying ACLs when the JS files are first created. Require identical browser launches and group write access for existing and newly created files on both architectures. Keep the change only if unique compressed bytes and unpacked usage fall. For a fair installed-size experiment use clean amd64 VMs, record disk use before and after the same checkout and browser task, and separate host baseline, image store, guest OS and user caches.
3. **Publish an inventory with each digest.** [Syft](https://github.com/anchore/syft) can catalog an image or filesystem and emit SPDX or CycloneDX. Test one small image and full Box, compare package records with executable versions and record misses for user-managed SDKs. Pair the inventory with smoke results before extending to every platform. This would make changes in bundled tools visible even when the installer uses a moving channel.
4. **Try interactive desktops only where needed.** For browser-only work try [Playwright MCP](https://github.com/microsoft/playwright-mcp) with isolated profiles on existing browsers. For native windows evaluate [desktop-lite](https://github.com/devcontainers/features/tree/main/src/desktop-lite) in a downstream image with [noVNC](https://github.com/novnc/noVNC) for viewing. Use one container and profile per session, authenticated access and no public listener. Run two concurrent jobs, check that each sees only its own windows, then verify cleanup and measure idle memory. A desktop adds little to headless CI.
5. **Keep the host and job independently replaceable.** On a dedicated t3os host, first provision a supported container engine separately. Run a pinned plain Box with a disposable checkout, without the host socket or machine credentials. Compare clone, build, browser test and teardown with a job run directly on that host. Choose this combination only if repeatable toolchains justify the extra storage and the task needs the host's remote workflow. This integration is a proposal and has not been tested.

## Requirement and verification map

| [Request](../../../dev/log/issues/149/pulls/150/issue.json) | Answer and evidence | Decision or proposed plan |
| --- | --- | --- |
| Explain the differences and whether Box is sufficient | Deployment table, lifecycle, trust model and job selection above | Keep the current split. Evaluate health checks and desktop sessions in proposals 1 and 4. |
| Establish Docker availability and alternatives | Release assets, distribution search and installer documentation | Use Box directly for containers. Evaluate host integration separately in proposal 5. |
| Compare size and installed software fully | 28 names × two platforms, layer union, VM readings, release versions and package delta | Choose images per workload. Use proposals 2 and 3 to compare future releases. |
| Research existing tools online and offer solutions | Linked upstream code, releases, test logs and component references | Each proposal specifies a trial and an acceptance check. |
| Keep the work analysis-only in one PR and preserve the data | [Evidence directory](../../../dev/log/issues/149/pulls/150/) and [offline check](../../../experiments/test-issue149-comparison.sh) in PR 150 | Run `bash experiments/test-issue149-comparison.sh` from the repository root. No image, release or workflow changes. |
