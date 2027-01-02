#!/usr/bin/env bash
# Rocq/Coq theorem prover installation via Opam
# Usage: curl -fsSL <url> | bash  OR  bash install.sh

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

log_step "Installing Rocq/Coq via Opam"

# Note: bubblewrap is provided by essentials-box or the Dockerfile.

# --- Opam ---
if ! command_exists opam; then
  log_info "Installing Opam (OCaml package manager)..."

  # Install opam binary to user-writable location
  OPAM_BIN_DIR="$HOME/.local/bin"
  mkdir -p "$OPAM_BIN_DIR"
  export PATH="$OPAM_BIN_DIR:$PATH"
  # The install script asks: 1) path [/usr/local/bin], 2) create dir? [Y/n]
  printf '%s\n%s\n' "$OPAM_BIN_DIR" "Y" | bash -c "sh <(curl -fsSL https://opam.ocaml.org/install.sh) --no-backup" || {
    # Fallback: download opam binary directly
    ARCH="$(uname -m)"
    case "$ARCH" in
      x86_64) OPAM_ARCH="x86_64" ;;
      aarch64) OPAM_ARCH="arm64" ;;
      *) OPAM_ARCH="$ARCH" ;;
    esac
    # /releases/latest/download/<asset> only works when <asset> exists in the
    # newest release — "opam-2.3.0-..." stopped existing the day 2.4 shipped, so
    # this fallback had been 404ing. Resolve the current tag instead (issue #112).
    if ! command -v resolve_opam_version >/dev/null 2>&1; then
      resolve_opam_version() { echo "${OPAM_VERSION:-2.5.2}"; }
    fi
    OPAM_BIN_VERSION="$(resolve_opam_version)"
    curl -fsSL "https://github.com/ocaml/opam/releases/download/${OPAM_BIN_VERSION}/opam-${OPAM_BIN_VERSION}-${OPAM_ARCH}-linux" -o "$OPAM_BIN_DIR/opam" \
      && chmod +x "$OPAM_BIN_DIR/opam" || true
  }

  if command_exists opam; then
    log_success "Opam installed successfully"
  fi
else
  log_info "Opam already installed."
fi

# Initialize opam and install Rocq
if command_exists opam; then
  if [ ! -d "$HOME/.opam" ]; then
    log_info "Initializing Opam..."
    opam init --bare --disable-sandboxing --auto-setup -y || exit 1
    log_success "Opam initialized"
  fi

  # Solve OCaml and Rocq together. A normal init can build a newer
  # compiler only to replace it when installing the prover (issue #156).
  if ! opam switch list --short | grep -Fx default >/dev/null; then
    opam switch create default --empty -y || exit 1
  fi
  opam_env=$(opam env --switch=default --set-switch) || exit 1
  eval "$opam_env" || exit 1

  ROCQ_ACCESSIBLE=false
  if command -v rocq &>/dev/null && rocq -v &>/dev/null; then
    ROCQ_ACCESSIBLE=true
  elif command -v rocqc &>/dev/null; then
    ROCQ_ACCESSIBLE=true
  elif command -v coqc &>/dev/null; then
    ROCQ_ACCESSIBLE=true
  fi

  if [ "$ROCQ_ACCESSIBLE" = false ]; then
    log_info "Installing Rocq Prover (this may take several minutes)..."
    opam repo add rocq-released https://rocq-prover.org/opam/released 2>/dev/null || true
    opam update 2>/dev/null || true

    opam install rocq-prover -y || opam install coq -y || true

    eval "$(opam env --switch=default --set-switch)"
  else
    log_info "Rocq Prover already installed."
  fi

  if ! grep -q 'opam env' "$HOME/.bashrc" 2>/dev/null; then
    {
      echo ''
      echo '# Opam (OCaml/Rocq) configuration'
      echo 'test -r $HOME/.opam/opam-init/init.sh && . $HOME/.opam/opam-init/init.sh > /dev/null 2> /dev/null || true'
    } >>"$HOME/.bashrc"
  fi
fi

if ! { { command_exists rocq && rocq -v; } \
  || { command_exists rocqc && rocqc --version; } \
  || { command_exists coqc && coqc --version; }; }; then
  log_warning "Rocq/Coq installation failed: no working prover executable"
  exit 1
fi

# Ensure .opam directory exists (required for COPY --from in full-box)
if [ ! -d "$HOME/.opam" ]; then
  log_warning "Opam directory not found - creating minimal structure"
  mkdir -p "$HOME/.opam"
fi

log_success "Rocq/Coq installation complete"
