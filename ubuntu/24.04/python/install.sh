#!/usr/bin/env bash
# Python installation via Pyenv
# Usage: curl -fsSL <url> | bash  OR  bash install.sh
# Requires: essentials-box (provides build dependencies: libssl-dev, zlib1g-dev, etc.)

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
if [ -f "$SCRIPT_DIR/../common.sh" ]; then
  source "$SCRIPT_DIR/../common.sh"
elif [ -f "/tmp/common.sh" ]; then
  source "/tmp/common.sh"
else
  set -euo pipefail
  log_info() { echo "[*] $1"; }
  log_success() { echo "[✓] $1"; }
  log_warning() { echo "[!] $1"; }
  log_step() { echo "==> $1"; }
  command_exists() { command -v "$1" &>/dev/null; }
  maybe_sudo() { if [ "$EUID" -eq 0 ]; then "$@"; elif command -v sudo &>/dev/null; then sudo "$@"; else "$@"; fi; }
fi

log_step "Installing Python via Pyenv"

# Note: Build dependencies (libssl-dev, zlib1g-dev, libbz2-dev, libreadline-dev,
# libsqlite3-dev, libncursesw5-dev, xz-utils, tk-dev, libxml2-dev, libxmlsec1-dev,
# libffi-dev, liblzma-dev) are provided by essentials-box.

# These scripts must also work standalone. test-issue142-pyenv.sh exercises
# each copy. Stage all four clones together so a failed plugin cannot leave
# a partial ~/.pyenv that the installer refuses to resume.
bootstrap_pyenv() (
  if [[ -e "$HOME/.pyenv" || -L "$HOME/.pyenv" ]]; then
    [[ -x "$HOME/.pyenv/bin/pyenv" ]] || {
      echo "Incomplete existing ~/.pyenv" >&2
      exit 1
    }
    exit 0
  fi
  stage=$(mktemp -d "$HOME/.pyenv-stage.XXXXXXXX") || exit 1
  trap 'rm -rf "$stage"' EXIT
  # Raw GitHub returned 503 even after retries in run 51861245939.
  if ! curl -fsSL --retry 2 --retry-delay 2 https://raw.githubusercontent.com/pyenv/pyenv-installer/master/bin/pyenv-installer >"$stage/install"; then
    echo "Fetching pyenv-installer from the GitHub contents API" >&2
    curl -fsSL -H 'Accept: application/vnd.github.raw+json' 'https://api.github.com/repos/pyenv/pyenv-installer/contents/bin/pyenv-installer?ref=master' >"$stage/install" || exit 1
  fi
  head -n 1 "$stage/install" | grep -Eq '^#!.*bash' && bash -n "$stage/install" || exit 1
  for attempt in 1 2 3; do
    if PYENV_ROOT="$stage/root" PATH="$stage/root/bin:$PATH" bash "$stage/install" >"$stage/log" 2>&1; then
      [[ -x "$stage/root/bin/pyenv" ]] || {
        echo "Installer did not provide pyenv" >&2
        exit 1
      }
      mv -Tn "$stage/root" "$HOME/.pyenv" && [[ ! -e "$stage/root" ]] || exit 1
      exit 0
    fi
    cat "$stage/log" >&2
    if [[ $attempt == 3 ]] || ! grep -Eiq 'timed? out|timeout|connection reset|early EOF|could not resolve host|HTTP (502|503|504)' "$stage/log"; then
      exit 1
    fi
    echo "Transient pyenv clone failure on attempt $attempt of 3, retrying" >&2
    rm -rf "$stage/root"
    sleep "$((attempt * 2))"
  done
)

# --- Pyenv ---
if [ ! -x "$HOME/.pyenv/bin/pyenv" ]; then
  log_info "Installing Pyenv..."
  bootstrap_pyenv
  if ! grep -q 'pyenv init' "$HOME/.bashrc" 2>/dev/null; then
    {
      echo ''
      echo '# Pyenv configuration'
      echo 'export PYENV_ROOT="$HOME/.pyenv"'
      echo 'export PATH="$PYENV_ROOT/bin:$PATH"'
      echo 'eval "$(pyenv init --path)"'
      echo 'eval "$(pyenv init -)"'
    } >>"$HOME/.bashrc"
  fi
  log_success "Pyenv installed and configured"
else
  # pyenv carries its list of installable Pythons as build scripts, so a pyenv
  # cloned months ago cannot install anything released since. Refresh it before
  # asking for "the latest" (issue #112).
  log_info "Pyenv already installed; refreshing it..."
  git -C "$HOME/.pyenv" pull --ff-only 2>/dev/null || log_warning "Could not update pyenv"
fi

# Load pyenv for current session
export PYENV_ROOT="$HOME/.pyenv"
export PATH="$PYENV_ROOT/bin:$PATH"
if command -v pyenv >/dev/null 2>&1; then
  eval "$(pyenv init --path)"
  eval "$(pyenv init -)"
  log_success "Pyenv loaded for current session"

  # Install latest stable Python version
  log_info "Installing latest stable Python version..."
  LATEST_PYTHON=$(pyenv install --list | grep -E '^\s*[0-9]+\.[0-9]+\.[0-9]+$' | tail -1 | tr -d '[:space:]')

  if [ -n "$LATEST_PYTHON" ]; then
    log_info "Installing Python $LATEST_PYTHON..."
    if ! pyenv versions --bare | grep -q "^${LATEST_PYTHON}$"; then
      pyenv install "$LATEST_PYTHON"
    else
      log_info "Python $LATEST_PYTHON already installed."
    fi

    log_info "Setting Python $LATEST_PYTHON as global default..."
    pyenv global "$LATEST_PYTHON"

    # One Python per image (issue #112): a refreshed layer must not stack the
    # new interpreter on top of the one the cached image already carried.
    for installed in $(pyenv versions --bare 2>/dev/null); do
      if [ "$installed" != "$LATEST_PYTHON" ]; then
        log_info "Removing extra Python $installed (keeping $LATEST_PYTHON)"
        pyenv uninstall -f "$installed" || log_warning "Could not uninstall Python $installed"
      fi
    done
    pyenv rehash

    log_success "Python version manager setup complete"
    python --version
  fi
fi

# Build-time invariant: exactly one Python under ~/.pyenv/versions.
if command -v assert_single_runtime_versions >/dev/null 2>&1; then
  assert_single_runtime_versions
fi

log_success "Python installation complete"
