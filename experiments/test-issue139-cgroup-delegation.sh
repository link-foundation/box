#!/usr/bin/env bash
# Exercise the cgroup v2 delegation helper and its entrypoint wiring without
# root, a daemon or a real cgroupfs (issue #139). The helper reads fixture
# directories through its test-only DIND_CGROUP_ROOT / DIND_CGROUP_SELF_FILE
# overrides. Regular files cannot model the kernel moving a process between
# cgroups, so the moving itself is covered by tests/dind/example-resource-limits.sh
# in PR CI and by experiments/reproduce-issue139-cgroup-domain-invalid.sh.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
DIND_DIR="$SCRIPT_DIR/../ubuntu/24.04/dind"
HELPER="${DIND_TEST_CGROUP_HELPER:-$DIND_DIR/dind-cgroup-setup.sh}"
ENTRYPOINT="${DIND_TEST_ENTRYPOINT:-$DIND_DIR/dind-entrypoint.sh}"
INSTALL="${DIND_TEST_INSTALL:-$DIND_DIR/install.sh}"
DOCKERFILE="${DIND_TEST_DOCKERFILE:-$DIND_DIR/Dockerfile}"
WORK="$(mktemp -d)"
trap 'chmod -R u+w "$WORK" 2>/dev/null; rm -rf "$WORK"' EXIT

pass=0
fail=0

ok() {
  echo "PASS: $1"
  pass=$((pass + 1))
}

not_ok() {
  echo "FAIL: $1"
  shift
  [ "$#" -eq 0 ] || printf '%s\n' "$@" | sed 's/^/  /'
  fail=$((fail + 1))
}

ALL="cpuset cpu io memory hugetlb pids rdma misc"

# make_root NAME CONTROLLERS SUBTREE PROCS [TYPE]
# Writes a fixture namespace root. PROCS is a space-separated PID list.
make_root() {
  local dir="$WORK/$1"
  rm -rf "$dir"
  mkdir -p "$dir"
  printf '%s\n' "$2" >"$dir/cgroup.controllers"
  printf '%s\n' "$3" >"$dir/cgroup.subtree_control"
  : >"$dir/cgroup.procs"
  local pid
  for pid in $4; do
    printf '%s\n' "$pid" >>"$dir/cgroup.procs"
  done
  # The real namespace root reports its type; keep the file optional so the
  # helper's "<root>" fallback is exercised too.
  if [ -n "${5:-}" ]; then
    printf '%s\n' "$5" >"$dir/cgroup.type"
  fi
  printf '%s\n' "$dir"
}

self_file() {
  printf '0::%s\n' "$1" >"$WORK/self-cgroup"
  printf '%s\n' "$WORK/self-cgroup"
}

# run_helper ROOT SELF MODE [SELF_PROCS] -> sets OUT and STATUS
# SELF_PROCS is the fixture file that should contain the real helper PID.
run_helper() {
  set +e
  OUT="$(DIND_CGROUP_ROOT="$1" DIND_CGROUP_SELF_FILE="$2" bash -c '
    if [ -n "$1" ]; then printf "%s\n" "$$" >>"$1"; fi
    exec bash "$2" "$3"
  ' fixture "${4:-}" "$HELPER" "$3" 2>&1)"
  STATUS=$?
  set -e
}

# expect DESCRIPTION STATUS NEEDLE...
expect() {
  local description="$1" status="$2" needle
  shift 2
  if [ "$STATUS" != "$status" ]; then
    not_ok "$description" "expected exit $status, got $STATUS" "$OUT"
    return
  fi
  for needle in "$@"; do
    if ! grep -qF -- "$needle" <<<"$OUT"; then
      not_ok "$description" "output lacks: $needle" "$OUT"
      return
    fi
  done
  ok "$description"
}

# --- report: the preflight ------------------------------------------------

root="$(make_root thread-root "$ALL" "cpuset cpu pids" "1 7 42" "domain threaded")"
run_helper "$root" "$(self_file /)" report
expect "report explains the thread root behind 'domain invalid'" 1 \
  'cgroup.type=domain threaded' \
  'cgroup.subtree_control="cpuset cpu pids" processes=3' \
  "so its new children are 'domain invalid'" \
  'it is in an invalid state' \
  'DIND_CGROUP_DELEGATION=auto'

root="$(make_root no-memory "cpuset cpu pids" "cpuset cpu pids" "" domain)"
run_helper "$root" "$(self_file /init)" report
expect "report names a controller the outer runtime does not delegate" 1 \
  'does not delegate these cgroup v2 controllers to this container: memory' \
  '--memory: memory'

root="$(make_root busy-root "$ALL" "" "1" domain)"
run_helper "$root" "$(self_file /)" report
expect "report flags delegated controllers runc cannot enable (EBUSY)" 1 \
  'controllers cpu memory pids are delegated but not enabled' 'EBUSY'

root="$(make_root healthy "$ALL" "$ALL" "" domain)"
mkdir -p "$root/init" "$root/docker"
printf '%s\n' domain >"$root/docker/cgroup.type"
printf '%s\n' "$ALL" >"$root/docker/cgroup.controllers"
printf '1\n' >"$root/init/cgroup.procs"
run_helper "$root" "$(self_file /init)" report
expect "report passes a delegated domain and describes the leaf and docker child" 0 \
  "entrypoint leaf $root/init" \
  "docker child $root/docker: cgroup.type=domain" \
  'nested containers can use the required controllers: cpu memory pids'

root="$(make_root fresh "$ALL" "" "" domain)"
run_helper "$root" "$(self_file /init)" report
expect "report passes an empty root and notes the docker child is not created yet" 0 \
  'not created yet'

export DIND_CGROUP_REQUIRED_CONTROLLERS="cpu rdma-x"
run_helper "$root" "$(self_file /)" report
unset DIND_CGROUP_REQUIRED_CONTROLLERS
expect "report honors DIND_CGROUP_REQUIRED_CONTROLLERS" 1 \
  'to this container: rdma-x'

mkdir -p "$WORK/v1"
run_helper "$WORK/v1" "$(self_file /)" report
expect "report on cgroup v1 has nothing to delegate" 0 'cgroup v1 or hybrid'

# --- delegate: only where it is safe -------------------------------------

run_helper "$WORK/v1" "$(self_file /)" delegate
expect "delegate leaves cgroup v1 alone" 3 'nothing to delegate'

root="$(make_root host-ns "$ALL" "" "1" domain)"
run_helper "$root" "$(self_file /system.slice/docker-0123.scope)" delegate
if [ -e "$root/init" ]; then
  not_ok "delegate refuses a host cgroup namespace" "created $root/init"
else
  expect "delegate refuses a host cgroup namespace" 3 \
    "in cgroup '/system.slice/docker-0123.scope'" 'leaving cgroups unchanged'
fi

: >"$WORK/empty-self"
OUT="$(DIND_CGROUP_ROOT="$root" DIND_CGROUP_SELF_FILE="$WORK/empty-self" bash "$HELPER" delegate 2>&1)" && STATUS=0 || STATUS=$?
expect "delegate refuses when its own cgroup is unknown" 3 'cannot read the cgroup v2 path'

root="$(make_root mismatched-mount "$ALL" "" "1" domain)"
run_helper "$root" "$(self_file /)" delegate
if [ -e "$root/init" ]; then
  not_ok "delegate refuses a cgroup mount outside its namespace" "created $root/init"
else
  expect "delegate refuses a cgroup mount outside its namespace" 3 \
    'does not match this container' 'leaving cgroups unchanged'
fi

root="$(make_root global-root "$ALL" "" "1")"
run_helper "$root" "$(self_file /)" delegate "$root/cgroup.procs"
if [ -e "$root/init" ]; then
  not_ok "delegate refuses the global cgroup root even when it contains its PID" "created $root/init"
else
  expect "delegate refuses the global cgroup root even when it contains its PID" 3 \
    'does not match this container' 'leaving cgroups unchanged'
fi

if [ "$(id -u)" -ne 0 ]; then
  root="$(make_root read-only "$ALL" "" "1" domain)"
  chmod a-w "$root/cgroup.subtree_control"
  run_helper "$root" "$(self_file /)" delegate
  expect "delegate leaves a read-only cgroupfs alone" 3 'is not writable'
else
  echo "SKIP: read-only cgroupfs case (root ignores file modes)"
fi

# Regular files keep the PIDs in the root no matter what is written to the
# leaf, which is exactly what a process the kernel refuses to move looks like.
root="$(make_root stuck "$ALL" "" "1" domain)"
run_helper "$root" "$(self_file /)" delegate "$root/cgroup.procs"
expect "delegate reports processes that cannot leave the root" 1 \
  '2 process(es) could not leave the namespace root'

root="$(make_root empty "$ALL" "" "" domain)"
mkdir -p "$root/init"
run_helper "$root" "$(self_file /init)" delegate "$root/init/cgroup.procs"
if [ ! -d "$root/init" ]; then
  not_ok "delegate reuses the leaf and enables controllers" "no $root/init" "$OUT"
else
  expect "delegate reuses the leaf and enables controllers" 0 \
    "moved this container's processes to $root/init"
fi

# A root that is already a thread root creates its leaf as "domain invalid";
# the helper must notice and drop the threaded controllers first.
root="$(make_root invalid-leaf "$ALL" "cpuset cpu pids" "" "domain threaded")"
mkdir -p "$root/init"
printf '%s\n' "domain invalid" >"$root/init/cgroup.type"
run_helper "$root" "$(self_file /init)" delegate "$root/init/cgroup.procs"
expect "delegate recovers a namespace root that is already a thread root" 0 \
  'is a thread root (cgroup.subtree_control="cpuset cpu pids"); disabling its controllers'

run_helper "$root" "$(self_file /)" bogus
expect "the helper rejects unknown modes" 2 'usage:'

# --- entrypoint wiring ---------------------------------------------------

# entrypoint_case MODE HELPER_STATUS -> sets OUT to the calls and log lines
entrypoint_case() (
  local mode="$1" helper_status="$2" calls="$WORK/calls"
  : >"$calls"
  cat >"$WORK/fake-helper" <<EOF
#!/usr/bin/env bash
printf 'helper %s uid=%s\n' "\$*" "\${FAKE_AS_ROOT:-0}" >>"$calls"
[ "\$1" = delegate ] && exit $helper_status
exit 0
EOF
  chmod +x "$WORK/fake-helper"
  # shellcheck disable=SC1090
  DIND_ENTRYPOINT_SOURCE_ONLY=1 . "$ENTRYPOINT"
  # Read by the sourced prepare_cgroups, which shellcheck cannot follow.
  # shellcheck disable=SC2034
  DIND_CGROUP_HELPER="$WORK/fake-helper"
  # shellcheck disable=SC2034
  DIND_CGROUP_DELEGATION="$mode"
  as_root() { FAKE_AS_ROOT=1 "$@"; }
  output="$(prepare_cgroups 2>&1)"
  printf '%s\n' "$output"
  cat "$calls"
)

OUT="$(entrypoint_case auto 0 2>&1)" || OUT="entrypoint_case failed: $OUT"
STATUS=0
expect "the entrypoint delegates as root, then reports as the current user" 0 \
  'helper delegate uid=1' 'helper report uid=0'
if grep -qF 'WARN' <<<"$OUT"; then
  not_ok "a successful delegation does not warn" "$OUT"
else
  ok "a successful delegation does not warn"
fi

OUT="$(entrypoint_case auto 3 2>&1)" || OUT="entrypoint_case failed: $OUT"
if grep -qF 'WARN' <<<"$OUT"; then
  not_ok "a not-applicable delegation (exit 3) stays quiet" "$OUT"
else
  ok "a not-applicable delegation (exit 3) stays quiet"
fi

OUT="$(entrypoint_case auto 1 2>&1)" || OUT="entrypoint_case failed: $OUT"
expect "a failed delegation warns and still runs the preflight" 0 \
  'cgroup v2 delegation did not complete' 'helper report uid=0'

OUT="$(entrypoint_case off 0 2>&1)" || OUT="entrypoint_case failed: $OUT"
if grep -qF 'helper delegate' <<<"$OUT"; then
  not_ok "DIND_CGROUP_DELEGATION=off skips delegation" "$OUT"
else
  expect "DIND_CGROUP_DELEGATION=off skips delegation but keeps the preflight" 0 \
    'cgroup v2 delegation disabled (DIND_CGROUP_DELEGATION=off)' 'helper report uid=0'
fi

OUT="$(
  # shellcheck disable=SC1090
  DIND_ENTRYPOINT_SOURCE_ONLY=1 . "$ENTRYPOINT"
  # shellcheck disable=SC2034
  DIND_CGROUP_HELPER="$WORK/missing-helper"
  as_root() { echo "as_root $*"; }
  prepare_cgroups 2>&1
)" || OUT="prepare_cgroups failed: $OUT"
if [ -z "$OUT" ]; then
  ok "an image without the helper skips cgroup preparation silently"
else
  not_ok "an image without the helper skips cgroup preparation silently" "$OUT"
fi

# start_dockerd prepares cgroups before it launches the daemon.
if awk '/^start_dockerd\(\)/,/^}/' "$ENTRYPOINT" \
  | awk '/prepare_cgroups/ { p = NR } /launch_dockerd/ { l = NR } END { exit !(p && l && p < l) }'; then
  ok "start_dockerd prepares cgroups before launching dockerd"
else
  not_ok "start_dockerd prepares cgroups before launching dockerd"
fi

# --- install contract ----------------------------------------------------

# sudoers matches arguments literally, so the entrypoint must run the helper
# with exactly the command line install.sh allows, at the path it installs to.
if grep -qF "'box ALL=(root) NOPASSWD: /usr/local/sbin/box-dind-cgroup-setup delegate'" "$INSTALL" \
  && grep -qF 'install -m 0755 -o root -g root "$SCRIPT_DIR/dind-cgroup-setup.sh" /usr/local/sbin/box-dind-cgroup-setup' "$INSTALL" \
  && grep -qF 'DIND_CGROUP_HELPER="${DIND_CGROUP_HELPER:-/usr/local/sbin/box-dind-cgroup-setup}"' "$ENTRYPOINT" \
  && grep -qF 'as_root "$DIND_CGROUP_HELPER" delegate' "$ENTRYPOINT"; then
  ok "sudoers allows exactly the helper command line the entrypoint runs"
else
  not_ok "sudoers allows exactly the helper command line the entrypoint runs"
fi

if grep -qF 'COPY ubuntu/24.04/dind/dind-cgroup-setup.sh /tmp/dind-cgroup-setup.sh' "$DOCKERFILE" \
  && grep -qF 'test -x /usr/local/sbin/box-dind-cgroup-setup' "$DOCKERFILE"; then
  ok "the dind Dockerfile ships and checks the helper"
else
  not_ok "the dind Dockerfile ships and checks the helper"
fi

echo "RESULT: $pass passed, $fail failed"
[ "$fail" -eq 0 ]
