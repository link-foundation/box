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
