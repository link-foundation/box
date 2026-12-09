# Issue #139 evidence: resource-limited nested Docker on cgroup v2

These logs come from a cgroup v2 host (kernel 6.8, Docker Engine 29.10.1 as the outer daemon). The box ran with `--privileged`, which gives it a private cgroup namespace. The outer daemon itself runs nested, and fuse-overlayfs cannot create `/dev/shm` at that depth, so every run sets `DIND_STORAGE_DRIVER=vfs`. That storage problem is separate from this issue, as the issue notes for VFS. Download progress lines are removed.

Two images were tested:

- **`konard/box-js-dind:2.10.2`** is the published image. It has the same dind entrypoint as the `konard/box-dind:2.10.2` image named in the issue, but is a 1.8 GB pull instead of 6.9 GB.
- **`box-dind-issue139-candidate`** is built by `experiments/issue-139/build-candidate.sh`. It is the 2.10.2 image plus this branch's `dind-entrypoint.sh`, the `box-dind-cgroup-setup` helper and its sudoers line. The helper runs as `box` through sudo, as in the real image.

| Log | Command | Result |
| --- | --- | --- |
| [before-2.10.2.log](before-2.10.2.log) | `DIND_STORAGE_DRIVER=vfs DIND_IMAGE=konard/box-js-dind:2.10.2 EXPECT=fail bash experiments/reproduce-issue139-cgroup-domain-invalid.sh` | Both runs exit 125 with `cannot enter cgroupv2 "/sys/fs/cgroup/docker" with domain controllers -- it is in an invalid state`. The published image ignores `DIND_CGROUP_DELEGATION`. |
| [candidate.log](candidate.log) | `DIND_STORAGE_DRIVER=vfs DIND_IMAGE=box-dind-issue139-candidate bash experiments/reproduce-issue139-cgroup-domain-invalid.sh` | With `DIND_CGROUP_DELEGATION=off`, the preflight warns that 3 processes stay in the namespace root, and the run fails with the issue's error. With the default, the processes move to `/sys/fs/cgroup/init` and the nested container prints `nested-ok`, `536870912`, `100000 100000` and `256`. |
| [example-candidate.log](example-candidate.log) | `DIND_IMAGE=box-dind-issue139-candidate DIND_RUNTIME_FLAG="--privileged -e DIND_STORAGE_DRIVER=vfs" tests/dind/example-resource-limits.sh` | Passes through both `docker exec` and a one-shot `docker run`. The limits are enforced: `memory.max=536870912`, `memory.swap.max=0`, `cpu.max=100000 100000` and `pids.max=256`. |
| [example-2.10.2.log](example-2.10.2.log) | The same example against `konard/box-js-dind:2.10.2` | Fails. The image has no delegation step. |
| [cgroupns-host.log](cgroupns-host.log) | Candidate run with `--cgroupns=host` | The helper sees it is not at the root of a private cgroup namespace and changes nothing. |

The candidate overlays today's entrypoint on the 2.10.2 sudoers file. That file predates the issue #133 `rm -fv` pid-file entries, so `example-candidate.log` shows two `Cannot remove stale ... pid` warnings. An image built from `ubuntu/24.04/dind/Dockerfile` installs both entries.

`tests/dind/example-basic-docker-ps.sh`, `example-live-restore.sh`, `example-commit-cycle.sh` and `example-sudoers-extension.sh` also passed against the candidate.
