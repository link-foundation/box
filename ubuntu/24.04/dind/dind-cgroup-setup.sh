#!/usr/bin/env bash
# box-dind-cgroup-setup - give the nested dockerd a delegated cgroup v2 domain.
#
# Usage:
#   box-dind-cgroup-setup delegate   (root) move this container's processes out
#                                    of the cgroup namespace root into a child
#                                    leaf, then enable every available
#                                    controller on the namespace root
#   box-dind-cgroup-setup report     (any user) print the cgroup preflight and
#                                    name controllers nested limits cannot use
#
# Why (issue #139). On cgroup v2 a privileged box gets a private cgroup
# namespace whose root is the container's own cgroup, and every entrypoint
# process starts *in* that root. When the inner dockerd (cgroupfs driver) runs a
# container with limits, runc creates /sys/fs/cgroup/docker and writes all
# controllers into the root's cgroup.subtree_control. The kernel refuses the
# domain controllers (memory, io, ...) with EBUSY because the root still holds
# processes, so runc retries one controller at a time and only the threaded
# ones (cpuset, cpu, pids) stick. A cgroup with processes and threaded
# controllers enabled is a "thread root", so its new child /docker is created
# as "domain invalid", and runc fails with:
#
#   cannot enter cgroupv2 "/sys/fs/cgroup/docker" with domain controllers --
#   it is in an invalid state
#
# The kernel's "no internal processes" rule is the precondition: only a cgroup
# without processes can hand domain controllers to its children. `delegate`
# establishes it the same way the moby `hack/dind` script used by docker:dind
# does, and `report` explains what is still missing when the outer runtime does
# not delegate a controller at all. See
# https://docs.kernel.org/admin-guide/cgroup-v2.html#no-internal-process-constraint
#
# `docker exec` into the outer container keeps working after the move: runc
# falls back to the cgroup of the container's PID 1 when joining the namespace
# root fails with EBUSY.
#
# Exit status:
#   delegate  0 delegated, 3 not applicable (nothing changed), 1 failed
#   report    0 nested limits can use the required controllers, 1 otherwise
#
# Test-only overrides (sudo resets the environment, so the box user cannot
# redirect the root operation with them):
#   DIND_CGROUP_ROOT                 cgroup v2 mount (default /sys/fs/cgroup)
#   DIND_CGROUP_SELF_FILE            /proc/<pid>/cgroup to read (default
#                                    /proc/self/cgroup)
#   DIND_CGROUP_REQUIRED_CONTROLLERS controllers `report` requires (default
#                                    "cpu memory pids", the ones behind
#                                    --cpus, --memory and --pids-limit)

set -u

CGROUP_ROOT="${DIND_CGROUP_ROOT:-/sys/fs/cgroup}"
SELF_CGROUP_FILE="${DIND_CGROUP_SELF_FILE:-/proc/self/cgroup}"
REQUIRED_CONTROLLERS="${DIND_CGROUP_REQUIRED_CONTROLLERS:-cpu memory pids}"
# The leaf name matches moby's hack/dind, so tooling that knows docker:dind
# recognizes the layout.
LEAF="init"
# Controllers the kernel lets a cgroup with processes enable for its children;
# see the "Threaded" section of the cgroup v2 documentation.
THREADED_CONTROLLERS="cpuset cpu perf_event pids"

log() { printf '[dind-cgroup] %s\n' "$*"; }
warn() { printf '[dind-cgroup] WARN: %s\n' "$*" >&2; }

# Read a cgroup interface file with bash builtins only: `delegate` must not fork
# while it empties the namespace root, or the children would land back in it.
read_cgroup_file() {
  local value
  if [ -r "$1" ]; then
    value="$(<"$1")" 2>/dev/null || value=""
    printf '%s' "${value//$'\n'/ }"
  fi
}

has_word() {
  local word
  for word in $1; do
    [ "$word" = "$2" ] && return 0
  done
  return 1
}

# A threaded cgroup answers reads of cgroup.procs with EOPNOTSUPP; count it as
# empty rather than letting `read` print the error.
count_procs() {
  local count=0 pid
  if [ -r "$1/cgroup.procs" ]; then
    {
      while IFS= read -r pid; do
        [ -n "$pid" ] && count=$((count + 1))
      done <"$1/cgroup.procs"
    } 2>/dev/null
  fi
  printf '%s' "$count"
}

is_cgroup_v2() {
  [ -f "$CGROUP_ROOT/cgroup.controllers" ]
}

# Path of this process inside its cgroup namespace ("/" at the namespace root).
self_cgroup_path() {
  local line
  [ -r "$SELF_CGROUP_FILE" ] || return 1
  while IFS= read -r line; do
    case "$line" in
      0::*)
        printf '%s' "${line#0::}"
        return 0
        ;;
    esac
  done <"$SELF_CGROUP_FILE"
  return 1
}

describe_cgroup() {
  local dir="$1" label="$2"
  local type controllers subtree
  type="$(read_cgroup_file "$dir/cgroup.type")"
  controllers="$(read_cgroup_file "$dir/cgroup.controllers")"
  subtree="$(read_cgroup_file "$dir/cgroup.subtree_control")"
  log "${label} ${dir}: cgroup.type=${type:-<root>} cgroup.controllers=\"${controllers}\" cgroup.subtree_control=\"${subtree}\" processes=$(count_procs "$dir")"
}

# True when DIR holds processes and enables a threaded controller for its
# children. Such a cgroup is a thread root, and a new child of it is "domain
# invalid": exactly the state runc rejects.
is_thread_root() {
  local dir="$1" controller subtree
  [ "$(count_procs "$dir")" -gt 0 ] || return 1
  subtree="$(read_cgroup_file "$dir/cgroup.subtree_control")"
  for controller in $subtree; do
    has_word "$THREADED_CONTROLLERS" "$controller" && return 0
  done
  return 1
}

report() {
  local controllers subtree type self missing_delegated="" missing_enabled=""
  local controller procs status=0

  if ! is_cgroup_v2; then
    log "cgroup v1 or hybrid hierarchy at ${CGROUP_ROOT} (no cgroup.controllers); nothing to delegate"
    return 0
  fi

  self="$(self_cgroup_path || true)"
  log "cgroup v2; this process is in cgroup '${self:-unknown}' of its namespace"
  describe_cgroup "$CGROUP_ROOT" "namespace root"
  [ -d "$CGROUP_ROOT/$LEAF" ] && describe_cgroup "$CGROUP_ROOT/$LEAF" "entrypoint leaf"
  if [ -d "$CGROUP_ROOT/docker" ]; then
    describe_cgroup "$CGROUP_ROOT/docker" "docker child"
  else
    log "docker child ${CGROUP_ROOT}/docker: not created yet (dockerd creates it for the first container)"
  fi

  controllers="$(read_cgroup_file "$CGROUP_ROOT/cgroup.controllers")"
  subtree="$(read_cgroup_file "$CGROUP_ROOT/cgroup.subtree_control")"
  type="$(read_cgroup_file "$CGROUP_ROOT/cgroup.type")"
  procs="$(count_procs "$CGROUP_ROOT")"

  for controller in $REQUIRED_CONTROLLERS; do
    if ! has_word "$controllers" "$controller"; then
      missing_delegated="${missing_delegated:+$missing_delegated }$controller"
    elif ! has_word "$subtree" "$controller"; then
      missing_enabled="${missing_enabled:+$missing_enabled }$controller"
    fi
  done

  if [ -n "$missing_delegated" ]; then
    warn "the outer runtime does not delegate these cgroup v2 controllers to this container: ${missing_delegated}"
    warn "nested containers that set the matching limits (--memory: memory, --cpus: cpu, --pids-limit: pids) will fail; no setting inside the box can add them."
    warn "run the box on a worker whose container cgroup enables them (check the host's cgroup.subtree_control above the container), or with sysbox-runc."
    status=1
  fi

  case "$type" in
    "" | domain) ;;
    *)
      warn "the namespace root is in '${type}' mode, so domain controllers such as memory cannot be used below it."
      status=1
      ;;
  esac

  if is_thread_root "$CGROUP_ROOT"; then
    warn "the namespace root holds ${procs} process(es) and enables threaded controllers (\"${subtree}\"), so its new children are 'domain invalid'."
    warn "runc will fail with 'cannot enter cgroupv2 \"${CGROUP_ROOT}/docker\" with domain controllers -- it is in an invalid state'."
    warn "keep DIND_CGROUP_DELEGATION=auto (the default) so the entrypoint moves its processes into ${CGROUP_ROOT}/${LEAF} before dockerd starts."
    status=1
  elif [ -n "$missing_enabled" ] && [ "$procs" -gt 0 ]; then
    warn "controllers ${missing_enabled} are delegated but not enabled in cgroup.subtree_control, and ${procs} process(es) stay in the namespace root, so runc cannot enable them (EBUSY)."
    warn "keep DIND_CGROUP_DELEGATION=auto (the default) so the entrypoint moves its processes into ${CGROUP_ROOT}/${LEAF} before dockerd starts."
    status=1
  fi

  if [ "$status" -eq 0 ]; then
    log "nested containers can use the required controllers: ${REQUIRED_CONTROLLERS}"
  fi
  return "$status"
}

# Move every process of the namespace root into the leaf. New processes can
# appear while the list is read (a `docker exec`, for instance), so repeat a few
# times. Writing a PID that has already exited fails; that is expected.
empty_namespace_root() {
  local pid
  for _ in 1 2 3 4 5; do
    while IFS= read -r pid; do
      [ -n "$pid" ] || continue
      printf '%s\n' "$pid" 2>/dev/null >"$CGROUP_ROOT/$LEAF/cgroup.procs" || true
    done <"$CGROUP_ROOT/cgroup.procs"
    [ "$(count_procs "$CGROUP_ROOT")" -eq 0 ] && return 0
  done
  return 1
}

delegate() {
  local self controller subtree leaf_type failed="" remaining

  if ! is_cgroup_v2; then
    log "cgroup v1 or hybrid hierarchy at ${CGROUP_ROOT}; nothing to delegate"
    return 3
  fi

  if ! self="$(self_cgroup_path)"; then
    warn "cannot read the cgroup v2 path from ${SELF_CGROUP_FILE}; leaving cgroups unchanged"
    return 3
  fi
  case "$self" in
    / | "/$LEAF") ;;
    *)
      # With --cgroupns=host the mount shows the host hierarchy: moving its
      # root processes would reach outside this container. Leave it alone.
      log "this container is in cgroup '${self}', not at the root of a private cgroup namespace (for example --cgroupns=host); leaving cgroups unchanged"
      return 3
      ;;
  esac

  if [ ! -w "$CGROUP_ROOT/cgroup.subtree_control" ]; then
    log "${CGROUP_ROOT} is not writable (an unprivileged container mounts it read-only); leaving cgroups unchanged"
    return 3
  fi

  # cgroup.type exists below the global root. Verify our PID against the mount
  # before writing, since a private namespace can still have host cgroupfs bound
  # over its mount and /proc/self/cgroup alone would describe the private tree.
  local pid member=0
  if [ -f "$CGROUP_ROOT/cgroup.type" ]; then
    while IFS= read -r pid; do
      if [ "$pid" = "$$" ]; then
        member=1
        break
      fi
    done 2>/dev/null <"${CGROUP_ROOT}${self%/}/cgroup.procs"
  fi
  if [ "$member" -eq 0 ]; then
    log "${CGROUP_ROOT} does not match this container's cgroup namespace; leaving cgroups unchanged"
    return 3
  fi

  if ! mkdir -p "$CGROUP_ROOT/$LEAF" 2>/dev/null; then
    warn "cannot create ${CGROUP_ROOT}/${LEAF}; leaving cgroups unchanged"
    return 1
  fi

  # A namespace root that is already a thread root (for example after an
  # earlier failed nested run) creates the leaf as "domain invalid", which
  # cannot accept processes. Disabling the threaded controllers turns the root
  # back into a plain domain; they are enabled again below.
  leaf_type="$(read_cgroup_file "$CGROUP_ROOT/$LEAF/cgroup.type")"
  if [ "$leaf_type" = "domain invalid" ]; then
    subtree="$(read_cgroup_file "$CGROUP_ROOT/cgroup.subtree_control")"
    log "the namespace root is a thread root (cgroup.subtree_control=\"${subtree}\"); disabling its controllers before moving processes"
    for controller in $subtree; do
      printf '%s\n' "-$controller" 2>/dev/null >"$CGROUP_ROOT/cgroup.subtree_control" || true
    done
  fi

  if ! empty_namespace_root; then
    remaining="$(count_procs "$CGROUP_ROOT")"
    warn "${remaining} process(es) could not leave the namespace root ${CGROUP_ROOT}; nested containers with limits may fail"
    return 1
  fi

  # One write per controller: a single combined write fails as a whole when any
  # one controller is refused.
  for controller in $(read_cgroup_file "$CGROUP_ROOT/cgroup.controllers"); do
    subtree="$(read_cgroup_file "$CGROUP_ROOT/cgroup.subtree_control")"
    has_word "$subtree" "$controller" && continue
    if ! printf '%s\n' "+$controller" 2>/dev/null >"$CGROUP_ROOT/cgroup.subtree_control"; then
      failed="${failed:+$failed }$controller"
    fi
  done

  subtree="$(read_cgroup_file "$CGROUP_ROOT/cgroup.subtree_control")"
  log "delegated cgroup v2 domain: moved this container's processes to ${CGROUP_ROOT}/${LEAF}; cgroup.subtree_control=\"${subtree}\""
  if [ -n "$failed" ]; then
    warn "could not enable these controllers on ${CGROUP_ROOT}: ${failed}"
    return 1
  fi
  return 0
}

case "${1:-}" in
  delegate) delegate ;;
  report) report ;;
  *)
    printf 'usage: %s delegate|report\n' "${0##*/}" >&2
    exit 2
    ;;
esac
