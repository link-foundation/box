#!/usr/bin/env bash
# Drive the two hosted full-image chains without Docker. A local build stays serial.
set -euo pipefail
cd "$(dirname "$0")/.."
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
export BUILD_CHAIN_DOCKER="$tmp/docker"
cat >"$BUILD_CHAIN_DOCKER" <<'DOCKER'
#!/usr/bin/env bash
set -eu
tag=${@: -2:1}
echo "$tag" >>"$STATE/builds"
case "$tag" in
  box-js) ;;
  box-essentials) test -f "$STATE/box-js.done" ;;
  box-full)
    for image in box-rocq box-python box-lean; do test -f "$STATE/$image.done"; done
    ;;
  *)
    test -f "$STATE/box-essentials.done"
    # Both builds have to start before either can finish. Bound the wait
    # so a serial implementation fails promptly.
    if [[ "$tag" == box-python || "$tag" == box-rocq ]]; then
      touch "$STATE/$tag.started"
      for ((i = 0; i < 100; i++)); do
        if [[ -f "$STATE/box-python.started" && -f "$STATE/box-rocq.started" ]]; then break; fi
        sleep 0.02
      done
      if [ "$i" = 100 ]; then echo "No build overlap for $tag" >&2; exit 1; fi
    fi
    ;;
esac
touch "$STATE/$tag.done"
if [ "$tag" = "$FAIL_IMAGE" ]; then exit 17; fi
DOCKER
chmod +x "$BUILD_CHAIN_DOCKER"
for fail in none box-rocq box-python; do
  export STATE="$tmp/$fail" FAIL_IMAGE="$fail"
  mkdir "$STATE"
  status=0
  BUILD_CHAIN_PARALLEL=1 bash scripts/ci/build-chain.sh full >"$STATE/output" 2>&1 || status=$?
  if [ "$fail" = none ]; then
    if [ "$status" != 0 ]; then
      cat "$STATE/output"
      exit 1
    fi
    test -f "$STATE/box-full.done"
    test "$(grep -cx box-rocq "$STATE/builds")" = 1
    echo "PASS: independent language builds overlap and finish before assembly"
  else
    test "$status" = 17
    test -f "$STATE/box-rocq.done"
    test -f "$STATE/box-python.done"
    ! grep -qx box-full "$STATE/builds" || exit 1
    echo "PASS: $fail failure blocks assembly and both builds finish"
  fi
done
