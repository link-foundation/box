#!/usr/bin/env bash
# Reproduce issue #139 and show the fix, with the exact nested command from the
# issue: a one-shot privileged box runs a nested container with memory, CPU and
# PID limits.
#
#   1. DIND_CGROUP_DELEGATION=off keeps the pre-fix cgroup layout and must fail
#      with 'cannot enter cgroupv2 "/sys/fs/cgroup/docker" with domain
#      controllers -- it is in an invalid state' (exit 125), as 2.10.2 does;
#   2. the default must run the container with the limits applied.
#
# Needs docker that can start --privileged containers on a cgroup v2 host.
# Usage: DIND_IMAGE=<box-dind image> bash experiments/reproduce-issue139-cgroup-domain-invalid.sh
# (experiments/issue-139/build-candidate.sh builds such an image from a
# published one.) Pass DIND_IMAGE=konard/box-dind:2.10.2 with EXPECT=fail to
# show that the published image fails by default. Set DIND_STORAGE_DRIVER
# (for example vfs) where the nested storage driver cannot start, which is
# independent of this issue.
set -uo pipefail

: "${DIND_IMAGE:?set DIND_IMAGE to a box-dind image}"
: "${EXPECT:=fix}"
extra=()
if [ -n "${DIND_STORAGE_DRIVER:-}" ]; then
  extra=(-e DIND_STORAGE_DRIVER="$DIND_STORAGE_DRIVER")
fi
inner='bash:5.3.20-alpine3.24@sha256:589adbc588d8ef3c1ec3c68333faf4baf5dccb65d3cb50f6cf3d78cad2d6e1b0'

# shellcheck disable=SC2016 # expanded by the shell inside the box
nested='docker run --rm --network none --cap-drop ALL --security-opt no-new-privileges \
  --memory 512m --memory-swap 512m --cpus 1 --pids-limit 256 "$1" \
  bash -c "printf nested-ok\\\\n; cat /sys/fs/cgroup/memory.max /sys/fs/cgroup/cpu.max /sys/fs/cgroup/pids.max"'

# run_case LABEL DELEGATION -> prints the box's output, returns docker's status
run_case() {
  echo "=== $1 (DIND_CGROUP_DELEGATION=$2) ==="
  docker run --rm --privileged -e DIND_HOST_PASSTHROUGH=off -e DIND_CGROUP_DELEGATION="$2" \
    "${extra[@]}" "$DIND_IMAGE" bash -lc "$nested" nested "$inner" 2>&1
  local status=$?
  echo "=== $1 exit status: $status ==="
  return "$status"
}

before="$(run_case before off)"
before_status=$?
printf '%s\n' "$before"
after="$(run_case after auto)"
after_status=$?
printf '%s\n' "$after"

reproduced=0
case "$before" in *"it is in an invalid state"*) [ "$before_status" -ne 0 ] && reproduced=1 ;; esac

case "$EXPECT" in
  fail)
    # A published image without the fix ignores DIND_CGROUP_DELEGATION and
    # fails both times.
    if [ "$reproduced" = 1 ] && [ "$after_status" -ne 0 ]; then
      echo "RESULT: $DIND_IMAGE reproduces issue #139"
      exit 0
    fi
    ;;
  *)
    if [ "$reproduced" = 1 ] && [ "$after_status" -eq 0 ] \
      && grep -q nested-ok <<<"$after" && grep -q '^536870912$' <<<"$after"; then
      echo "RESULT: off reproduces issue #139; the default runs the limited container"
      exit 0
    fi
    ;;
esac
echo "RESULT: unexpected outcome (before=$before_status reproduced=$reproduced after=$after_status)"
exit 1
