---
bump: patch
---

Let nested containers in a box-dind image use memory, CPU and PID limits on cgroup v2 hosts by moving the entrypoint's processes out of the cgroup namespace root before the nested dockerd starts, and log a cgroup preflight that names any controller the outer runtime does not delegate. Set DIND_CGROUP_DELEGATION=off to keep the previous layout.
