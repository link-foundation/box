#!/usr/bin/env bash
set -euo pipefail

# Full Box Installation Script
# Installs all additional language runtimes and development tools
# on top of the essentials-box (which already includes JS + git identity tools).
#
# Architecture:
#   JS box → essentials-box → full-box (this script)
#
# Each language installer is a standalone script under ubuntu/24.04/<language>/install.sh.

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
if [ -f "$SCRIPT_DIR/../common.sh" ]; then
  source "$SCRIPT_DIR/../common.sh"
elif [ -f "/tmp/common.sh" ]; then
  source "/tmp/common.sh"
else
  # Inline fallback logging
  log_info() { echo "[*] $1"; }
  log_success() { echo "[✓] $1"; }
  log_warning() { echo "[!] $1"; }
  log_error() { echo "[✗] $1"; }
  log_note() { echo "[i] $1"; }
  log_step() { echo "==> $1"; }
  command_exists() { command -v "$1" &>/dev/null; }
  maybe_sudo() { if [ "$EUID" -eq 0 ]; then "$@"; elif command -v sudo &>/dev/null; then sudo "$@"; else "$@"; fi; }
  apt_update_with_retry() { maybe_sudo apt-get update -y -o Acquire::Retries=3; }
fi

log_step "Installing Full Box (on top of essentials)"

# --- Install additional system packages ---
log_step "Installing additional system packages"

apt_update_with_retry

# .NET SDK — channel resolved at build time (issue #112), not hardcoded
DOTNET_SDK_CHANNEL="$(resolve_dotnet_apt_channel 2>/dev/null || echo "${DOTNET_CHANNEL:-10.0}")"
log_info "Installing .NET SDK ${DOTNET_SDK_CHANNEL}..."
maybe_sudo apt-get install -y "dotnet-sdk-${DOTNET_SDK_CHANNEL}"
log_success ".NET SDK installed"

# C/C++ tools
log_info "Installing C/C++ development tools..."
maybe_sudo apt-get install -y cmake clang llvm lld
log_success "C/C++ tools installed"

# Assembly tools
log_info "Installing Assembly tools..."
ARCH=$(uname -m)
if [ "$ARCH" = "x86_64" ]; then
  maybe_sudo apt-get install -y nasm fasm
  log_success "Assembly tools installed (NASM + FASM)"
else
  maybe_sudo apt-get install -y nasm
  log_success "Assembly tools installed (NASM only)"
fi

# R language — CRAN's maintained build when reachable, distro R otherwise
log_info "Installing R statistical language..."
if command -v add_cran_repo >/dev/null 2>&1 && add_cran_repo; then
  apt_update_with_retry
fi
maybe_sudo apt-get install -y r-base
log_success "R language installed"

# expect (interactive automation tool, used by hive-mind workflows)
log_info "Installing expect..."
maybe_sudo apt-get install -y expect
log_success "expect installed"

# Note: Common build dependencies (build-essential, libssl-dev, zlib1g-dev,
# libyaml-dev, etc.) are already installed in the essentials-box layer.

# Bubblewrap (needed by Rocq/Opam)
log_info "Installing bubblewrap..."
maybe_sudo apt-get install -y bubblewrap
log_success "Bubblewrap installed"

# --- Prepare Homebrew directory ---
log_step "Preparing Homebrew directory"
if [ ! -d /home/linuxbrew/.linuxbrew ]; then
  maybe_sudo mkdir -p /home/linuxbrew/.linuxbrew
  if id "box" &>/dev/null; then
    maybe_sudo chown -R box:box /home/linuxbrew
  fi
else
  if id "box" &>/dev/null; then
    maybe_sudo chown -R box:box /home/linuxbrew
  fi
fi

# --- Install all language runtimes as box user ---
log_step "Installing language runtimes as box user"

cat >/tmp/full-box-user-setup.sh <<'EOF_FULL_SETUP'
#!/usr/bin/env bash
set -euo pipefail

log_info() { echo "[*] $1"; }
log_success() { echo "[✓] $1"; }
log_warning() { echo "[!] $1"; }
log_note() { echo "[i] $1"; }
log_step() { echo "==> $1"; }
command_exists() { command -v "$1" &>/dev/null; }

# Ensure JS tools are available (installed by essentials/JS box)
export BUN_INSTALL="$HOME/.bun"
export DENO_INSTALL="$HOME/.deno"
export NVM_DIR="$HOME/.nvm"
export PATH="$BUN_INSTALL/bin:$DENO_INSTALL/bin:$PATH"
[ -s "$NVM_DIR/nvm.sh" ] && \. "$NVM_DIR/nvm.sh"

# These scripts must also work standalone. test-issue142-pyenv.sh exercises
# each copy. Stage all four clones together so a failed plugin cannot leave
# a partial ~/.pyenv that the installer refuses to resume.
bootstrap_pyenv() (
  if [[ -e "$HOME/.pyenv" || -L "$HOME/.pyenv" ]]; then
    [[ -x "$HOME/.pyenv/bin/pyenv" ]] || { echo "Incomplete existing ~/.pyenv" >&2; exit 1; }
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
      [[ -x "$stage/root/bin/pyenv" ]] || { echo "Installer did not provide pyenv" >&2; exit 1; }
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

# --- Python (Pyenv) ---
log_step "Installing Python"
if [ ! -x "$HOME/.pyenv/bin/pyenv" ]; then
  bootstrap_pyenv
  if ! grep -q 'pyenv init' "$HOME/.bashrc" 2>/dev/null; then
    {
      echo ''
      echo '# Pyenv configuration'
      echo 'export PYENV_ROOT="$HOME/.pyenv"'
      echo 'export PATH="$PYENV_ROOT/bin:$PATH"'
      echo 'eval "$(pyenv init --path)"'
      echo 'eval "$(pyenv init -)"'
    } >> "$HOME/.bashrc"
  fi
fi

export PYENV_ROOT="$HOME/.pyenv"
export PATH="$PYENV_ROOT/bin:$PATH"
if command -v pyenv >/dev/null 2>&1; then
  eval "$(pyenv init --path)"
  eval "$(pyenv init -)"
  LATEST_PYTHON=$(pyenv install --list | grep -E '^\s*[0-9]+\.[0-9]+\.[0-9]+$' | tail -1 | tr -d '[:space:]')
  if [ -n "$LATEST_PYTHON" ]; then
    if ! pyenv versions --bare | grep -q "^${LATEST_PYTHON}$"; then
      pyenv install "$LATEST_PYTHON"
    fi
    pyenv global "$LATEST_PYTHON"
  fi
fi

# --- Go ---
log_step "Installing Go"
if [ ! -d "$HOME/.go" ] && [ ! -d "/usr/local/go" ]; then
  ARCH=$(uname -m)
  case "$ARCH" in
    x86_64) GO_ARCH="amd64" ;;
    aarch64) GO_ARCH="arm64" ;;
    *) GO_ARCH="" ;;
  esac
  if [ -n "$GO_ARCH" ]; then
    GO_VERSION=$(curl -sL 'https://go.dev/VERSION?m=text' | head -n1)
    if [ -n "$GO_VERSION" ]; then
      TEMP_DIR=$(mktemp -d)
      curl -sL "https://go.dev/dl/${GO_VERSION}.linux-${GO_ARCH}.tar.gz" -o "$TEMP_DIR/go.tar.gz"
      mkdir -p "$HOME/.go"
      tar -xzf "$TEMP_DIR/go.tar.gz" -C "$HOME/.go" --strip-components=1
      rm -rf "$TEMP_DIR"
      if ! grep -q 'GOROOT.*\.go' "$HOME/.bashrc" 2>/dev/null; then
        {
          echo ''
          echo '# Go configuration'
          echo 'export GOROOT="$HOME/.go"'
          echo 'export GOPATH="$HOME/.go/path"'
          echo 'export PATH="$GOROOT/bin:$GOPATH/bin:$PATH"'
        } >> "$HOME/.bashrc"
      fi
      export GOROOT="$HOME/.go"
      export GOPATH="$HOME/.go/path"
      export PATH="$GOROOT/bin:$GOPATH/bin:$PATH"
      mkdir -p "$GOPATH"
    fi
  fi
fi

# --- Rust ---
log_step "Installing Rust"
if [ ! -d "$HOME/.cargo" ]; then
  curl --proto '=https' --tlsv1.2 -sSf https://sh.rustup.rs | sh -s -- -y
  [ -f "$HOME/.cargo/env" ] && \. "$HOME/.cargo/env"
fi

# --- Java (SDKMAN) ---
log_step "Installing Java"
if [ ! -d "$HOME/.sdkman" ]; then
  (
    installer=$(mktemp) || exit 1
    trap 'rm -f "$installer"' EXIT
    curl -fsSL "https://get.sdkman.io?rcupdate=false&ci=true" >"$installer" || exit 1
    [[ -s "$installer" ]] && bash -n "$installer" && bash <"$installer"
  )
  if ! grep -q 'sdkman-init.sh' "$HOME/.bashrc" 2>/dev/null; then
    {
      echo ''
      echo '# SDKMAN configuration'
      echo 'export SDKMAN_DIR="$HOME/.sdkman"'
      echo '[ -s "$HOME/.sdkman/bin/sdkman-init.sh" ] && . "$HOME/.sdkman/bin/sdkman-init.sh"'
    } >> "$HOME/.bashrc"
  fi
fi

export SDKMAN_DIR="$HOME/.sdkman"
if [ -s "$SDKMAN_DIR/bin/sdkman-init.sh" ]; then
  set +u
  source "$SDKMAN_DIR/bin/sdkman-init.sh"
  set -u

  JAVA_MAJOR="$(resolve_java_lts_major 2>/dev/null || echo "${JAVA_VERSION:-25}")"
  if ! sdk list java 2>/dev/null | grep "${JAVA_MAJOR}.*tem.*installed" >/dev/null; then
    set +u
    sdk install java "${JAVA_MAJOR}-tem" < /dev/null || sdk install java "${JAVA_MAJOR}-open" < /dev/null || true
    sdk default java "${JAVA_MAJOR}-tem" < /dev/null 2>/dev/null || true
    set -u
  fi
fi

# --- Kotlin (SDKMAN) ---
log_step "Installing Kotlin"
export SDKMAN_DIR="$HOME/.sdkman"
if [ -s "$SDKMAN_DIR/bin/sdkman-init.sh" ]; then
  set +u
  source "$SDKMAN_DIR/bin/sdkman-init.sh"
  set -u
  if ! command_exists kotlinr && ! command_exists kotlin; then
    set +u
    sdk install kotlin < /dev/null || true
    set -u
  fi
fi

# --- Lean (elan) ---
log_step "Installing Lean"
if [ ! -d "$HOME/.elan" ]; then
  curl https://elan.lean-lang.org/elan-init.sh -sSf | sh -s -- -y --default-toolchain stable
  [ -f "$HOME/.elan/env" ] && \. "$HOME/.elan/env"
  if ! grep -q 'elan' "$HOME/.bashrc" 2>/dev/null; then
    {
      echo ''
      echo '# Lean (elan) configuration'
      echo 'export PATH="$HOME/.elan/bin:$PATH"'
    } >> "$HOME/.bashrc"
  fi
fi

# --- Rocq/Coq (Opam) ---
log_step "Installing Rocq/Coq"
if ! command_exists opam; then
  bash -c "sh <(curl -fsSL https://opam.ocaml.org/install.sh) --no-backup" <<< "" || {
    sudo apt-get install -y opam || true
  }
fi

if command_exists opam; then
  if [ ! -d "$HOME/.opam" ]; then
    opam init --bare --disable-sandboxing --auto-setup -y || exit 1
  fi
  # Solve OCaml and Rocq together. A normal init can build a newer
  # compiler only to replace it when installing the prover (issue #156).
  if ! opam switch list --short | grep -Fx default >/dev/null; then
    opam switch create default --empty -y || exit 1
  fi
  opam_env=$(opam env --switch=default --set-switch) || exit 1
  eval "$opam_env" || exit 1

  ROCQ_ACCESSIBLE=false
  if command -v rocq &>/dev/null && rocq -v &>/dev/null; then ROCQ_ACCESSIBLE=true; fi
  if command -v rocqc &>/dev/null; then ROCQ_ACCESSIBLE=true; fi
  if command -v coqc &>/dev/null; then ROCQ_ACCESSIBLE=true; fi

  if [ "$ROCQ_ACCESSIBLE" = false ]; then
    opam repo add rocq-released https://rocq-prover.org/opam/released 2>/dev/null || true
    opam update 2>/dev/null || true
    opam install rocq-prover -y || opam install coq -y || true
    eval "$(opam env --switch=default --set-switch)"
  fi

  if ! grep -q 'opam env' "$HOME/.bashrc" 2>/dev/null; then
    {
      echo ''
      echo '# Opam (OCaml/Rocq) configuration'
      echo 'test -r $HOME/.opam/opam-init/init.sh && . $HOME/.opam/opam-init/init.sh > /dev/null 2> /dev/null || true'
    } >> "$HOME/.bashrc"
  fi
fi

if ! { { command_exists rocq && rocq -v; } ||
  { command_exists rocqc && rocqc --version; } ||
  { command_exists coqc && coqc --version; }; }; then
  log_error "Rocq/Coq installation failed: no working prover executable"
  exit 1
fi

bootstrap_homebrew() (
  local installer
  if ! installer=$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh); then
    echo "Fetching Homebrew installer from the GitHub contents API" >&2
    installer=$(curl -fsSL -H 'Accept: application/vnd.github.raw+json' 'https://api.github.com/repos/Homebrew/install/contents/install.sh?ref=HEAD') || exit 1
  fi
  [[ $installer == '#!'* ]] && bash -n <<<"$installer" || exit 1
  PATH="/home/linuxbrew/.linuxbrew/bin:$HOME/.linuxbrew/bin:$PATH" NONINTERACTIVE=1 /bin/bash -c "$installer"
)

# --- Homebrew + PHP ---
log_step "Installing Homebrew + PHP"
if ! command_exists brew; then
  bootstrap_homebrew 2>&1 || true

  if [[ -x /home/linuxbrew/.linuxbrew/bin/brew ]]; then
    eval "$(/home/linuxbrew/.linuxbrew/bin/brew shellenv)"
  elif [[ -x "$HOME/.linuxbrew/bin/brew" ]]; then
    eval "$("$HOME/.linuxbrew/bin/brew" shellenv)"
  fi

  BREW_PREFIX=$(brew --prefix 2>/dev/null || echo "/home/linuxbrew/.linuxbrew")
  if ! grep -q "brew shellenv" "$HOME/.profile" 2>/dev/null; then
    echo "eval \"\$($BREW_PREFIX/bin/brew shellenv)\"" >> "$HOME/.profile"
  fi
  if ! grep -q "brew shellenv" "$HOME/.bashrc" 2>/dev/null; then
    echo "eval \"\$($BREW_PREFIX/bin/brew shellenv)\"" >> "$HOME/.bashrc"
  fi
else
  eval "$(brew shellenv 2>/dev/null)" || true
fi

if command_exists brew; then
  if ! brew list --formula 2>/dev/null | grep -q "^php@"; then
    if ! brew tap | grep -q "shivammathur/php"; then
      brew tap shivammathur/php || true
    fi
    if brew tap | grep -q "shivammathur/php"; then
      export HOMEBREW_NO_ANALYTICS=1
      export HOMEBREW_NO_AUTO_UPDATE=1
      brew install php || true
      if brew list --formula 2>/dev/null | grep -E "^php(@[0-9.]+)?$" >/dev/null; then
        # `brew link` prints its "Warning:" lines on a *successful* link, so the
        # output was filtered - but `| grep -v "Warning" || true` made grep's status
        # the pipeline's and then discarded it, so a link that failed was
        # indistinguishable from one that worked. The filter belongs on the output;
        # the status belongs to brew. Anchoring the pattern also stops a line that
        # merely mentions a warning from being deleted with them. (issue #123)
        brew_link_out=""
        brew_link_status=0
        brew_link_out="$(brew link --overwrite --force php 2>&1)" || brew_link_status=$?
        if [ "$brew_link_status" -eq 0 ]; then
          printf '%s\n' "$brew_link_out" | grep -v '^Warning' || true
        else
          printf '%s\n' "$brew_link_out"
          log_warning "brew link --overwrite --force php failed (exit $brew_link_status)"
        fi
        BREW_PREFIX=$(brew --prefix 2>/dev/null || echo "")
        if [[ -n "$BREW_PREFIX" && -d "$BREW_PREFIX/opt/php" ]]; then
          export PATH="$BREW_PREFIX/opt/php/bin:$BREW_PREFIX/opt/php/sbin:$PATH"
          if ! grep -q "opt/php/bin" "$HOME/.bashrc" 2>/dev/null; then
            cat >> "$HOME/.bashrc" << 'PHP_PATH_EOF'

# PHP PATH configuration
export PATH="$(brew --prefix)/opt/php/bin:$(brew --prefix)/opt/php/sbin:$PATH"
PHP_PATH_EOF
          fi
        fi
      fi
    fi
  fi
fi

# --- Perl (Perlbrew) ---
log_step "Installing Perl"
if [ ! -d "$HOME/.perl5" ]; then
  export PERLBREW_ROOT="$HOME/.perl5"
  (
    installer=$(mktemp) || exit 1
    trap 'rm -f "$installer"' EXIT
    curl -fsSL "https://install.perlbrew.pl" >"$installer" || exit 1
    [[ -s "$installer" ]] && bash -n "$installer" || exit 1
    bash <"$installer" && exit 0
    status=$?
    # install.perlbrew.pl exits 4 if its final patchperl fetch fails.
    # Retry that step alone, preserving perlbrew's pinned URL and checks.
    [[ $status == 4 && -x "$PERLBREW_ROOT/bin/perlbrew" ]] || exit "$status"
    for delay in 2 4; do
      echo "Retrying perlbrew install-patchperl in ${delay}s" >&2
      sleep "$delay"
      if "$PERLBREW_ROOT/bin/perlbrew" -f -q install-patchperl && [[ -x "$PERLBREW_ROOT/bin/patchperl" ]]; then
        exit 0
      fi
    done
    exit 4
  )

  if ! grep -q 'perlbrew' "$HOME/.bashrc" 2>/dev/null; then
    {
      echo ''
      echo '# Perlbrew configuration'
      echo 'if [ -n "$PS1" ]; then'
      echo '  export PERLBREW_ROOT="$HOME/.perl5"'
      echo '  [ -f "$PERLBREW_ROOT/etc/bashrc" ] && source "$PERLBREW_ROOT/etc/bashrc"'
      echo 'fi'
    } >> "$HOME/.bashrc"
  fi

  if [ -f "$PERLBREW_ROOT/etc/bashrc" ]; then
    sed -i 's/\$1/${1:-}/g' "$PERLBREW_ROOT/etc/bashrc" 2>/dev/null || true
    sed -i 's/\$PERLBREW_LIB/${PERLBREW_LIB:-}/g' "$PERLBREW_ROOT/etc/bashrc" 2>/dev/null || true
    sed -i 's/\$outsep/${outsep:-}/g' "$PERLBREW_ROOT/etc/bashrc" 2>/dev/null || true

    set +u
    source "$PERLBREW_ROOT/etc/bashrc"
    set -u

    PERLBREW_OUTPUT=$(perlbrew available 2>&1 || true)
    LATEST_PERL=$(echo "$PERLBREW_OUTPUT" | grep -oE 'perl-5\.[0-9]+\.[0-9]+' | head -1 || true)
    if [ -n "$LATEST_PERL" ]; then
      if ! perlbrew list | grep -q "$LATEST_PERL"; then
        perlbrew install -j 2 "$LATEST_PERL" --notest || exit 1
      fi
      if perlbrew list | grep -q "$LATEST_PERL"; then
        perlbrew switch "$LATEST_PERL"
      fi
    fi
  fi
fi

# --- Ruby (rbenv) ---
log_step "Installing Ruby"
if [ ! -d "$HOME/.rbenv" ]; then
  git clone https://github.com/rbenv/rbenv.git "$HOME/.rbenv"
  mkdir -p "$HOME/.rbenv/plugins"
  git clone https://github.com/rbenv/ruby-build.git "$HOME/.rbenv/plugins/ruby-build"

  if ! grep -q 'rbenv init' "$HOME/.bashrc" 2>/dev/null; then
    {
      echo ''
      echo '# rbenv configuration'
      echo 'export PATH="$HOME/.rbenv/bin:$PATH"'
      echo 'eval "$(rbenv init - bash)"'
    } >> "$HOME/.bashrc"
  fi

  export PATH="$HOME/.rbenv/bin:$PATH"
  eval "$(rbenv init - bash)"

  LATEST_RUBY=$(rbenv install -l 2>/dev/null | grep -E '^[[:space:]]*[0-9]+\.[0-9]+\.[0-9]+$' | tail -1 | tr -d '[:space:]')
  if [ -n "$LATEST_RUBY" ]; then
    if ! rbenv versions --bare 2>/dev/null | grep -E "^${LATEST_RUBY}$" >/dev/null; then
      rbenv install "$LATEST_RUBY"
    fi
    rbenv global "$LATEST_RUBY"
  fi
fi

# --- Swift ---
log_step "Installing Swift"
if ! command_exists swift; then
  ARCH=$(uname -m)
  case "$ARCH" in
    x86_64) SWIFT_DIR="ubuntu2404"; SWIFT_FILE_SUFFIX="ubuntu24.04" ;;
    aarch64) SWIFT_DIR="ubuntu2404-aarch64"; SWIFT_FILE_SUFFIX="ubuntu24.04-aarch64" ;;
    *) SWIFT_DIR=""; SWIFT_FILE_SUFFIX="" ;;
  esac

  if [ -n "$SWIFT_DIR" ]; then
    # Newest release that actually ships a build for this Ubuntu/arch (#112).
    SWIFT_RELEASE="RELEASE"
    if ! command -v remote_file_exists >/dev/null 2>&1; then
      # -L matters: download.swift.org redirects a missing tarball to
      # swift.org/404.html, and curl treats the 302 itself as success.
      remote_file_exists() { curl -fsSIL --max-time 30 "$1" >/dev/null 2>&1; }
    fi
    SWIFT_CANDIDATES="$(resolve_swift_versions 2>/dev/null || echo "${SWIFT_VERSION:-6.3.3}")"
    SWIFT_VERSION=""
    SWIFT_URL=""
    for candidate in $SWIFT_CANDIDATES; do
      candidate_package="swift-${candidate}-${SWIFT_RELEASE}-${SWIFT_FILE_SUFFIX}"
      candidate_url="https://download.swift.org/swift-${candidate}-release/${SWIFT_DIR}/swift-${candidate}-${SWIFT_RELEASE}/${candidate_package}.tar.gz"
      if remote_file_exists "$candidate_url"; then
        SWIFT_VERSION="$candidate"
        SWIFT_PACKAGE="$candidate_package"
        SWIFT_URL="$candidate_url"
        break
      fi
    done

    TEMP_DIR=$(mktemp -d)
    if [ -n "$SWIFT_URL" ] && curl -fsSL "$SWIFT_URL" -o "$TEMP_DIR/swift.tar.gz"; then
      mkdir -p "$HOME/.swift"
      tar -xzf "$TEMP_DIR/swift.tar.gz" -C "$TEMP_DIR"
      cp -r "$TEMP_DIR/${SWIFT_PACKAGE}/usr" "$HOME/.swift/"
      rm -rf "$TEMP_DIR"

      if ! grep -q 'swift' "$HOME/.bashrc" 2>/dev/null; then
        {
          echo ''
          echo '# Swift configuration'
          echo 'export PATH="$HOME/.swift/usr/bin:$PATH"'
        } >> "$HOME/.bashrc"
      fi
      export PATH="$HOME/.swift/usr/bin:$PATH"
    else
      rm -rf "$TEMP_DIR"
    fi
  fi
fi

# --- Installation Summary ---
log_step "Installation Summary"

echo ""
echo "System & Development Tools:"
command_exists gh && log_success "GitHub CLI: $(gh --version | head -n1)" || true
command_exists gh-setup-git-identity && log_success "gh-setup-git-identity: installed" || true
command_exists glab && log_success "GitLab CLI: $(glab --version | head -n1)" || true
command_exists glab-setup-git-identity && log_success "glab-setup-git-identity: installed" || true
command_exists git && log_success "Git: $(git --version)" || true
command_exists bun && log_success "Bun: $(bun --version)" || true
command_exists deno && log_success "Deno: $(deno --version | head -n1)" || true
command_exists node && log_success "Node.js: $(node --version)" || true
command_exists python && log_success "Python: $(python --version)" || true
command_exists go && log_success "Go: $(go version)" || true
command_exists rustc && log_success "Rust: $(rustc --version)" || true
command_exists java && log_success "Java: $(java -version 2>&1 | head -n1)" || true
KOTLIN_RUNNER=$(command -v kotlinr || command -v kotlin) && KOTLIN_VERSION=$("$KOTLIN_RUNNER" -version 2>&1) && log_success "Kotlin: $KOTLIN_VERSION" || true
command_exists lean && log_success "Lean: $(lean --version)" || true
command_exists R && log_success "R: $(R --version | head -n1)" || true
command_exists ruby && log_success "Ruby: $(ruby --version)" || true
command_exists swift && log_success "Swift: $(swift --version 2>&1 | head -n1)" || true
command_exists brew && log_success "Homebrew: $(brew --version 2>/dev/null | head -n1)" || true
command_exists php && log_success "PHP: $(php --version 2>/dev/null | head -n1)" || true
command_exists perl && log_success "Perl: $(perl --version | head -n 2 | tail -n 1 | sed 's/^[[:space:]]*//')" || true
command_exists opam && log_success "Opam: $(opam --version)" || true

echo ""
EOF_FULL_SETUP

chmod +x /tmp/full-box-user-setup.sh
if [ "$EUID" -eq 0 ]; then
  su - box -c "bash /tmp/full-box-user-setup.sh"
else
  sudo -i -u box bash /tmp/full-box-user-setup.sh
fi
rm -f /tmp/full-box-user-setup.sh

# --- Final cleanup ---
log_step "Final cleanup"
maybe_sudo apt-get clean
maybe_sudo apt-get autoclean
maybe_sudo apt-get autoremove -y
maybe_sudo rm -rf /var/lib/apt/lists/* /tmp/* /var/tmp/*

log_step "Full Box setup complete!"
log_success "All components installed successfully"
log_note "Please restart your shell or run: source ~/.bashrc"
