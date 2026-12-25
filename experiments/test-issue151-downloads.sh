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
    partial) status=18 ;;
    http) status=22 ;;
    empty) body='' ;;
    xml) body='<?xml version="1.0" encoding="utf-8"?>' ;;
  esac
  printf '%s' "$body"
  return "$status"
}
for file in ubuntu/24.04/{java,kotlin,perl,full-box}/install.sh scripts/{ubuntu-24-server-install,measure-disk-space}.sh; do
  case $file in
    */java/* | */kotlin/*) urls=(get.sdkman.io) ;;
    */perl/*) urls=(install.perlbrew.pl) ;;
    *) urls=(get.sdkman.io install.perlbrew.pl) ;;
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
  echo "PASS: $install reports failed download"
done
