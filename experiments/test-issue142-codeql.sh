#!/usr/bin/env bash
# Exercise the Security workflow's verdict without running CodeQL.
set -euo pipefail
cd "$(dirname "$0")/.."
gate=scripts/ci/check-codeql-results.mjs
dir=$(mktemp -d)
trap 'rm -rf "$dir"' EXIT
mkdir "$dir/interpreter"
run='{"tool":{"driver":{"name":"CodeQL"}},"results":[]}'
report() { printf '{"version":"2.1.0","runs":[%s]}\n' "$1" >"$dir/test.sarif"; }
reject() {
  if node "$gate" "$dir" >"$dir/output" 2>&1 || ! grep -Fq "$1" "$dir/output"; then
    cat "$dir/output"
    exit 1
  fi
  echo "PASS: rejected $1"
}
reject 'Missing CodeQL SARIF'
report "$run"
reject 'Missing CodeQL interpreter'
echo INFO >"$dir/interpreter/test.log"
node "$gate" "$dir"
report "$run,"'{"tool":{"driver":{"name":"CodeQL"}},"results":[{"ruleId":"test-rule","message":{"text":"::warning::test"}}]}'
reject test-rule
! grep -q '::warning::' "$dir/output" || exit 1
report "${run%\}},"'"invocations":[{"executionSuccessful":false}]}'
reject 'unsuccessful invocation'
report "${run%\}},"'"invocations":[{"executionSuccessful":true,"toolExecutionNotifications":[{"message":{"text":"partial analysis"}}]}]}'
reject 'partial analysis'
report '{}'
reject 'Invalid results'
report "$run"
echo ERROR >"$dir/interpreter/test.log"
reject 'failed CodeQL interpreter'
grep -qF 'node scripts/ci/check-codeql-results.mjs' .github/workflows/security.yml

# Verify the identity and outcome of the persisted report, including later pages.
upload=scripts/ci/check-codeql-upload.sh
cat >"$dir/gh" <<'SH'
#!/usr/bin/env bash
[[ "$*" == "api --paginate repos/example/box/code-scanning/analyses?sarif_id=abc-123" ]] || exit 1
printf '%s\n' "$PAGES"
exit "${API_STATUS:-0}"
SH
chmod +x "$dir/gh"
export PATH="$dir:$PATH" GITHUB_REPOSITORY=example/box GITHUB_SHA=def SARIF_ID=abc-123
good='[{"sarif_id":"abc-123","commit_sha":"def","error":"","warning":"","results_count":0}]'
PAGES="$good" bash "$upload"
for page in '' '[]' '{}' "${good/abc-123/wrong}" "${good/def/wrong}" \
  "${good/0/1}" "${good/\"\"/\"error\"}" "$good"$'\n'"${good/warning\":\"\"/warning\":\"partial\"}"; do
  if PAGES="$page" bash "$upload" >"$dir/output" 2>&1; then
    echo "Unexpected success for $page" >&2
    exit 1
  fi
done
if PAGES="$good" API_STATUS=1 bash "$upload" >"$dir/output" 2>&1; then
  echo "Accepted a failed API call" >&2
  exit 1
fi
grep -qF "bash $upload" .github/workflows/security.yml
echo "PASS: verified stored CodeQL analysis"
