#!/usr/bin/env bash
# Model install.sh v0.42.0's directory checks before it accesses the network.
set -euo pipefail
cd "$(dirname "$0")/.."
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
export HOME="$work/box" NVM_INSTALL_VERSION=v0.42.0 BOX_VERBOSE=0
unset GIT_CONFIG_COUNT GIT_CONFIG_PARAMETERS
export GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null
export XDG_CONFIG_HOME="$HOME/.config"
mkdir -p "$HOME" "$work/runner"

curl() {
  cat <<'INSTALLER'
#!/usr/bin/env bash
default="${XDG_CONFIG_HOME:-$HOME/.config}/nvm"
if [[ -n ${NVM_DIR:-} && $NVM_DIR != "$default" && ! -d $NVM_DIR ]]; then
  echo "Missing non-default NVM_DIR" >&2
  exit 1
fi
[[ $(git config --get init.defaultBranch) == "${EXPECTED_BRANCH:-main}" ]] || exit 1
dest=${NVM_DIR:-$default}
mkdir -p "$dest" && echo 'nvm() { :; }' >"$dest/nvm.sh"
INSTALLER
}

failures=0
for file in ubuntu/24.04/js/install.sh scripts/{ubuntu-24-server-install,measure-disk-space}.sh; do
  sed -n '/^bootstrap_nvm() ($/,/^)/p' "$file" >"$work/bootstrap"
  [[ -s "$work/bootstrap" ]]
  # shellcheck source=/dev/null
  source "$work/bootstrap"
  for scenario in missing foreign xdg skeleton; do
    rm -rf "$HOME/.nvm" "$XDG_CONFIG_HOME" "$work/runner/.nvm"
    export NVM_DIR="$work/runner/.nvm"
    case $scenario in
      foreign) mkdir "$NVM_DIR" ;;
      xdg) unset NVM_DIR ;;
      skeleton)
        mkdir "$HOME/.nvm"
        echo old >"$HOME/.nvm/nvm.sh"
        ;;
    esac
    if bootstrap_nvm && grep -Fxq 'nvm() { :; }' "$HOME/.nvm/nvm.sh" \
      && [[ ! -e "$work/runner/.nvm/nvm.sh" && ! -e "$XDG_CONFIG_HOME/nvm" ]]; then
      echo "PASS $file $scenario"
    else
      echo "FAIL $file $scenario"
      failures=$((failures + 1))
    fi
  done
  # The bootstrap runs in a subshell and keeps caller-supplied Git settings.
  [[ -z ${GIT_CONFIG_COUNT:-} ]]
  GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=init.defaultBranch GIT_CONFIG_VALUE_0=custom EXPECTED_BRANCH=custom bootstrap_nvm
done
[[ $failures == 0 ]]

# A preinstalled system node/npm must not hide a broken NVM activation.
sed -n '/^install_nvm_node() {/,/^}/p' scripts/measure-disk-space.sh >"$work/node"
# shellcheck source=/dev/null
source "$work/node"
export NODE_MAJOR=26
npm() { :; }
make_node() {
  mkdir -p "$1"
  printf '#!/bin/bash\necho v%s.1.0\n' "$2" >"$1/node"
  chmod +x "$1/node"
  export PATH="$1:$PATH"
}
make_node "$work/system" 26
if install_nvm_node; then exit 1; fi
bin="$HOME/.nvm/versions/node/v26.1.0/bin"
make_node "$bin" 24
if install_nvm_node; then exit 1; fi
make_node "$bin" 26
install_nvm_node
echo 'PASS only the requested Node under the target home is accepted'
