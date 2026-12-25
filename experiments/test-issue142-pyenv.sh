#!/usr/bin/env bash
# Replay the pyenv clone timeout in run 50417537803 without network access.
set -euo pipefail
cd "$(dirname "$0")/.."
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
export HOME="$work/home"
mkdir "$HOME"

# Simulate a plugin checkout failing after the installer created the root.
curl() {
  case "$SCENARIO:${!#}" in
    fallback:https://raw.githubusercontent.com/* | unavailable:* | malformed:https://raw.githubusercontent.com/*)
      echo "curl: (22) The requested URL returned error: 503" >&2
      echo 'touch "$HOME/partial"'
      return 22
      ;;
    'fallback:https://api.github.com/repos/pyenv/pyenv-installer/contents/bin/pyenv-installer?ref=master') ;;
    fallback:*) return 1 ;;
    malformed:*)
      echo '<?xml version="1.0"?>'
      return
      ;;
  esac
  cat <<'INSTALLER'
#!/usr/bin/env bash
set -eu
root=${PYENV_ROOT:-"$HOME/.pyenv"}
mkdir "$root" || exit 1
echo attempt >>"$HOME/attempts"
case "$SCENARIO" in
  recovered) if [[ $(wc -l <"$HOME/attempts") == 1 ]]; then echo 'fatal: SSL connection timeout' >&2; exit 255; fi ;;
  exhausted) echo 'fatal: SSL connection timeout' >&2; exit 255 ;;
  refused) echo 'Permission denied' >&2; exit 1 ;;
  empty) exit 0 ;;
esac
mkdir "$root/bin"
touch "$root/bin/pyenv"
chmod +x "$root/bin/pyenv"
INSTALLER
}
sleep() { :; }

for file in ubuntu/24.04/{python,full-box}/install.sh scripts/{ubuntu-24-server-install,measure-disk-space}.sh; do
  sed -n '/^bootstrap_pyenv() ($/,/^)/p' "$file" >"$work/bootstrap"
  [[ -s "$work/bootstrap" ]]
  grep -q '^  bootstrap_pyenv' "$file"
  # shellcheck source=/dev/null
  source "$work/bootstrap"
  for scenario in recovered refused exhausted empty fallback unavailable malformed; do
    export SCENARIO="$scenario"
    : >"$HOME/attempts"
    status=0
    bootstrap_pyenv || status=$?
    count=$(wc -l <"$HOME/attempts")
    [[ ! -e "$HOME/partial" ]]
    if [[ $scenario == fallback ]]; then
      echo "$file fallback status=$status attempts=$count"
      [[ $status == 0 && $count == 1 && -x "$HOME/.pyenv/bin/pyenv" ]]
      rm -rf "$HOME/.pyenv"
    elif [[ $scenario == recovered ]]; then
      echo "After the simulated timeout: status=$status attempts=$count"
      [[ $status == 0 && $count == 2 && -x "$HOME/.pyenv/bin/pyenv" ]]
      touch "$HOME/.pyenv/preserve"
      bootstrap_pyenv
      [[ -f "$HOME/.pyenv/preserve" && $(wc -l <"$HOME/attempts") == 2 ]]
      rm -rf "$HOME/.pyenv"
    else
      [[ $status != 0 && ! -e "$HOME/.pyenv" ]]
      if [[ $scenario == exhausted ]]; then
        [[ $count == 3 ]]
      elif [[ $scenario == unavailable || $scenario == malformed ]]; then
        [[ $count == 0 ]]
      else
        [[ $count == 1 ]]
      fi
    fi
    [[ -z $(find "$HOME" -name '.pyenv-stage.*' -print -quit) ]]
  done
  echo "PASS: $file recovers a timeout, bounds retries and preserves existing installs"
done
