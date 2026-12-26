#!/usr/bin/env bash
# A response body is not evidence that the HTTP transfer succeeded.
set -euo pipefail
cd "$(dirname "$0")/.."
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
export HOME="$work" TMPDIR="$work/tmp"
mkdir "$TMPDIR"

curl() {
  local body='touch "$HOME/ran"' status=0
  case $scenario in
    patchperl | persistent | unrelated)
      body='echo install >>"$HOME/installer-runs"
if [[ $scenario == unrelated ]]; then exit 3; fi
echo "Page not retrieved; HTTP error code 400 or above." >&2
exit 4'
      ;;
    partial) status=18 ;;
    http) status=22 ;;
    empty) body='' ;;
    xml) body='<?xml version="1.0" encoding="utf-8"?>' ;;
  esac
  printf '%s' "$body"
  return "$status"
}
sleep() { :; }
export PERLBREW_ROOT="$HOME/.perl5"
mkdir -p "$PERLBREW_ROOT/bin"
cat >"$PERLBREW_ROOT/bin/perlbrew" <<'STUB'
#!/usr/bin/env bash
[[ $* == '-f -q install-patchperl' ]] || exit 1
echo retry >>"$HOME/retries"
[[ $scenario == patchperl ]] || exit 1
ln -s "$(type -P true)" "$PERLBREW_ROOT/bin/patchperl"
STUB
chmod +x "$PERLBREW_ROOT/bin/perlbrew"

for file in ubuntu/24.04/{js,java,kotlin,perl,full-box}/install.sh scripts/{ubuntu-24-server-install,measure-disk-space}.sh; do
  case $file in
    */java/* | */kotlin/*) urls=(get.sdkman.io) ;;
    */perl/*) urls=(install.perlbrew.pl) ;;
    */js/*) urls=(bun.sh/install deno.land/install.sh) ;;
    */full-box/*) urls=(get.sdkman.io install.perlbrew.pl) ;;
    *) urls=(get.sdkman.io install.perlbrew.pl bun.sh/install deno.land/install.sh) ;;
  esac
  for url in "${urls[@]}"; do
    awk -v url="$url" '
      /^  \($/ {block=""}
      {block=block $0 ORS}
      /^  \)/ && index(block,url) {print block}
    ' "$file" >"$work/bootstrap"
    [[ -s "$work/bootstrap" ]]
    for scenario in partial http empty xml success; do
      status=0
      # shellcheck source=/dev/null
      source "$work/bootstrap" 2>"$work/error" || status=$?
      if [[ $scenario == success ]]; then
        [[ $status == 0 && -f "$HOME/ran" ]]
        rm "$HOME/ran"
      else
        [[ $status != 0 && ! -f "$HOME/ran" ]]
      fi
      [[ -z $(ls -A "$TMPDIR") ]]
    done
    echo "PASS: $file $url executes only a valid download"
    if [[ $url == install.perlbrew.pl ]]; then
      for scenario in patchperl persistent unrelated; do
        export scenario
        : >"$HOME/installer-runs"
        : >"$HOME/retries"
        rm -f "$PERLBREW_ROOT/bin/patchperl"
        status=0
        # shellcheck source=/dev/null
        source "$work/bootstrap" 2>"$work/error" || status=$?
        count=$(wc -l <"$HOME/retries")
        echo "$file $scenario status=$status retries=$count"
        [[ $(wc -l <"$HOME/installer-runs") == 1 ]]
        case $scenario in
          patchperl) [[ $status == 0 && $count == 1 && -x "$PERLBREW_ROOT/bin/patchperl" ]] ;;
          persistent) [[ $status == 4 && $count == 2 ]] ;;
          unrelated) [[ $status == 3 && $count == 0 ]] ;;
        esac
      done
    fi
  done
done

# measure_install calls functions in a conditional where errexit is disabled.
# A later export or npm invocation must not hide a failed download.
sed -n '/^install_bun() {/,/^}/p; /^install_deno() {/,/^}/p; /^install_nvm_node() {/,/^}/p' scripts/measure-disk-space.sh >"$work/measure"
# shellcheck source=/dev/null
source "$work/measure"
scenario=http
bootstrap_nvm() { return 1; }
nvm() { :; }
npm() { :; }
for install in install_bun install_deno install_nvm_node; do
  if "$install"; then
    echo "FAIL: $install masked a failed download"
    exit 1
  fi
  [[ ! -e "$HOME/ran" ]]
  echo "PASS: $install reports failed download"
done

curl() {
  case "$scenario:${!#}" in
    *:https://raw.githubusercontent.com/*)
      echo 'touch "$HOME/partial"'
      return 22
      ;;
    'fallback:https://api.github.com/repos/Homebrew/install/contents/install.sh?ref=HEAD')
      printf '%s\n' '#!/bin/bash' '[[ $NONINTERACTIVE == 1 ]] && touch "$HOME/ran"'
      ;;
    malformed:*) echo '<?xml version="1.0"?>' ;;
    *) return 22 ;;
  esac
}
for file in ubuntu/24.04/{php,full-box}/install.sh scripts/{ubuntu-24-server-install,measure-disk-space}.sh; do
  sed -n '/^bootstrap_homebrew() ($/,/^)/p' "$file" >"$work/bootstrap"
  [[ -s "$work/bootstrap" ]]
  # shellcheck source=/dev/null
  source "$work/bootstrap"
  for scenario in unavailable malformed fallback; do
    status=0
    bootstrap_homebrew 2>"$work/error" || status=$?
    [[ ! -f "$HOME/partial" ]]
    if [[ $scenario == fallback ]]; then
      [[ $status == 0 && -f "$HOME/ran" ]]
      rm "$HOME/ran"
    else
      [[ $status != 0 && ! -f "$HOME/ran" ]]
    fi
  done
  echo "PASS: $file retries Homebrew over the contents API"
done
