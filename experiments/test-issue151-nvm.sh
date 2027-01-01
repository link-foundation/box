#!/usr/bin/env bash
# Replay the XML response from PR run 51855976577 without using the network.
set -euo pipefail
cd "$(dirname "$0")/.."
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
export HOME="$work/home" TMPDIR="$work/tmp" NVM_INSTALL_VERSION=v0.42.0
mkdir "$HOME" "$TMPDIR"

curl() {
  local scenario=$SCENARIO
  echo "${!#}" >>"$work/attempts"
  if [[ $scenario == recovered && $(wc -l <"$work/attempts") == 1 ]]; then
    scenario=xml
  fi
  case $scenario in
    recovered | refused | partial)
      cat <<'INSTALLER'
#!/usr/bin/env bash
echo ran >>"$HOME/executions"
if [[ $SCENARIO == refused ]]; then exit 7; fi
mkdir -p "$HOME/.nvm" && echo installed >"$HOME/.nvm/nvm.sh"
INSTALLER
      if [[ $scenario == partial ]]; then return 18; fi
      ;;
    xml) printf '\n%s\n' '<?xml version="1.0" encoding="utf-8"?>' ;;
    malformed) printf '%s\n' '#!/bin/bash' 'touch "$HOME/executions"' 'if' ;;
    empty) : ;;
    http) return 22 ;;
  esac
}
sleep() { :; }

for file in ubuntu/24.04/js/install.sh scripts/{ubuntu-24-server-install,measure-disk-space}.sh; do
  sed -n '/^bootstrap_nvm() ($/,/^)/p' "$file" >"$work/bootstrap"
  [[ -s "$work/bootstrap" ]]
  grep -q '^  bootstrap_nvm' "$file"
  # shellcheck source=/dev/null
  source "$work/bootstrap"
  for scenario in recovered xml malformed empty partial http refused; do
    export SCENARIO="$scenario" BOX_VERBOSE=0
    if [[ $scenario == http ]]; then BOX_VERBOSE=1; fi
    : >"$work/attempts"
    status=0
    bootstrap_nvm 2>"$work/err" || status=$?
    count=$(wc -l <"$work/attempts")
    echo "$file $scenario status=$status attempts=$count"
    if [[ $scenario == recovered ]]; then
      [[ $status == 0 && $count == 2 && -s "$HOME/.nvm/nvm.sh" ]]
      [[ $(wc -l <"$HOME/executions") == 1 ]]
      grep -Fxq "https://raw.githubusercontent.com/nvm-sh/nvm/$NVM_INSTALL_VERSION/install.sh" "$work/attempts"
      grep -Fxq "https://api.github.com/repos/nvm-sh/nvm/contents/install.sh?ref=$NVM_INSTALL_VERSION" "$work/attempts"
    elif [[ $scenario == refused ]]; then
      [[ $status == 7 && $count == 1 ]]
    else
      [[ $status != 0 && $count == 3 && ! -e "$HOME/executions" ]]
    fi
    if [[ $scenario == http ]]; then
      grep -q 'curl=22' "$work/err"
    elif grep -Eq 'curl=|xml version' "$work/err"; then
      exit 1
    fi
    [[ -z $(ls -A "$TMPDIR") ]]
    rm -rf "$HOME/.nvm" "$HOME/executions"
  done
done
