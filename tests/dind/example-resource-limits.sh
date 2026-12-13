#!/usr/bin/env bash
# Resource-limited nested containers (issue #139).
#
# On cgroup v2 the box's entrypoint processes start in the root of its private
# cgroup namespace. Unless they leave it, runc cannot hand the memory controller
# to /sys/fs/cgroup/docker and a nested `docker run --memory ...` exits 125 with
# 'cannot enter cgroupv2 "/sys/fs/cgroup/docker" with domain controllers -- it
# is in an invalid state'. This runs the command from the issue in both ways a
# box is used, and checks that the limits are enforced, not just accepted:
#
#   1. a detached box driven through `docker exec`, which also proves exec into
#      the outer container still works once the processes have moved;
#   2. the one-shot `docker run --rm --privileged IMAGE bash -lc ...` form.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=tests/dind/lib.sh
source "$SCRIPT_DIR/lib.sh"

require_docker

# The inner image the issue reproduced with, pinned by digest.
: "${DIND_LIMITS_INNER_IMAGE:=bash:5.3.20-alpine3.24@sha256:589adbc588d8ef3c1ec3c68333faf4baf5dccb65d3cb50f6cf3d78cad2d6e1b0}"

# Runs inside the box as box. Prints the preflight the issue asks for, then the
# limits the nested container actually sees.
# shellcheck disable=SC2016 # expanded by the shell inside the box
nested_script='
  set -eu
  docker_info="$(docker info --format "{{.CgroupVersion}} {{.CgroupDriver}} {{.Driver}}")"
  echo "outer-docker: $docker_info"
  echo "storage-driver=${docker_info##* }"
  for f in cgroup.type cgroup.controllers cgroup.subtree_control; do
    echo "namespace-root $f: $(cat /sys/fs/cgroup/$f 2>/dev/null || echo n/a)"
  done
  echo "entrypoint-cgroup: $(cat /proc/1/cgroup)"
  docker run --rm --network none --cap-drop ALL \
    --security-opt no-new-privileges --memory 512m --memory-swap 512m \
    --cpus 1 --pids-limit 256 "$1" \
    bash -c "set -eu
      memory=\$(cat /sys/fs/cgroup/memory.max)
      echo \"memory.max=\$memory\"
      if [ -f /sys/fs/cgroup/memory.swap.max ]; then
        swap=\$(cat /sys/fs/cgroup/memory.swap.max)
        echo \"memory.swap.max=\$swap\"
      fi
      cpu=\$(cat /sys/fs/cgroup/cpu.max)
      pids=\$(cat /sys/fs/cgroup/pids.max)
      echo \"cpu.max=\$cpu\"
      echo \"pids.max=\$pids\"
      printf \"nested-ok\\n\""
'

# assert_limits LABEL OUTPUT
assert_limits() {
  local label="$1" output="$2" needle
  printf '%s\n' "$output" | sed "s/^/[${label}] /"
  grep -Fxq -- 'nested-ok' <<<"$output" \
    || fail "${label}: the resource-limited nested container did not run"
  if [ -n "${DIND_LIMITS_EXPECT_STORAGE_DRIVER:-}" ]; then
    grep -Fxq -- "storage-driver=${DIND_LIMITS_EXPECT_STORAGE_DRIVER}" <<<"$output" \
      || fail "${label}: expected dockerd to use ${DIND_LIMITS_EXPECT_STORAGE_DRIVER}"
  fi

  set -- 'memory.max=536870912' 'cpu.max=100000 100000' 'pids.max=256'
  # memory.swap.max only exists where the kernel accounts swap.
  if grep -q '^memory\.swap\.max=' <<<"$output"; then
    set -- "$@" 'memory.swap.max=0'
  fi
  for needle in "$@"; do
    grep -Fxq -- "$needle" <<<"$output" \
      || fail "${label}: expected the nested container to be limited by ${needle}"
  done
}

container="${DIND_EXAMPLE_ID}-limits"

log "starting ${DIND_IMAGE} as ${container}"
run_dind_container "$container" -e DIND_HOST_PASSTHROUGH=off
wait_for_inner_docker "$container"
assert_box_exec_user "$container"
cgroup_version="$(docker exec "$container" docker info --format '{{.CgroupVersion}}')"
[ "$cgroup_version" = 2 ] || fail "the limits test requires cgroup v2, but dockerd reported $cgroup_version"

if ! wait_for_logs "$container" "delegated cgroup v2 domain" 5; then
  docker logs "$container" >&2 || true
  fail "expected the entrypoint to delegate a cgroup v2 domain before starting dockerd"
fi
# The preflight names the cgroup driver too, once dockerd is ready.
wait_for_logs "$container" "dockerd cgroup version and driver: 2 " 5 \
  || fail "expected the entrypoint to log the dockerd cgroup driver"

log "running a resource-limited nested container through docker exec"
if ! exec_output="$(docker exec "$container" bash -lc "$nested_script" nested "$DIND_LIMITS_INNER_IMAGE" 2>&1)"; then
  printf '%s\n' "$exec_output" >&2
  docker logs "$container" >&2 || true
  fail "the resource-limited nested container failed under docker exec"
fi
assert_limits exec "$exec_output"

log "running the same command as a one-shot privileged box"
read -r -a runtime_args <<<"$DIND_RUNTIME_FLAG"
if ! run_output="$(docker run --rm "${runtime_args[@]}" -e DIND_HOST_PASSTHROUGH=off \
  "$DIND_IMAGE" bash -lc "$nested_script" nested "$DIND_LIMITS_INNER_IMAGE" 2>&1)"; then
  printf '%s\n' "$run_output" >&2
  fail "the resource-limited nested container failed in a one-shot box"
fi
assert_limits run "$run_output"

log "nested containers run with memory, CPU and PID limits enforced"
