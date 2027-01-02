#!/usr/bin/env bash
set -euo pipefail

# Box Environment Installation Script
# This script installs common language runtimes for a development box.
# It is AI-agnostic - no AI tools or assistants are included.
# Based on: https://github.com/link-assistant/hive-mind/blob/main/scripts/ubuntu-24-server-install.sh
#
# Usage: ./ubuntu-24-server-install.sh [--verbose]
#
#   --verbose  trace what the script resolves, generates and hands to the box
#              user, and run the generated box-user script under `set -x`.
#              Off by default. Also settable with BOX_VERBOSE=1, which is the
#              only way to reach it through `curl ... | bash`.

BOX_VERBOSE="${BOX_VERBOSE:-0}"

while [ $# -gt 0 ]; do
  case "$1" in
    -v | --verbose)
      BOX_VERBOSE=1
      shift
      ;;
    -h | --help)
      sed -n '4,14p' "$0" | sed 's/^# \?//'
      exit 0
      ;;
    --)
      shift
      break
      ;;
    *)
      echo "ubuntu-24-server-install.sh: unknown argument $1" >&2
      exit 2
      ;;
  esac
done

# Color codes for enhanced output (disabled in non-TTY)
if [ -t 1 ]; then
  RED='\033[0;31m'
  GREEN='\033[0;32m'
  YELLOW='\033[1;33m'
  BLUE='\033[0;34m'
  CYAN='\033[0;36m'
  NC='\033[0m' # No Color
else
  RED=''
  GREEN=''
  YELLOW=''
  BLUE=''
  CYAN=''
  NC=''
fi

# Enhanced logging functions
log_info() { echo -e "${BLUE}[*]${NC} $1"; }
log_success() { echo -e "${GREEN}[✓]${NC} $1"; }
log_warning() { echo -e "${YELLOW}[!]${NC} $1"; }
log_error() { echo -e "${RED}[✗]${NC} $1"; }
log_note() { echo -e "${CYAN}[i]${NC} $1"; }
log_step() { echo -e "\n${GREEN}==>${NC} ${BLUE}$1${NC}\n"; }

# Debug output, silent unless --verbose / BOX_VERBOSE=1 (issue #115).
log_debug() {
  [ "$BOX_VERBOSE" = "1" ] && echo -e "${CYAN}[debug]${NC} $1" || true
}

# Check if a command exists (silent)
command_exists() {
  command -v "$1" &>/dev/null
}

# =============================================================================
# Build-time version policy (shared with the Docker boxes)
# =============================================================================
# The version resolvers live in ubuntu/24.04/common.sh so this bare-metal
# installer and the images cannot drift apart (issue #112). common.sh is sourced
# in a subshell only, so it can never clobber this script's own helpers; when it
# is unavailable (plain `curl | bash` with no checkout and no network) every
# lookup degrades to the pin passed as the second argument.
BOX_COMMON_SH_URL="${BOX_COMMON_SH_URL:-https://raw.githubusercontent.com/link-foundation/box/main/ubuntu/24.04/common.sh}"
BOX_COMMON_SH=""

locate_box_common_sh() {
  local script_dir="" candidate
  if [ -n "${BASH_SOURCE[0]:-}" ] && [ -f "${BASH_SOURCE[0]}" ]; then
    script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
  fi
  for candidate in "${script_dir:+$script_dir/../ubuntu/24.04/common.sh}" /tmp/common.sh; do
    if [ -n "$candidate" ] && [ -f "$candidate" ]; then
      BOX_COMMON_SH="$candidate"
      return 0
    fi
  done
  if curl -fsSL --max-time 20 "$BOX_COMMON_SH_URL" -o /tmp/box-common.sh 2>/dev/null; then
    BOX_COMMON_SH="/tmp/box-common.sh"
    return 0
  fi
  return 1
}

# box_resolve <resolver-function> <fallback>
box_resolve() {
  local fn="$1" fallback="$2" out=""
  if [ -n "$BOX_COMMON_SH" ]; then
    # shellcheck source=/dev/null  # resolved at runtime by locate_box_common_sh
    out=$( (
      set +eu
      . "$BOX_COMMON_SH" >/dev/null 2>&1
      "$fn" 2>/dev/null
    )) || out=""
  fi
  if [ -n "$out" ]; then
    echo "$out"
  else
    echo "$fallback"
  fi
}

# Run command with sudo only if not root and sudo is available
maybe_sudo() {
  if [ "$EUID" -eq 0 ]; then
    "$@"
  elif command_exists sudo; then
    sudo "$@"
  else
    "$@"
  fi
}

apt_update_with_retry() {
  local max_retries="${APT_UPDATE_MAX_RETRIES:-5}"
  local initial_delay="${APT_UPDATE_INITIAL_DELAY:-5}"
  local attempt=1
  local delay="$initial_delay"

  while [ "$attempt" -le "$max_retries" ]; do
    log_info "Updating apt sources (attempt ${attempt}/${max_retries})..."
    if maybe_sudo apt-get update -y \
      -o Acquire::Retries=3 \
      -o Acquire::http::Timeout=30 \
      -o Acquire::https::Timeout=30; then
      log_success "Apt sources updated"
      return 0
    fi

    if [ "$attempt" -eq "$max_retries" ]; then
      log_error "Apt update failed after ${max_retries} attempts"
      return 1
    fi

    log_warning "Apt update failed; clearing apt list state and retrying in ${delay}s"
    maybe_sudo rm -rf /var/lib/apt/lists/partial /var/lib/apt/lists/*
    sleep "$delay"
    attempt=$((attempt + 1))
    delay=$((delay * 2))
  done
}

# --- Pre-flight Checks ---
log_step "Running pre-flight checks"

# Check if running as root or with sudo access
if [ "$EUID" -ne 0 ] && ! sudo -n true 2>/dev/null; then
  log_error "This script requires sudo access. Please run with sudo or ensure user has sudo privileges."
  exit 1
fi

# Check Ubuntu version
if [ -f /etc/os-release ]; then
  source /etc/os-release
  if [[ "$ID" != "ubuntu" ]]; then
    log_warning "This script is designed for Ubuntu. Detected: $ID"
    log_note "Continuing anyway, but some steps may fail..."
  fi

  if [[ "$VERSION_ID" != "24.04" ]] && [[ "$VERSION_ID" != "24.10" ]]; then
    log_warning "This script is tested on Ubuntu 24.x. Detected: $VERSION_ID"
    log_note "Continuing anyway, but compatibility issues may occur..."
  else
    log_success "Ubuntu $VERSION_ID detected"
  fi
fi

# Check available disk space (need at least 15GB free)
AVAILABLE_GB=$(df / | awk 'NR==2 {print int($4/1024/1024)}')
if [ "$AVAILABLE_GB" -lt 15 ]; then
  log_warning "Low disk space detected: ${AVAILABLE_GB}GB available"
  log_warning "Recommended: at least 15GB free space"
else
  log_success "Sufficient disk space available: ${AVAILABLE_GB}GB"
fi

# Check internet connectivity
if ping -c 1 -W 5 google.com &>/dev/null; then
  log_success "Internet connectivity confirmed"
else
  log_warning "Ping test failed (may be expected in Docker environments)"
fi

log_success "Pre-flight checks passed"

log_step "Starting box environment setup"

# --- Create box user if missing ---
if id "box" &>/dev/null; then
  log_info "box user already exists."
else
  log_info "Creating box user..."
  useradd -m -d /home/box -s /bin/bash box 2>/dev/null || {
    log_warning "User creation with useradd failed, trying adduser..."
    adduser --disabled-password --gecos "" --home /home/box box
  }
  passwd -d box 2>/dev/null || log_note "Could not remove password requirement"
  usermod -aG sudo box 2>/dev/null || log_note "Could not add to sudo group"
  # `useradd -m` copies /etc/skel only when it creates the home directory
  # itself. Over a directory that already exists it prints
  #   useradd: warning: the home directory /home/box already exists.
  #   useradd: Not copying any file from skel directory into it.
  # and leaves the user without ~/.profile, which is the file that sources
  # ~/.bashrc for an interactive *login* shell - so `su - box` and every ssh
  # session would miss the PATH lines the install scripts append to ~/.bashrc.
  # skel's .bashrc is deliberately not among the files copied back;
  # ubuntu/24.04/js/Dockerfile explains why. Never overwrites, so a re-run is a
  # no-op. (issue #123)
  for skel_file in .profile .bash_logout; do
    if [ -f "/etc/skel/$skel_file" ] && [ ! -e "/home/box/$skel_file" ]; then
      cp -a "/etc/skel/$skel_file" "/home/box/$skel_file"
      chown box:box "/home/box/$skel_file"
    fi
  done
  log_success "box user created and configured"
fi

# --- Function: apt safe update ---
apt_update_safe() {
  log_info "Updating apt sources..."
  for f in /etc/apt/sources.list.d/*.list; do
    if [ -f "$f" ] && ! grep -Eq "^deb " "$f"; then
      log_warning "Removing malformed apt source: $f"
      maybe_sudo rm -f "$f"
    fi
  done
  apt_update_with_retry || true
}

# --- Function: cleanup disk ---
apt_cleanup() {
  log_info "Cleaning up apt cache and temporary files..."
  maybe_sudo apt-get clean
  maybe_sudo apt-get autoclean
  maybe_sudo apt-get autoremove -y
  maybe_sudo rm -rf /var/lib/apt/lists/* /tmp/* /var/tmp/*
  log_success "Cleanup completed"
}

# --- Function: cleanup duplicate APT sources ---
cleanup_duplicate_apt_sources() {
  log_info "Checking for duplicate APT sources..."
  local duplicates_found=false

  if [ -f /etc/apt/sources.list.d/microsoft-edge.list ] \
    && [ -f /etc/apt/sources.list.d/microsoft-edge-stable.list ]; then
    log_info "Found duplicate Microsoft Edge APT sources"
    maybe_sudo rm -f /etc/apt/sources.list.d/microsoft-edge.list
    duplicates_found=true
  fi

  if [ -f /etc/apt/sources.list.d/google-chrome.list ] \
    && [ -f /etc/apt/sources.list.d/google-chrome-stable.list ]; then
    log_info "Found duplicate Google Chrome APT sources"
    maybe_sudo rm -f /etc/apt/sources.list.d/google-chrome-stable.list
    duplicates_found=true
  fi

  if [ "$duplicates_found" = true ]; then
    log_success "Duplicate APT sources cleaned up"
  else
    log_success "No duplicate APT sources found"
  fi
}

# --- Ensure prerequisites ---
log_step "Installing system prerequisites"

locate_box_common_sh || log_warning "Version policy helpers unavailable; using pinned fallback versions"

NODE_MAJOR="$(box_resolve resolve_node_lts_major 24)"
NVM_INSTALL_VERSION="$(box_resolve resolve_nvm_version v0.40.7)"
JAVA_MAJOR="$(box_resolve resolve_java_lts_major 25)"
SWIFT_CANDIDATES="$(box_resolve resolve_swift_versions 6.3.3)"
SWIFT_CANDIDATES="${SWIFT_CANDIDATES//$'\n'/ }"
log_info "Resolved versions: Node ${NODE_MAJOR} LTS, nvm ${NVM_INSTALL_VERSION}, Java ${JAVA_MAJOR} LTS"
log_debug "Version policy source: ${BOX_COMMON_SH:-<none, using pinned fallbacks>}"

cleanup_duplicate_apt_sources
apt_update_safe

# The .NET channel has to be resolved after apt knows its sources: the resolver
# intersects Microsoft's active-LTS list with what this archive can install. The
# last-resort pin is 8.0 because that is the channel Ubuntu 24.04 ships in its
# own archive, so the install still succeeds without the version helpers.
DOTNET_SDK_CHANNEL="$(box_resolve resolve_dotnet_apt_channel 8.0)"
log_info "Installing essential development tools (.NET SDK ${DOTNET_SDK_CHANNEL})..."
maybe_sudo apt-get install -y wget curl unzip zip git sudo ca-certificates gnupg "dotnet-sdk-${DOTNET_SDK_CHANNEL}" build-essential expect screen
log_success "Essential tools installed"

# --- Install C/C++ Development Tools ---
log_info "Installing C/C++ development tools (CMake, Clang/LLVM)..."
sudo apt-get install -y cmake clang llvm lld
log_success "C/C++ development tools installed"

# --- Install Assembly Tools ---
log_info "Installing Assembly tools..."
# Note: GNU Assembler (as) is already installed as part of binutils (via build-essential)
# Note: llvm-mc is already installed as part of llvm package above
ARCH=$(uname -m)
if [ "$ARCH" = "x86_64" ]; then
  # FASM (Flat Assembler) is only available for x86-64 architecture
  maybe_sudo apt-get install -y nasm fasm
  log_success "Assembly tools installed (NASM + FASM)"
else
  # On non-x86 architectures (ARM64, etc.), only install NASM
  # FASM is not available as it's a self-compiling x86 assembler
  maybe_sudo apt-get install -y nasm
  log_success "Assembly tools installed (NASM only - FASM not available for $ARCH)"
fi

# --- Install R Language ---
# CRAN keeps a current R for every supported Ubuntu codename; the distro package
# is frozen at whatever shipped with the release (issue #112).
log_info "Installing R statistical language..."
# shellcheck source=/dev/null  # resolved at runtime by locate_box_common_sh
if [ -n "$BOX_COMMON_SH" ] && (
  set +eu
  . "$BOX_COMMON_SH" >/dev/null 2>&1
  add_cran_repo
) >/dev/null 2>&1; then
  log_success "CRAN repository configured"
  apt_update_safe
fi
maybe_sudo apt-get install -y r-base
log_success "R language installed"

# --- Install Ruby build dependencies ---
log_info "Installing Ruby build dependencies..."
maybe_sudo apt-get install -y libyaml-dev
log_success "Ruby build dependencies installed"

# --- Install Python build dependencies (required for pyenv) ---
log_info "Installing Python build dependencies..."
maybe_sudo apt-get install -y \
  libssl-dev \
  zlib1g-dev \
  libbz2-dev \
  libreadline-dev \
  libsqlite3-dev \
  libncursesw5-dev \
  xz-utils \
  tk-dev \
  libxml2-dev \
  libxmlsec1-dev \
  libffi-dev \
  liblzma-dev
log_success "Python build dependencies installed"

# --- GitHub CLI (install system-wide) ---
log_step "Installing GitHub CLI (system-wide)"
if ! command -v gh &>/dev/null; then
  log_info "Installing GitHub CLI..."
  maybe_sudo mkdir -p -m 755 /etc/apt/keyrings
  out=$(mktemp)
  wget -nv -O"$out" https://cli.github.com/packages/githubcli-archive-keyring.gpg
  cat "$out" | maybe_sudo tee /etc/apt/keyrings/githubcli-archive-keyring.gpg >/dev/null
  maybe_sudo chmod go+r /etc/apt/keyrings/githubcli-archive-keyring.gpg
  rm -f "$out"

  maybe_sudo mkdir -p -m 755 /etc/apt/sources.list.d
  echo "deb [arch=$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/githubcli-archive-keyring.gpg] https://cli.github.com/packages stable main" \
    | maybe_sudo tee /etc/apt/sources.list.d/github-cli.list >/dev/null

  apt_update_with_retry
  maybe_sudo apt-get install -y gh
  log_success "GitHub CLI installed"
else
  log_success "GitHub CLI already installed"
fi

# --- GitLab CLI (install system-wide) ---
log_step "Installing GitLab CLI (system-wide)"
if ! command -v glab &>/dev/null; then
  log_info "Installing GitLab CLI..."
  maybe_sudo apt-get install -y glab
  log_success "GitLab CLI installed"
else
  log_success "GitLab CLI already installed"
fi

# --- Detect Docker environment ---
is_docker=false
if [ "${DOCKER_BUILD:-}" = "1" ]; then
  is_docker=true
  log_note "Docker build environment detected via DOCKER_BUILD variable"
elif [ -f /.dockerenv ]; then
  is_docker=true
elif grep -qE 'docker|buildkit|containerd' /proc/1/cgroup 2>/dev/null; then
  is_docker=true
fi

if [ "$is_docker" = true ]; then
  log_step "Skipping swap setup (running in Docker container)"
else
  log_step "Skipping swap setup (swap management is out of scope for box)"
fi

# --- Prepare Homebrew directory ---
log_step "Preparing Homebrew installation directory"

if [ ! -d /home/linuxbrew/.linuxbrew ]; then
  log_info "Creating /home/linuxbrew/.linuxbrew directory"
  maybe_sudo mkdir -p /home/linuxbrew
  maybe_sudo mkdir -p /home/linuxbrew/.linuxbrew

  if id "box" &>/dev/null; then
    maybe_sudo chown -R box:box /home/linuxbrew
    log_success "Homebrew directory created and owned by box user"
  fi
else
  log_info "Homebrew directory already exists"
  if id "box" &>/dev/null; then
    maybe_sudo chown -R box:box /home/linuxbrew
  fi
fi

# --- Switch to box user for language tools setup ---
cat >/tmp/box-user-setup.sh <<'EOF_BOX_SCRIPT'
#!/usr/bin/env bash
set -euo pipefail

# This script is written from a QUOTED heredoc (<<'EOF_BOX_SCRIPT'), so nothing
# below was expanded when the file was created, and it runs under `su - box` /
# `sudo -i -u box` — a login shell that starts from a clean environment. Every
# version the parent resolved therefore has to be handed in explicitly at the
# call site. Assert them here so an omission fails by name rather than as a bare
# "unbound variable" line number. The identical bug in the sibling script
# scripts/measure-disk-space.sh is what failed run 33972074753 on main; here it
# was invisible because no CI job runs this script (issue #115).
: "${NODE_MAJOR:?must be passed in by scripts/ubuntu-24-server-install.sh}"
: "${NVM_INSTALL_VERSION:?must be passed in by scripts/ubuntu-24-server-install.sh}"
: "${JAVA_MAJOR:?must be passed in by scripts/ubuntu-24-server-install.sh}"
: "${SWIFT_CANDIDATES:?must be passed in by scripts/ubuntu-24-server-install.sh}"

BOX_VERBOSE="${BOX_VERBOSE:-0}"
# Trace every command when asked. Off by default: this install log already runs
# to thousands of lines, and `set -x` over it is unreadable unless you are
# specifically chasing something (issue #115).
[ "$BOX_VERBOSE" = "1" ] && set -x || true

# Define logging functions for box user session
if [ -t 1 ]; then
  RED='\033[0;31m'
  GREEN='\033[0;32m'
  YELLOW='\033[1;33m'
  BLUE='\033[0;34m'
  CYAN='\033[0;36m'
  NC='\033[0m'
else
  RED=''; GREEN=''; YELLOW=''; BLUE=''; CYAN=''; NC=''
fi

log_info() { echo -e "${BLUE}[*]${NC} $1"; }
log_success() { echo -e "${GREEN}[✓]${NC} $1"; }
log_warning() { echo -e "${YELLOW}[!]${NC} $1"; }
log_error() { echo -e "${RED}[✗]${NC} $1"; }
log_note() { echo -e "${CYAN}[i]${NC} $1"; }
log_step() { echo -e "\n${GREEN}==>${NC} ${BLUE}$1${NC}\n"; }

command_exists() {
  command -v "$1" &>/dev/null
}

log_step "Installing development tools as box user"

# --- Bun ---
if ! command -v bun &>/dev/null; then
  log_info "Installing Bun..."
  (
    installer=$(mktemp) || exit 1
    trap 'rm -f "$installer"' EXIT
    curl -fsSL "https://bun.sh/install" >"$installer" || exit 1
    [[ -s "$installer" ]] && bash -n "$installer" && bash <"$installer"
  )
  log_success "Bun installed"
else
  log_info "Bun already installed."
fi

# Ensure bun is available for global installs
export BUN_INSTALL="$HOME/.bun"
export PATH="$BUN_INSTALL/bin:$PATH"

# --- gh-setup-git-identity (GitHub git identity tool) ---
if command -v bun &>/dev/null; then
  if ! command -v gh-setup-git-identity &>/dev/null; then
    log_info "Installing gh-setup-git-identity..."
    bun install -g gh-setup-git-identity
    log_success "gh-setup-git-identity installed"
  else
    log_info "gh-setup-git-identity already installed."
  fi
fi

# --- glab-setup-git-identity (GitLab git identity tool) ---
if command -v bun &>/dev/null; then
  if ! command -v glab-setup-git-identity &>/dev/null; then
    log_info "Installing glab-setup-git-identity..."
    bun install -g glab-setup-git-identity
    log_success "glab-setup-git-identity installed"
  else
    log_info "glab-setup-git-identity already installed."
  fi
fi

# --- Deno ---
if ! command -v deno &>/dev/null; then
  log_info "Installing Deno..."
  (
    installer=$(mktemp) || exit 1
    trap 'rm -f "$installer"' EXIT
    curl -fsSL "https://deno.land/install.sh" >"$installer" || exit 1
    [[ -s "$installer" ]] && sh -n "$installer" && sh -s -- -y <"$installer"
  )
  export DENO_INSTALL="$HOME/.deno"
  export PATH="$DENO_INSTALL/bin:$PATH"
  if ! grep -q 'DENO_INSTALL' "$HOME/.bashrc" 2>/dev/null; then
    {
      echo ''
      echo '# Deno configuration'
      echo 'export DENO_INSTALL="$HOME/.deno"'
      echo 'export PATH="$DENO_INSTALL/bin:$PATH"'
    } >> "$HOME/.bashrc"
  fi
  log_success "Deno installed"
else
  log_info "Deno already installed."
fi

# These three entry points also run standalone. test-issue151-nvm.sh checks each.
# Retry only downloads. Running the installer twice can leave a partial checkout.
bootstrap_nvm() (
  local installer attempt result url report=''
  if [[ ${BOX_VERBOSE:-0} == 1 ]]; then
    report='%{stderr}NVM download HTTP=%{http_code} bytes=%{size_download} '
  fi
  installer=$(mktemp) || exit 1
  trap 'rm -f "$installer"' EXIT
  for attempt in 1 2 3; do
    result=0
    url="https://raw.githubusercontent.com/nvm-sh/nvm/${NVM_INSTALL_VERSION}/install.sh"
    # A cached error page can persist across retries. Request the same tag via
    # GitHub's contents API on the second attempt.
    if [[ $attempt == 2 ]]; then
      url="https://api.github.com/repos/nvm-sh/nvm/contents/install.sh?ref=${NVM_INSTALL_VERSION}"
    fi
    curl -fsSL --connect-timeout 15 --max-time 60 -w "$report" -H 'Accept: application/vnd.github.raw+json' "$url" >"$installer" || result=$?
    if [[ ${BOX_VERBOSE:-0} == 1 ]]; then
      echo "attempt=$attempt curl=$result" >&2
    fi
    if [[ $result == 0 && $(head -n 1 "$installer") == '#!'*bash* ]] && bash -n "$installer" 2>/dev/null; then
      # Login shells can inherit the runner's NVM_DIR. With XDG_CONFIG_HOME
      # set, nvm requires our non-default destination to exist already.
      export NVM_DIR="$HOME/.nvm"
      mkdir -p "$NVM_DIR" || exit 1
      # NVM runs git init even for a tagged checkout.
      if [[ ${GIT_CONFIG_COUNT:-0} == 0 ]]; then
        export GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=init.defaultBranch GIT_CONFIG_VALUE_0=main
      fi
      bash <"$installer" || exit $?
      [[ -s "$NVM_DIR/nvm.sh" ]] || {
        echo "Missing nvm.sh after installation" >&2
        exit 1
      }
      exit 0
    fi
    echo "Invalid NVM installer download (attempt $attempt/3)" >&2
    if [[ $attempt -lt 3 ]]; then sleep "$((attempt * 2))"; fi
  done
  exit 1
)

# --- NVM + Node ---
if [ ! -s "$HOME/.nvm/nvm.sh" ]; then
  log_info "Installing NVM..."
  bootstrap_nvm
  log_success "NVM installed"
else
  log_info "NVM already installed."
fi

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

# --- Pyenv (Python version manager) ---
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
    } >> "$HOME/.bashrc"
  fi
  log_success "Pyenv installed and configured"
else
  log_info "Pyenv already installed."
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
    log_success "Python version manager setup complete"
    python --version
  fi
fi

# --- Golang ---
if [ ! -d "$HOME/.go" ] && [ ! -d "/usr/local/go" ]; then
  log_info "Installing Golang..."

  ARCH=$(uname -m)
  case "$ARCH" in
    x86_64) GO_ARCH="amd64" ;;
    aarch64) GO_ARCH="arm64" ;;
    armv7l) GO_ARCH="armv6l" ;;
    *) GO_ARCH="" ;;
  esac

  if [ -n "$GO_ARCH" ]; then
    GO_VERSION=$(curl -sL 'https://go.dev/VERSION?m=text' | head -n1)

    if [ -n "$GO_VERSION" ]; then
      GO_TARBALL="${GO_VERSION}.linux-${GO_ARCH}.tar.gz"
      GO_URL="https://go.dev/dl/${GO_TARBALL}"

      log_info "Downloading Go $GO_VERSION for $GO_ARCH..."
      TEMP_DIR=$(mktemp -d)
      curl -sL "$GO_URL" -o "$TEMP_DIR/$GO_TARBALL"

      log_info "Installing Go to $HOME/.go..."
      mkdir -p "$HOME/.go"
      tar -xzf "$TEMP_DIR/$GO_TARBALL" -C "$HOME/.go" --strip-components=1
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

      if command -v go &>/dev/null; then
        log_success "Golang installed: $(go version)"
      fi
    fi
  fi
else
  log_info "Golang already installed."
fi

# --- Rust ---
if [ ! -d "$HOME/.cargo" ]; then
  log_info "Installing Rust..."
  curl --proto '=https' --tlsv1.2 -sSf https://sh.rustup.rs | sh -s -- -y
  if [ -f "$HOME/.cargo/env" ]; then
    \. "$HOME/.cargo/env"
    log_success "Rust installed successfully"
  fi
else
  log_info "Rust already installed."
fi

# --- Java (SDKMAN + OpenJDK) ---
if [ ! -d "$HOME/.sdkman" ]; then
  log_info "Installing SDKMAN (Java version manager)..."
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
      echo '[[ -s "$HOME/.sdkman/bin/sdkman-init.sh" ]] && source "$HOME/.sdkman/bin/sdkman-init.sh"'
    } >> "$HOME/.bashrc"
  fi
  log_success "SDKMAN installed and configured"
else
  log_info "SDKMAN already installed."
fi

# Load SDKMAN for current session and install Java
export SDKMAN_DIR="$HOME/.sdkman"
if [ -s "$SDKMAN_DIR/bin/sdkman-init.sh" ]; then
  set +u
  source "$SDKMAN_DIR/bin/sdkman-init.sh"
  set -u
  log_success "SDKMAN loaded for current session"

  log_info "Installing Java ${JAVA_MAJOR} LTS (OpenJDK via Eclipse Temurin)..."
  set +u
  if ! sdk list java 2>/dev/null | grep "${JAVA_MAJOR}.*tem.*installed" >/dev/null; then
    sdk install java "${JAVA_MAJOR}-tem" < /dev/null || {
      log_warning "Eclipse Temurin installation failed, trying default OpenJDK..."
      sdk install java "${JAVA_MAJOR}-open" < /dev/null || true
    }
  else
    log_info "Java ${JAVA_MAJOR} (Temurin) already installed."
  fi
  set -u

  if command -v java &>/dev/null; then
    log_success "Java version manager setup complete"
    java -version 2>&1 | head -n1
  fi
fi

# --- Lean (via elan) ---
if [ ! -d "$HOME/.elan" ]; then
  log_info "Installing Lean (via elan)..."
  curl https://elan.lean-lang.org/elan-init.sh -sSf | sh -s -- -y --default-toolchain stable
  if [ -f "$HOME/.elan/env" ]; then
    \. "$HOME/.elan/env"
  fi
  if ! grep -q 'elan' "$HOME/.bashrc" 2>/dev/null; then
    {
      echo ''
      echo '# Lean (elan) configuration'
      echo 'export PATH="$HOME/.elan/bin:$PATH"'
    } >> "$HOME/.bashrc"
  fi
else
  log_info "Lean (elan) already installed."
fi
export PATH="$HOME/.elan/bin:$PATH"
if [[ "$(elan toolchain list)" == 'no installed toolchains' ]]; then
  elan toolchain install stable
fi
lean_version="$(lean --version)"
log_success "Lean installed: $lean_version"

# --- Opam + Rocq (Coq theorem prover) ---
if ! command -v opam &>/dev/null; then
  log_info "Installing Opam (OCaml package manager)..."
  sudo apt-get install -y bubblewrap || true

  bash -c "sh <(curl -fsSL https://opam.ocaml.org/install.sh) --no-backup" <<< "" || {
    sudo apt-get install -y opam || true
  }

  if command -v opam &>/dev/null; then
    log_success "Opam installed successfully"
  fi
else
  log_info "Opam already installed."
fi

# Initialize opam and install Rocq
if command -v opam &>/dev/null; then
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

# --- Homebrew ---
if ! command -v brew &>/dev/null; then
  log_info "Installing Homebrew..."

  BREW_INSTALL_OUTPUT=$(bootstrap_homebrew 2>&1) || true

  BREW_INSTALLED=false
  if [[ -x /home/linuxbrew/.linuxbrew/bin/brew ]]; then
    BREW_INSTALLED=true
    BREW_PREFIX="/home/linuxbrew/.linuxbrew"
  elif [[ -x "$HOME/.linuxbrew/bin/brew" ]]; then
    BREW_INSTALLED=true
    BREW_PREFIX="$HOME/.linuxbrew"
  fi

  if [ "$BREW_INSTALLED" = true ]; then
    log_success "Homebrew successfully installed at $BREW_PREFIX"
    eval "$($BREW_PREFIX/bin/brew shellenv)"

    if ! grep -q "$BREW_PREFIX/bin/brew shellenv" "$HOME/.profile" 2>/dev/null; then
      echo "eval \"\$($BREW_PREFIX/bin/brew shellenv)\"" >> "$HOME/.profile"
    fi
    if ! grep -q "$BREW_PREFIX/bin/brew shellenv" "$HOME/.bashrc" 2>/dev/null; then
      echo "eval \"\$($BREW_PREFIX/bin/brew shellenv)\"" >> "$HOME/.bashrc"
    fi

    if command -v brew &>/dev/null; then
      BREW_VERSION=$(brew --version 2>/dev/null | head -n1 || echo "version check failed")
      log_success "Homebrew ready: $BREW_VERSION"
    fi
  fi
else
  log_info "Homebrew already installed."
  eval "$(brew shellenv 2>/dev/null)" || true
fi

# --- PHP (via Homebrew + shivammathur/php tap) ---
if command -v brew &>/dev/null; then
  if ! brew list --formula 2>/dev/null | grep -q "^php@"; then
    log_info "Installing PHP via Homebrew..."

    if ! brew tap | grep -q "shivammathur/php"; then
      brew tap shivammathur/php || true
    fi

    if brew tap | grep -q "shivammathur/php"; then
      export HOMEBREW_NO_ANALYTICS=1
      export HOMEBREW_NO_AUTO_UPDATE=1

      log_info "Installing the current stable PHP (this may take several minutes)..."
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

        if command -v php &>/dev/null; then
          PHP_VERSION=$(php --version 2>/dev/null | head -n 1 || echo "unknown version")
          log_success "PHP installed and available: $PHP_VERSION"
        fi
      fi
    fi
  else
    log_info "PHP already installed via Homebrew."
  fi
fi

# --- Perl (via Perlbrew) ---
if [ ! -d "$HOME/.perl5" ]; then
  log_info "Installing Perlbrew (Perl version manager)..."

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
    log_success "Perlbrew installed and configured"

    log_info "Installing latest stable Perl version (this may take several minutes)..."
    PERLBREW_OUTPUT=$(perlbrew available 2>&1 || true)
    LATEST_PERL=$(echo "$PERLBREW_OUTPUT" | grep -oE 'perl-5\.[0-9]+\.[0-9]+' | head -1 || true)

    if [ -n "$LATEST_PERL" ]; then
      log_info "Installing $LATEST_PERL..."
      if ! perlbrew list | grep -q "$LATEST_PERL"; then
        perlbrew install -j 2 "$LATEST_PERL" --notest || exit 1
      fi

      if perlbrew list | grep -q "$LATEST_PERL"; then
        perlbrew switch "$LATEST_PERL"
        log_success "Perl version manager setup complete"
      fi
    fi
  fi
else
  log_info "Perlbrew already installed."
fi

# --- Ruby (via rbenv) ---
if [ ! -d "$HOME/.rbenv" ]; then
  log_info "Installing rbenv (Ruby version manager)..."

  # Install rbenv
  git clone https://github.com/rbenv/rbenv.git "$HOME/.rbenv"

  # Install ruby-build plugin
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
  log_success "rbenv installed and configured"

  # `rbenv install -l` lists only stable releases, so the newest numeric entry is
  # the latest stable Ruby of any major (the old 3.x filter would have pinned the
  # box to Ruby 3 forever — issue #112).
  log_info "Installing latest stable Ruby version (this may take several minutes)..."
  LATEST_RUBY=$(rbenv install -l 2>/dev/null | grep -E '^[[:space:]]*[0-9]+\.[0-9]+\.[0-9]+$' | tail -1 | tr -d '[:space:]')

  if [ -n "$LATEST_RUBY" ]; then
    log_info "Installing Ruby $LATEST_RUBY..."
    if ! rbenv versions --bare 2>/dev/null | grep -E "^${LATEST_RUBY}$" >/dev/null; then
      rbenv install "$LATEST_RUBY"
    else
      log_info "Ruby $LATEST_RUBY already installed."
    fi

    rbenv global "$LATEST_RUBY"
    log_success "Ruby version manager setup complete"
    ruby --version
  fi
else
  log_info "rbenv already installed."
fi

# --- Swift ---
if ! command -v swift &>/dev/null; then
  log_info "Installing Swift..."

  ARCH=$(uname -m)

  # Swift uses different URL patterns for different architectures
  # For x86_64: ubuntu2404 directory, ubuntu24.04.tar.gz filename
  # For aarch64: ubuntu2404-aarch64 directory, ubuntu24.04-aarch64.tar.gz filename
  case "$ARCH" in
    x86_64)
      SWIFT_DIR="ubuntu2404"
      SWIFT_FILE_SUFFIX="ubuntu24.04"
      ;;
    aarch64)
      SWIFT_DIR="ubuntu2404-aarch64"
      SWIFT_FILE_SUFFIX="ubuntu24.04-aarch64"
      ;;
    *)
      SWIFT_DIR=""
      SWIFT_FILE_SUFFIX=""
      ;;
  esac

  if [ -n "$SWIFT_DIR" ]; then
    # Swift version for Ubuntu 24.04
    # Newest release that actually publishes a build for this Ubuntu/arch (#112)
    SWIFT_RELEASE="RELEASE"
    if ! command -v remote_file_exists >/dev/null 2>&1; then
      # -L matters: download.swift.org redirects a missing tarball to
      # swift.org/404.html, and curl treats the 302 itself as success.
      remote_file_exists() { curl -fsSIL --max-time 30 "$1" >/dev/null 2>&1; }
    fi
    SWIFT_VERSION=""
    SWIFT_URL=""
    SWIFT_PACKAGE=""
    for candidate in $SWIFT_CANDIDATES; do
      candidate_package="swift-${candidate}-${SWIFT_RELEASE}-${SWIFT_FILE_SUFFIX}"
      candidate_url="https://download.swift.org/swift-${candidate}-release/${SWIFT_DIR}/swift-${candidate}-${SWIFT_RELEASE}/${candidate_package}.tar.gz"
      if remote_file_exists "$candidate_url"; then
        SWIFT_VERSION="$candidate"
        SWIFT_PACKAGE="$candidate_package"
        SWIFT_URL="$candidate_url"
        break
      fi
      log_info "No Swift $candidate build for ${SWIFT_FILE_SUFFIX}, trying the previous release..."
    done

    log_info "Downloading Swift $SWIFT_VERSION for $ARCH..."
    log_info "URL: $SWIFT_URL"
    TEMP_DIR=$(mktemp -d)

    # Download with curl -L to follow redirects, and check if download succeeded
    if curl -fsSL "$SWIFT_URL" -o "$TEMP_DIR/swift.tar.gz"; then
      log_info "Installing Swift to $HOME/.swift..."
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

      if command -v swift &>/dev/null; then
        log_success "Swift installed: $(swift --version | head -n1)"
      fi
    else
      log_error "Failed to download Swift from $SWIFT_URL"
      rm -rf "$TEMP_DIR"
    fi
  else
    log_warning "Swift installation skipped: unsupported architecture $ARCH"
  fi
else
  log_info "Swift already installed."
fi

# --- Kotlin (via SDKMAN) ---
# Load SDKMAN for current session if not already loaded
export SDKMAN_DIR="$HOME/.sdkman"
if [ -s "$SDKMAN_DIR/bin/sdkman-init.sh" ]; then
  set +u
  source "$SDKMAN_DIR/bin/sdkman-init.sh"
  set -u

  if ! command -v kotlinr &>/dev/null && ! command -v kotlin &>/dev/null; then
    log_info "Installing Kotlin via SDKMAN..."
    set +u
    sdk install kotlin < /dev/null || true
    set -u

    if KOTLIN_RUNNER=$(command -v kotlinr || command -v kotlin) && KOTLIN_VERSION=$("$KOTLIN_RUNNER" -version 2>&1); then
      log_success "Kotlin installed: $KOTLIN_VERSION"
    fi
  else
    log_info "Kotlin already installed."
  fi
fi

# --- Load NVM and install Node.js ---
export NVM_DIR="$HOME/.nvm"
[ -s "$NVM_DIR/nvm.sh" ] && \. "$NVM_DIR/nvm.sh"
[ -s "$NVM_DIR/bash_completion" ] && \. "$NVM_DIR/bash_completion"

# Ensure the resolved Node LTS is installed, active AND the default alias, so
# that login shells and this script agree on the same runtime (issue #112).
if ! nvm ls "$NODE_MAJOR" 2>/dev/null | grep "v${NODE_MAJOR}\." >/dev/null; then
  log_info "Installing Node.js ${NODE_MAJOR}..."
  nvm install "$NODE_MAJOR"
  log_success "Node.js ${NODE_MAJOR} installed"
else
  log_info "Node.js ${NODE_MAJOR} already installed"
fi
nvm use "$NODE_MAJOR"
nvm alias default "$NODE_MAJOR"

# Update npm to latest version
log_info "Updating npm to latest version..."
npm install -g npm@latest --no-fund --silent
log_success "npm updated to latest version"

# --- Git setup with GitHub identity (only if authenticated) ---
if gh auth status &>/dev/null; then
  log_info "Configuring Git with GitHub identity..."
  git config --global user.name "$(gh api user --jq .login)"
  git config --global user.email "$(gh api user/emails --jq '.[] | select(.primary==true).email')"
  gh auth setup-git
  log_success "Git configured with GitHub identity"
else
  log_note "GitHub CLI not authenticated - skipping Git configuration"
fi

# --- Generate Installation Summary ---
log_step "Installation Summary"

echo ""
echo "System & Development Tools:"
if command -v gh &>/dev/null; then log_success "GitHub CLI: $(gh --version | head -n1)"; else log_warning "GitHub CLI: not found"; fi
if command -v gh-setup-git-identity &>/dev/null; then log_success "gh-setup-git-identity: $(gh-setup-git-identity --version 2>&1 | head -n1)"; else log_warning "gh-setup-git-identity: not found"; fi
if command -v glab &>/dev/null; then log_success "GitLab CLI: $(glab --version | head -n1)"; else log_warning "GitLab CLI: not found"; fi
if command -v glab-setup-git-identity &>/dev/null; then log_success "glab-setup-git-identity: $(glab-setup-git-identity --version 2>&1 | head -n1)"; else log_warning "glab-setup-git-identity: not found"; fi
if command -v git &>/dev/null; then log_success "Git: $(git --version)"; else log_warning "Git: not found"; fi
if command -v bun &>/dev/null; then log_success "Bun: $(bun --version)"; else log_warning "Bun: not found"; fi
if command -v deno &>/dev/null; then log_success "Deno: $(deno --version | head -n1)"; else log_warning "Deno: not found"; fi
if command -v node &>/dev/null; then log_success "Node.js: $(node --version)"; else log_warning "Node.js: not found"; fi
if command -v npm &>/dev/null; then log_success "NPM: $(npm --version)"; else log_warning "NPM: not found"; fi
if command -v python &>/dev/null; then log_success "Python: $(python --version)"; else log_warning "Python: not found"; fi
if command -v pyenv &>/dev/null; then log_success "Pyenv: $(pyenv --version)"; else log_warning "Pyenv: not found"; fi
if command -v go &>/dev/null; then log_success "Go: $(go version)"; else log_warning "Go: not found"; fi
if command -v rustc &>/dev/null; then log_success "Rust: $(rustc --version)"; else log_warning "Rust: not found"; fi
if command -v cargo &>/dev/null; then log_success "Cargo: $(cargo --version)"; else log_warning "Cargo: not found"; fi
if command -v java &>/dev/null; then log_success "Java: $(java -version 2>&1 | head -n1)"; else log_warning "Java: not found"; fi
if command -v sdk &>/dev/null; then log_success "SDKMAN: $(sdk version 2>/dev/null | grep -oE '[0-9]+\.[0-9]+\.[0-9]+' || echo 'installed')"; else log_warning "SDKMAN: not found"; fi
if command -v elan &>/dev/null; then log_success "Elan: $(elan --version)"; else log_warning "Elan: not found"; fi
if command -v lean &>/dev/null; then log_success "Lean: $(lean --version)"; else log_warning "Lean: not found"; fi

if command -v R &>/dev/null; then log_success "R: $(R --version | head -n1)"; else log_warning "R: not found"; fi
if command -v ruby &>/dev/null; then log_success "Ruby: $(ruby --version)"; else log_warning "Ruby: not found"; fi
if command -v rbenv &>/dev/null; then log_success "rbenv: $(rbenv --version)"; else log_warning "rbenv: not found"; fi
if command -v swift &>/dev/null; then log_success "Swift: $(swift --version 2>&1 | head -n1)"; else log_warning "Swift: not found"; fi
if KOTLIN_RUNNER=$(command -v kotlinr || command -v kotlin) && KOTLIN_VERSION=$("$KOTLIN_RUNNER" -version 2>&1); then log_success "Kotlin: $KOTLIN_VERSION"; else log_warning "Kotlin: not found"; fi

if command -v brew &>/dev/null; then
  BREW_VERSION=$(brew --version 2>/dev/null | head -n1 || echo "version unknown")
  log_success "Homebrew: $BREW_VERSION"
else
  log_warning "Homebrew: not found"
fi

if command -v opam &>/dev/null; then log_success "Opam: $(opam --version)"; else log_warning "Opam: not found"; fi

if command -v php &>/dev/null; then
  PHP_VERSION=$(php --version 2>/dev/null | head -n1 || echo "unknown version")
  log_success "PHP: $PHP_VERSION"
else
  log_warning "PHP: not found"
fi

if command -v perl &>/dev/null; then
  log_success "Perl: $(perl --version | head -n 2 | tail -n 1 | sed 's/^[[:space:]]*//')"
else
  log_warning "Perl: not found"
fi

if [ -f "$HOME/.opam/opam-init/init.sh" ]; then
  source "$HOME/.opam/opam-init/init.sh" > /dev/null 2>&1 || true
fi

if rocq -v &>/dev/null; then
  log_success "Rocq: $(rocq -v 2>&1 | head -n1)"
elif command -v rocqc &>/dev/null; then
  log_success "Rocq: $(rocqc --version 2>&1 | head -n1)"
elif command -v coqc &>/dev/null; then
  log_success "Coq: $(coqc --version | head -n1)"
else
  log_warning "Rocq/Coq: not found"
fi

echo ""
echo "C/C++ Development Tools:"
if command -v make &>/dev/null; then log_success "Make: $(make --version | head -n1)"; else log_warning "Make: not found"; fi
if command -v cmake &>/dev/null; then log_success "CMake: $(cmake --version | head -n1)"; else log_warning "CMake: not found"; fi
if command -v gcc &>/dev/null; then log_success "GCC: $(gcc --version | head -n1)"; else log_warning "GCC: not found"; fi
if command -v g++ &>/dev/null; then log_success "G++: $(g++ --version | head -n1)"; else log_warning "G++: not found"; fi
if command -v clang &>/dev/null; then log_success "Clang: $(clang --version | head -n1)"; else log_warning "Clang: not found"; fi
if command -v clang++ &>/dev/null; then log_success "Clang++: $(clang++ --version | head -n1)"; else log_warning "Clang++: not found"; fi
if command -v llvm-config &>/dev/null; then log_success "LLVM: $(llvm-config --version)"; else log_warning "LLVM: not found"; fi
if command -v lld &>/dev/null; then log_success "LLD Linker: $(lld --version | head -n1)"; else log_warning "LLD Linker: not found"; fi

echo ""
echo "Assembly Tools:"
if command -v as &>/dev/null; then log_success "GNU Assembler (as): $(as --version | head -n1)"; else log_warning "GNU Assembler: not found"; fi
if command -v nasm &>/dev/null; then log_success "NASM: $(nasm -v)"; else log_warning "NASM: not found"; fi
if command -v llvm-mc &>/dev/null; then log_success "LLVM MC: installed (part of LLVM)"; else log_warning "LLVM MC: not found"; fi
if command -v fasm &>/dev/null; then log_success "FASM: installed"; else log_note "FASM: not available (x86-64 only)"; fi

echo ""

EOF_BOX_SCRIPT

# Make the script executable
chmod +x /tmp/box-user-setup.sh

log_debug "Handing to the box user: NODE_MAJOR=$NODE_MAJOR NVM_INSTALL_VERSION=$NVM_INSTALL_VERSION JAVA_MAJOR=$JAVA_MAJOR BOX_VERBOSE=$BOX_VERBOSE"
log_debug "Generated script: /tmp/box-user-setup.sh ($(wc -l </tmp/box-user-setup.sh) lines)"

# Execute as box user.
# `su -` and `sudo -i` both start a login shell with a fresh environment, so the
# versions resolved above are passed explicitly; /tmp/box-user-setup.sh asserts
# each one (issue #115). `env` is used rather than a bare VAR=value prefix
# because sudo's env_reset policy rejects unlisted variables.
if [ "$EUID" -eq 0 ]; then
  printf -v swift_candidates_arg '%q' "$SWIFT_CANDIDATES"
  su - box -c "env NODE_MAJOR='$NODE_MAJOR' NVM_INSTALL_VERSION='$NVM_INSTALL_VERSION' JAVA_MAJOR='$JAVA_MAJOR' SWIFT_CANDIDATES=$swift_candidates_arg BOX_VERBOSE='$BOX_VERBOSE' bash /tmp/box-user-setup.sh"
else
  sudo -i -u box env "NODE_MAJOR=$NODE_MAJOR" "NVM_INSTALL_VERSION=$NVM_INSTALL_VERSION" "JAVA_MAJOR=$JAVA_MAJOR" "SWIFT_CANDIDATES=$SWIFT_CANDIDATES" "BOX_VERBOSE=$BOX_VERBOSE" bash /tmp/box-user-setup.sh
fi

# Clean up the temporary script
rm -f /tmp/box-user-setup.sh

# --- Cleanup after everything ---
log_step "Cleaning up"

cleanup_duplicate_apt_sources
apt_cleanup

log_step "Setup complete!"
log_success "All components installed successfully"
log_note "Please restart your shell or run: source ~/.bashrc"
