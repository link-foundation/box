#!/usr/bin/env bash
# Exercise the real test-box command with both generations of Kotlin runners.
set -euo pipefail
cd "$(dirname "$0")/.."
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
cat >"$work/docker" <<'MOCK'
#!/usr/bin/env bash
[[ $1 == run && $2 == --rm && $3 == fixture ]] || exit 1
shift 3
# Only fixture commands belong inside the simulated image.
export PATH="${0%/*}"
exec "$@"
MOCK
printf '#!/bin/sh\necho "legacy $1"\n' >"$work/kotlin"
printf '#!/bin/sh\necho "modern $1"\n' >"$work/kotlinr"
chmod +x "$work/"*
ln -s "$BASH" "$work/bash"
mkdir "$work/host"
cp "$work/kotlinr" "$work/host/kotlinr"
run_check() {
  PATH="$work:$work/host:/usr/bin:/bin" bash scripts/ci/test-box.sh kotlin fixture
}
run_check >"$work/output"
grep -Fx 'modern -version' "$work/output" || {
  cat "$work/output"
  exit 1
}
printf '#!/bin/sh\nexit 1\n' >"$work/kotlinr"
if run_check; then
  echo 'A broken runner must fail the check' >&2
  exit 1
fi
rm "$work/kotlinr"
run_check >"$work/output"
grep -Fx 'legacy -version' "$work/output"
for file in ubuntu/24.04/{kotlin,full-box}/install.sh scripts/ubuntu-24-server-install.sh experiments/test-language-installs.sh; do
  grep -qF 'command -v kotlinr || command -v kotlin' "$file"
done
for file in ubuntu/24.04/{php,full-box}/install.sh scripts/{ubuntu-24-server-install,measure-disk-space}.sh; do
  grep -qF 'PATH="/home/linuxbrew/.linuxbrew/bin:$HOME/.linuxbrew/bin:$PATH" NONINTERACTIVE=1' "$file"
done
echo 'PASS: Kotlin uses the current runner when present and brew sees its prefix during installation.'
