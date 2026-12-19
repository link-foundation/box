#!/usr/bin/env bash
# A failed push followed by an unrelated push must retain pending image changes.
set -euo pipefail
cd "$(dirname "$0")/.."
detect="$PWD/scripts/ci/detect-changes.sh"
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
cd "$work"
git init -q -b main
git config user.name test
git config user.email test@example.invalid
mkdir -p ubuntu/24.04/js
echo base >README.md
git add .
git commit -qm base
green=$(git rev-parse HEAD)
echo image >ubuntu/24.04/js/Dockerfile
git add .
git commit -qm failed
before=$(git rev-parse HEAD)
echo docs >>README.md
git commit -qam unrelated

cat >gh <<'MOCK'
#!/usr/bin/env bash
set -eu
[[ "$*" == *"actions/workflows/release.yml/runs?branch=main&event=push&status=success"* ]]
[ "${HISTORY:-}" != outage ] || exit 1
printf '%s\n' "${HISTORY:-}"
MOCK
chmod +x gh
export PATH="$work:$PATH" GITHUB_EVENT_NAME=push GITHUB_REPOSITORY=example/box
export PUSH_BEFORE_SHA="$before" GH_TOKEN=fixture GITHUB_OUTPUT="$work/output"
check_range() {
  : >"$GITHUB_OUTPUT"
  HISTORY="$1" bash "$detect" >"$work/log"
  grep -E '^(js|compare-base)=' "$GITHUB_OUTPUT"
  grep -qx "js=$2" "$GITHUB_OUTPUT"
  grep -qx "compare-base=$3" "$GITHUB_OUTPUT"
}
check_range "$(git rev-parse HEAD)"$'\n'"$green" true "$green"
check_range "$before" false "$before"
# Neither an empty response nor an outage proves that the last push shipped.
for history in outage "" malformed; do
  : >"$GITHUB_OUTPUT"
  HISTORY="$history" bash "$detect" >"$work/log"
  grep -E '^(js|compare-base)=' "$GITHUB_OUTPUT"
  grep -qx 'js=true' "$GITHUB_OUTPUT"
  grep -qx 'should-build=true' "$GITHUB_OUTPUT"
  if grep -q '^compare-base=' "$GITHUB_OUTPUT"; then exit 1; fi
done
git mv ubuntu/24.04/js/Dockerfile archived
git commit -qm rename
check_range "$before" true "$before"
echo "Verified failed, successful and unverified push histories and moved inputs"
