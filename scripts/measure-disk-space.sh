#!/usr/bin/env bash
set -euo pipefail

# Disk Space Measurement Script for Box Environment
# This script measures disk space used by each installed component.
# It wraps the installation script with disk space tracking capabilities.
#
# Usage: ./measure-disk-space.sh [--json-output FILE] [--verbose]
#
#   --json-output FILE  where to write the measurements (default:
#                       /tmp/disk-space-measurements.json)
#   --verbose           trace what the script resolves, generates and hands to
#                       the box user, and run the generated script under `set -x`.
#                       Off by default. Also settable with BOX_VERBOSE=1, which
#                       is how the workflow exposes it.
#
# Output: JSON file with disk space measurements for each component

# Parse arguments.
#
# Every positional reference is guarded. This script runs under `set -u`, and
# the previous `[[ "$1" == ... ]]` aborted with `$1: unbound variable` before the
# first line of real work whenever it was called with no arguments at all —
# which is exactly the invocation the Usage line above advertises. CI always
# passes --json-output, so the defect stayed latent (issue #115).
JSON_OUTPUT_FILE="/tmp/disk-space-measurements.json"
BOX_VERBOSE="${BOX_VERBOSE:-0}"

while [ $# -gt 0 ]; do
  case "$1" in
    --json-output)
      [ -n "${2:-}" ] || {
        echo "measure-disk-space.sh: --json-output needs a FILE" >&2
        exit 2
      }
      JSON_OUTPUT_FILE="$2"
      shift 2
      ;;
    -v | --verbose)
      BOX_VERBOSE=1
      shift
      ;;
    -h | --help)
      sed -n '4,16p' "$0" | sed 's/^# \?//'
      exit 0
      ;;
    --)
      shift
      break
      ;;
    -*)
      echo "measure-disk-space.sh: unknown option $1" >&2
      exit 2
      ;;
    *)
      JSON_OUTPUT_FILE="$1"
      shift
      ;; # bare path, as before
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

# Logging functions
log_info() { echo -e "${BLUE}[*]${NC} $1"; }
log_success() { echo -e "${GREEN}[✓]${NC} $1"; }
log_warning() { echo -e "${YELLOW}[!]${NC} $1"; }
log_error() { echo -e "${RED}[✗]${NC} $1"; }
log_note() { echo -e "${CYAN}[i]${NC} $1"; }
log_step() { echo -e "\n${GREEN}==>${NC} ${BLUE}$1${NC}\n"; }
# Off unless --verbose / BOX_VERBOSE=1. This job runs unattended for ~40
# minutes, so when it fails the log is the only evidence there is (issue #115).
log_debug() { [ "$BOX_VERBOSE" = "1" ] && echo -e "${CYAN}[debug]${NC} $1" || true; }

# Check if a command exists (silent)
command_exists() {
  command -v "$1" &>/dev/null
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

# =============================================================================
# Build-time version policy (shared with the Docker boxes)
# =============================================================================
# Same resolvers the images use (ubuntu/24.04/common.sh) so the measurements
# describe the versions the boxes actually ship (issue #112). common.sh is
# sourced in a subshell only, so it cannot clobber this script's helpers; when
# it is unavailable every lookup degrades to the pin passed as the fallback.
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

# Retry apt metadata refreshes, the same way ubuntu/24.04/common.sh does. This
# script does not source common.sh (it runs on the runner, not inside a box), so
# the function is duplicated; keep the two in step.
#
# The three -o options restate apt's own defaults on Ubuntu 24.04 (apt 2.8.3) -
# measured, a bare `apt-get update` retries three times and times an idle
# connection out after 30s - so the `apt-get install` lines further down this
# file are not weaker for omitting them. The retry loop here is what apt does
# not do by itself. See experiments/test-issue123-apt-retry-defaults.sh for the
# measurement and the check that it stays true (issue #123).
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

# Get current disk usage in bytes
get_disk_usage_bytes() {
  df / --output=used --block-size=1 | tail -1 | tr -d '[:space:]'
}

# Get current disk usage in MB (for display)
get_disk_usage_mb() {
  df / --output=used --block-size=1M | tail -1 | tr -d '[:space:]'
}

# Cleanup function to ensure accurate measurements
cleanup_for_measurement() {
  # Clean apt cache (downloaded .deb files) but preserve package lists
  # NOTE: We intentionally do NOT delete /var/lib/apt/lists/* as it breaks
  # package installation. See docs/case-studies/issue-29 for details.
  maybe_sudo apt-get clean 2>/dev/null || true

  # Clean temp files
  maybe_sudo rm -rf /tmp/* 2>/dev/null || true
  maybe_sudo rm -rf /var/tmp/* 2>/dev/null || true

  # Sync filesystem
  sync
}

# Initialize JSON output
init_json_output() {
  cat >"$JSON_OUTPUT_FILE" <<'EOF'
{
  "generated_at": "",
  "complete": false,
  "total_size_mb": 0,
  "components": []
}
EOF
  log_info "Initialized JSON output at $JSON_OUTPUT_FILE"
}

# Add component measurement to JSON
# Uses Python for reliable JSON manipulation, avoiding sed issues with special
# characters in component names (e.g., "C/C++ Tools"). See docs/case-studies/issue-35.
# Args: component_name category size_bytes size_mb
add_measurement() {
  local name="$1"
  local category="$2"
  local size_bytes="$3"
  local size_mb="$4"

  python3 -c "
import json, sys
with open('$JSON_OUTPUT_FILE', 'r') as f:
    data = json.load(f)
data['components'].append({
    'name': sys.argv[1],
    'category': sys.argv[2],
    'size_bytes': int(sys.argv[3]),
    'size_mb': float(sys.argv[4])
})
with open('$JSON_OUTPUT_FILE', 'w') as f:
    json.dump(data, f)
" "$name" "$category" "$size_bytes" "$size_mb"

  log_success "Recorded: $name - ${size_mb}MB"
}

# Finalize JSON output with timestamp and total
# Uses Python for reliable JSON manipulation.
finalize_json_output() {
  local total_mb="$1" status="$2"

  python3 -c "
import json
from datetime import datetime, timezone
with open('$JSON_OUTPUT_FILE', 'r') as f:
    data = json.load(f)
data['generated_at'] = datetime.now(timezone.utc).strftime('%Y-%m-%dT%H:%M:%SZ')
data['total_size_mb'] = float('$total_mb')
data['complete'] = int('$status') == 0
with open('$JSON_OUTPUT_FILE', 'w') as f:
    json.dump(data, f)
"

  log_success "Finalized JSON output with total: ${total_mb}MB"
}

# Measure installation of a component
# Args: component_name category install_command...
measure_install() {
  local name="$1"
  local category="$2"
  shift 2

  log_info "Measuring installation: $name"

  # Cleanup before measurement
  cleanup_for_measurement

  # Record starting disk usage
  local start_bytes
  start_bytes=$(get_disk_usage_bytes)

  # Run installation command
  if "$@"; then
    # Cleanup after installation
    cleanup_for_measurement

    # Record ending disk usage
    local end_bytes
    end_bytes=$(get_disk_usage_bytes)

    # Calculate difference
    local diff_bytes=$((end_bytes - start_bytes))

    # Handle negative values (can happen due to cleanup removing more than installed)
    if [ "$diff_bytes" -lt 0 ]; then
      diff_bytes=0
    fi

    # Convert to MB with decimal precision (1 MB = 1,000,000 bytes).
    # Integer floor division via / 1024 / 1024 truncates any component under
    # 1 MiB to 0 MB, which is misleading (e.g. 741 KB shows as 0 MB).
    # Use awk for floating-point division to get precise values (e.g. 0.74 MB).
    # See docs/case-studies/issue-55 for full root cause analysis.
    local diff_mb
    diff_mb=$(awk "BEGIN {printf \"%.2f\", $diff_bytes / 1000000}")

    add_measurement "$name" "$category" "$diff_bytes" "$diff_mb"
    return 0
  else
    log_warning "Installation of $name failed"
    add_measurement "$name" "$category" 0 0
    return 1
  fi
}

# Measure apt package installation
measure_apt_install() {
  local name="$1"
  local category="$2"
  shift 2
  local packages="$*"

  measure_install "$name" "$category" maybe_sudo apt-get install -y $packages
}

# ============================================================================
# MAIN MEASUREMENT SCRIPT
# ============================================================================

log_step "Starting Disk Space Measurement"
log_note "Results will be saved to: $JSON_OUTPUT_FILE"

# Initialize output
init_json_output

# Record baseline
cleanup_for_measurement
BASELINE_MB=$(get_disk_usage_mb)
log_info "Baseline disk usage: ${BASELINE_MB}MB"

# --- Pre-flight Checks ---
log_step "Running pre-flight checks"

if [ "$EUID" -ne 0 ] && ! sudo -n true 2>/dev/null; then
  log_error "This script requires sudo access."
  exit 1
fi

log_success "Pre-flight checks passed"

# --- Create box user if missing ---
if ! id "box" &>/dev/null; then
  log_info "Creating box user..."
  useradd -m -d /home/box -s /bin/bash box 2>/dev/null || adduser --disabled-password --gecos "" --home /home/box box
  passwd -d box 2>/dev/null || true
  usermod -aG sudo box 2>/dev/null || true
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
fi

# --- Prepare APT ---
log_step "Preparing APT sources"
apt_update_with_retry || true
cleanup_for_measurement

# ============================================================================
# SYSTEM PREREQUISITES (measured as a group)
# ============================================================================
log_step "Measuring System Prerequisites"

locate_box_common_sh || log_warning "Version policy helpers unavailable; using pinned fallback versions"
NODE_MAJOR="$(box_resolve resolve_node_lts_major 24)"
NVM_INSTALL_VERSION="$(box_resolve resolve_nvm_version v0.40.7)"
JAVA_MAJOR="$(box_resolve resolve_java_lts_major 25)"
DOTNET_SDK_CHANNEL="$(box_resolve resolve_dotnet_apt_channel 8.0)"
SWIFT_CANDIDATES="$(box_resolve resolve_swift_versions 6.3.3)"
SWIFT_CANDIDATES="${SWIFT_CANDIDATES//$'\n'/ }"
log_note "Resolved versions: Node ${NODE_MAJOR} LTS, nvm ${NVM_INSTALL_VERSION}, Java ${JAVA_MAJOR} LTS, .NET ${DOTNET_SDK_CHANNEL}"
log_debug "Version policy source: ${BOX_COMMON_SH:-<none, using pinned fallbacks>}"

measure_apt_install "Essential Tools" "System" \
  wget curl unzip zip git sudo ca-certificates gnupg build-essential expect screen

# ============================================================================
# PROGRAMMING LANGUAGES - APT PACKAGES
# ============================================================================
log_step "Measuring APT-based Languages and Tools"

measure_apt_install ".NET SDK ${DOTNET_SDK_CHANNEL}" "Runtime" "dotnet-sdk-${DOTNET_SDK_CHANNEL}"
measure_apt_install "C/C++ Tools (CMake, Clang, LLVM, LLD)" "Build Tools" cmake clang llvm lld
measure_apt_install "Assembly Tools (NASM, FASM)" "Build Tools" nasm fasm
# CRAN carries a current R for every supported codename; the distro package is
# frozen at whatever shipped with the release (issue #112).
# shellcheck source=/dev/null  # resolved at runtime by locate_box_common_sh
if [ -n "$BOX_COMMON_SH" ] && (
  set +eu
  . "$BOX_COMMON_SH" >/dev/null 2>&1
  add_cran_repo
) >/dev/null 2>&1; then
  apt_update_with_retry || true
fi
measure_apt_install "R Language" "Runtime" r-base
measure_apt_install "Bubblewrap" "Dependencies" bubblewrap
measure_apt_install "Ruby Build Dependencies" "Dependencies" libyaml-dev
measure_apt_install "Python Build Dependencies" "Dependencies" \
  libssl-dev zlib1g-dev libbz2-dev libreadline-dev libsqlite3-dev \
  libncursesw5-dev xz-utils tk-dev libxml2-dev libxmlsec1-dev libffi-dev liblzma-dev

# ============================================================================
# GitHub CLI
# ============================================================================
log_step "Measuring GitHub CLI"

install_gh_cli() {
  maybe_sudo mkdir -p -m 755 /etc/apt/keyrings
  local out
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
}

measure_install "GitHub CLI" "Development Tools" install_gh_cli

# ============================================================================
# GitLab CLI
# ============================================================================
log_step "Measuring GitLab CLI"

measure_apt_install "GitLab CLI" "Development Tools" glab

# ============================================================================
# Homebrew Directory Preparation
# ============================================================================
log_step "Preparing Homebrew Directory"

if [ ! -d /home/linuxbrew/.linuxbrew ]; then
  maybe_sudo mkdir -p /home/linuxbrew/.linuxbrew
  if id "box" &>/dev/null; then
    maybe_sudo chown -R box:box /home/linuxbrew
  fi
fi

# ============================================================================
# BOX USER INSTALLATIONS
# The following tools are installed as the box user
# ============================================================================
log_step "Measuring Box User Installations"

# Create measurement script for box user
cat >/tmp/box-measure.sh <<'EOF_BOX'
#!/usr/bin/env bash
set -euo pipefail

JSON_OUTPUT_FILE="${1:-/tmp/disk-space-measurements.json}"

# This script is written from a QUOTED heredoc (<< 'EOF_BOX'), so nothing below
# was expanded when the file was created, and it runs under `su - box` /
# `sudo -i -u box` — a login shell that starts from a clean environment. Every
# version the parent resolved therefore has to be handed in explicitly at the
# call site. Assert them here so an omission fails by name instead of as
# "line 128: NODE_MAJOR: unbound variable", which is how run 33972074753 failed
# on main (issue #115).
: "${NODE_MAJOR:?must be passed in by scripts/measure-disk-space.sh}"
: "${NVM_INSTALL_VERSION:?must be passed in by scripts/measure-disk-space.sh}"
: "${JAVA_MAJOR:?must be passed in by scripts/measure-disk-space.sh}"
: "${SWIFT_CANDIDATES:?must be passed in by scripts/measure-disk-space.sh}"

# Git and tool installers must look up configuration under the box account.
export XDG_CONFIG_HOME="$HOME/.config"
export XDG_CACHE_HOME="$HOME/.cache"

BOX_VERBOSE="${BOX_VERBOSE:-0}"
# Trace every command when asked. Off by default: this log is already ~1800
# lines, and `set -x` over a 40-minute install run is unreadable unless you are
# specifically chasing something (issue #115).
[ "$BOX_VERBOSE" = "1" ] && set -x || true

# Logging
log_info() { echo -e "\033[0;34m[*]\033[0m $1"; }
log_debug() { [ "$BOX_VERBOSE" = "1" ] && echo -e "\033[0;36m[debug]\033[0m $1" || true; }
log_success() { echo -e "\033[0;32m[✓]\033[0m $1"; }
log_warning() { echo -e "\033[1;33m[!]\033[0m $1"; }

command_exists() { command -v "$1" &>/dev/null; }

maybe_sudo() {
  if [ "$EUID" -eq 0 ]; then "$@"
  elif command_exists sudo; then sudo "$@"
  else "$@"
  fi
}

get_disk_usage_bytes() {
  df / --output=used --block-size=1 | tail -1 | tr -d '[:space:]'
}

cleanup_for_measurement() {
  # Clean apt cache but preserve package lists (see docs/case-studies/issue-29)
  maybe_sudo apt-get clean 2>/dev/null || true
  rm -rf /tmp/measure-* 2>/dev/null || true
  sync
}

add_measurement() {
  local name="$1"
  local category="$2"
  local size_bytes="$3"
  local size_mb="$4"

  # Use Python for reliable JSON manipulation, matching the outer script.
  # sed-based approaches fail silently on compact (single-line) JSON produced by
  # python3's json.dump(), because the pattern \]$ does not match when the line
  # ends with } (the root object close) rather than ] (the array close).
  # See docs/case-studies/issue-49 for the full root cause analysis.
  python3 -c "
import json, sys
with open('$JSON_OUTPUT_FILE', 'r') as f:
    data = json.load(f)
data['components'].append({
    'name': sys.argv[1],
    'category': sys.argv[2],
    'size_bytes': int(sys.argv[3]),
    'size_mb': float(sys.argv[4])
})
with open('$JSON_OUTPUT_FILE', 'w') as f:
    json.dump(data, f)
" "$name" "$category" "$size_bytes" "$size_mb"

  log_success "Recorded: $name - ${size_mb}MB"
}

measurement_failed=0
measure_install() {
  local name="$1"
  local category="$2"
  shift 2

  log_info "Measuring: $name"
  if [[ "${BOX_VERBOSE:-0}" == 1 && -f "$HOME/.rustup/settings.toml" ]]; then
    log_debug "rustup settings already present before $name"
  fi
  cleanup_for_measurement
  local start_bytes
  start_bytes=$(get_disk_usage_bytes)

  if "$@"; then
    cleanup_for_measurement
    local end_bytes
    end_bytes=$(get_disk_usage_bytes)
    local diff_bytes=$((end_bytes - start_bytes))
    [ "$diff_bytes" -lt 0 ] && diff_bytes=0
    # Convert to MB with decimal precision. Use awk for floating-point division
    # to get precise values (e.g. 0.74 MB instead of 0 or 1).
    # See docs/case-studies/issue-55.
    local diff_mb
    diff_mb=$(awk "BEGIN {printf \"%.2f\", $diff_bytes / 1000000}")
    add_measurement "$name" "$category" "$diff_bytes" "$diff_mb"
  else
    log_warning "Installation of $name failed"
    add_measurement "$name" "$category" 0 0
    measurement_failed=1
  fi
}

# --- Bun ---
install_bun() {
  (
    installer=$(mktemp) || exit 1
    trap 'rm -f "$installer"' EXIT
    curl -fsSL "https://bun.sh/install" >"$installer" || exit 1
    [[ -s "$installer" ]] && bash -n "$installer" && bash <"$installer"
  ) || return
  export BUN_INSTALL="$HOME/.bun"
  export PATH="$BUN_INSTALL/bin:$PATH"
}
measure_install "Bun" "Runtime" install_bun

# Ensure bun is in PATH for subsequent installs
export BUN_INSTALL="$HOME/.bun"
export PATH="$BUN_INSTALL/bin:$PATH"

# --- gh-setup-git-identity ---
install_gh_identity() {
  bun install -g gh-setup-git-identity
}
measure_install "gh-setup-git-identity" "Development Tools" install_gh_identity

# --- glab-setup-git-identity ---
install_glab_identity() {
  bun install -g glab-setup-git-identity
}
measure_install "glab-setup-git-identity" "Development Tools" install_glab_identity

# --- Deno ---
install_deno() {
  (
    installer=$(mktemp) || exit 1
    trap 'rm -f "$installer"' EXIT
    curl -fsSL "https://deno.land/install.sh" >"$installer" || exit 1
    [[ -s "$installer" ]] && sh -n "$installer" && sh -s -- -y <"$installer"
  ) || return
  export DENO_INSTALL="$HOME/.deno"
  export PATH="$DENO_INSTALL/bin:$PATH"
}
measure_install "Deno" "Runtime" install_deno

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

# --- NVM + Node.js ---
install_nvm_node() {
  bootstrap_nvm || return
  export NVM_DIR="$HOME/.nvm"
  source "$NVM_DIR/nvm.sh" || return
  nvm install "$NODE_MAJOR" || return
  nvm alias default "$NODE_MAJOR" || return
  [[ $(command -v node) == "$NVM_DIR/versions/node/v$NODE_MAJOR."*/bin/node ]] || return 1
  [[ $(node --version) == "v$NODE_MAJOR."* ]] || return 1
  npm install -g npm@latest --no-fund --silent
}
measure_install "NVM + Node.js ${NODE_MAJOR}" "Runtime" install_nvm_node

# Load NVM for subsequent commands
export NVM_DIR="$HOME/.nvm"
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

# --- Pyenv + Python ---
install_pyenv_python() {
  export PYENV_ROOT="$HOME/.pyenv"
  export PATH="$PYENV_ROOT/bin:$PATH"
  bootstrap_pyenv || return
  eval "$(pyenv init --path)"
  eval "$(pyenv init -)"

  LATEST_PYTHON=$(pyenv install --list | grep -E '^\s*[0-9]+\.[0-9]+\.[0-9]+$' | tail -1 | tr -d '[:space:]')
  if [ -n "$LATEST_PYTHON" ]; then
    pyenv install "$LATEST_PYTHON" || return
    pyenv global "$LATEST_PYTHON"
  else
    return 1
  fi
}
measure_install "Pyenv + Python (latest)" "Runtime" install_pyenv_python

# Load pyenv
export PYENV_ROOT="$HOME/.pyenv"
export PATH="$PYENV_ROOT/bin:$PATH"
eval "$(pyenv init --path)" 2>/dev/null || true
eval "$(pyenv init -)" 2>/dev/null || true

# --- Golang ---
install_golang() {
  ARCH=$(uname -m)
  case "$ARCH" in
    x86_64) GO_ARCH="amd64" ;;
    aarch64) GO_ARCH="arm64" ;;
    *) GO_ARCH="" ;;
  esac

  [[ -n "$GO_ARCH" ]] || return 1
  GO_VERSION=$(curl -fsSL 'https://go.dev/VERSION?m=text' | sed -n '1p') || return
  [[ $GO_VERSION == go[0-9]* ]] || return 1
  GO_TARBALL="${GO_VERSION}.linux-${GO_ARCH}.tar.gz"
  GO_URL="https://go.dev/dl/${GO_TARBALL}"

  (
    TEMP_DIR=$(mktemp -d) || exit 1
    trap 'rm -rf "$TEMP_DIR"' EXIT
    curl -fsSL "$GO_URL" -o "$TEMP_DIR/$GO_TARBALL" || exit 1
    mkdir -p "$HOME/.go" || exit 1
    tar -xzf "$TEMP_DIR/$GO_TARBALL" -C "$HOME/.go" --strip-components=1
  ) || return
  export GOROOT="$HOME/.go"
  export GOPATH="$HOME/.go/path"
  export PATH="$GOROOT/bin:$GOPATH/bin:$PATH"
  mkdir -p "$GOPATH" || return
  "$GOROOT/bin/go" version
}
measure_install "Go (latest)" "Runtime" install_golang

# Load Go
export GOROOT="$HOME/.go"
export GOPATH="$HOME/.go/path"
export PATH="$GOROOT/bin:$GOPATH/bin:$PATH"

# --- Rust ---
install_rust() {
  local rustup="$HOME/.cargo/bin/rustup"
  if [[ -x "$rustup" ]]; then
    log_info "Refreshing existing Rust toolchain"
    "$rustup" update stable || return
  else
    log_info "Installing rustup for measurement"
    curl --proto '=https' --tlsv1.2 -sSf https://sh.rustup.rs | sh -s -- -y || return
  fi
  "$rustup" run stable rustc --version || return
  "$rustup" run stable cargo --version
}
# Use du-based measurement for Rust because the df-delta method is unreliable:
# rustup downloads files to /tmp then moves them to ~/.rustup and ~/.cargo,
# which can show near-zero df delta due to move-vs-copy on same filesystem.
# See docs/case-studies/issue-55 for full analysis.
cleanup_for_measurement
if install_rust; then
  cleanup_for_measurement
  # Only pass paths that exist to du; passing a non-existent path causes du to
  # exit with code 1, which kills the script under set -euo pipefail even though
  # stderr is redirected. See docs/case-studies/issue-57 for root cause analysis.
  rust_paths=()
  [[ -d "$HOME/.rustup" ]] && rust_paths+=("$HOME/.rustup")
  [[ -d "$HOME/.cargo" ]] && rust_paths+=("$HOME/.cargo")
  if [[ ${#rust_paths[@]} -gt 0 ]]; then
    rust_bytes=$(du -sb "${rust_paths[@]}" 2>/dev/null | awk '{sum+=$1} END{print sum+0}')
  else
    rust_bytes=0
  fi
  rust_mb=$(awk "BEGIN {printf \"%.2f\", $rust_bytes / 1000000}")
  add_measurement "Rust (via rustup)" "Runtime" "$rust_bytes" "$rust_mb"
else
  log_warning "Installation of Rust (via rustup) failed"
  add_measurement "Rust (via rustup)" "Runtime" 0 0
  measurement_failed=1
fi

# Load Rust
[ -f "$HOME/.cargo/env" ] && \. "$HOME/.cargo/env"

# --- SDKMAN + Java ---
install_sdkman_java() {
  (
    installer=$(mktemp) || exit 1
    trap 'rm -f "$installer"' EXIT
    curl -fsSL "https://get.sdkman.io?rcupdate=false&ci=true" >"$installer" || exit 1
    [[ -s "$installer" ]] && bash -n "$installer" && bash <"$installer"
  ) || return
  export SDKMAN_DIR="$HOME/.sdkman"
  set +u
  [ -s "$SDKMAN_DIR/bin/sdkman-init.sh" ] && source "$SDKMAN_DIR/bin/sdkman-init.sh"
  sdk install java "${JAVA_MAJOR}-tem" < /dev/null || sdk install java "${JAVA_MAJOR}-open" < /dev/null || true
  set -u
  # SDKMAN may return nonzero for an existing candidate. Verify the actual
  # binaries under its root so a system tool cannot mask a failed install.
  [[ -x "$SDKMAN_DIR/candidates/java/current/bin/java" ]] || return 1
  "$SDKMAN_DIR/candidates/java/current/bin/java" -version
}
measure_install "SDKMAN + Java ${JAVA_MAJOR}" "Runtime" install_sdkman_java

# Load SDKMAN
export SDKMAN_DIR="$HOME/.sdkman"
set +u
[ -s "$SDKMAN_DIR/bin/sdkman-init.sh" ] && source "$SDKMAN_DIR/bin/sdkman-init.sh"
set -u

# --- Kotlin ---
install_kotlin() {
  set +u
  sdk install kotlin < /dev/null || true
  set -u
  local bin="$SDKMAN_DIR/candidates/kotlin/current/bin"
  if [[ -x "$bin/kotlinr" ]]; then
    "$bin/kotlinr" -version
  else
    [[ -x "$bin/kotlin" ]] && "$bin/kotlin" -version
  fi
}
measure_install "Kotlin (via SDKMAN)" "Runtime" install_kotlin

# --- Lean ---
install_lean() {
  curl https://elan.lean-lang.org/elan-init.sh -sSf | sh -s -- -y --default-toolchain stable || return
  export PATH="$HOME/.elan/bin:$PATH"
  elan toolchain install stable || return
  lean --version
}
measure_install "Lean (via elan)" "Runtime" install_lean

# Load Lean
[ -f "$HOME/.elan/env" ] && \. "$HOME/.elan/env"

# --- Opam + Rocq ---
install_opam_rocq() {
  sudo apt-get install -y bubblewrap 2>/dev/null || true
  bash -c "sh <(curl -fsSL https://opam.ocaml.org/install.sh) --no-backup" <<< "" || sudo apt-get install -y opam || return

  if command -v opam &>/dev/null; then
    local opam_env
    opam init --bare --disable-sandboxing --auto-setup -y || return
    # Solve OCaml and Rocq together. A normal init can build a newer
    # compiler only to replace it when installing the prover (issue #156).
    if ! opam switch list --short | grep -Fx default >/dev/null; then
      opam switch create default --empty -y || return
    fi
    opam_env=$(opam env --switch=default --set-switch) || return
    eval "$opam_env" || return
    opam repo add rocq-released https://rocq-prover.org/opam/released 2>/dev/null || true
    opam update 2>/dev/null || true
    # Keep compiler failures visible and bound parallel builds on CI runners.
    local OPAMJOBS="${OPAMJOBS:-2}"
    export OPAMJOBS
    if ! opam install rocq-prover -y && ! opam install coq -y; then
      log_info "Trying Ubuntu's Coq package after the opam build failed"
      maybe_sudo apt-get install -y coq || return
    fi
    if command_exists rocq; then
      rocq -v
    elif command_exists rocqc; then
      rocqc --version
    else
      coqc --version
    fi
  else
    return 1
  fi
}
measure_install "Opam + Rocq/Coq" "Runtime" install_opam_rocq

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
install_homebrew() {
  bootstrap_homebrew || return

  if [[ -x /home/linuxbrew/.linuxbrew/bin/brew ]]; then
    eval "$(/home/linuxbrew/.linuxbrew/bin/brew shellenv)"
  elif [[ -x "$HOME/.linuxbrew/bin/brew" ]]; then
    eval "$("$HOME/.linuxbrew/bin/brew" shellenv)"
  fi
  brew --version
}
# Use du-based measurement for Homebrew because the outer script pre-creates
# /home/linuxbrew/.linuxbrew before this runs, making the df-delta near-zero.
# See docs/case-studies/issue-55 for full analysis.
cleanup_for_measurement
if install_homebrew; then
  cleanup_for_measurement
  # Only pass paths that exist to du; passing a non-existent path causes du to
  # exit with code 1, which kills the script under set -euo pipefail even though
  # stderr is redirected. See docs/case-studies/issue-57 for root cause analysis.
  brew_paths=()
  [[ -d /home/linuxbrew/.linuxbrew ]] && brew_paths+=(/home/linuxbrew/.linuxbrew)
  [[ -d "$HOME/.linuxbrew" ]] && brew_paths+=("$HOME/.linuxbrew")
  if [[ ${#brew_paths[@]} -gt 0 ]]; then
    brew_bytes=$(du -sb "${brew_paths[@]}" 2>/dev/null | awk '{sum+=$1} END{print sum+0}')
  else
    brew_bytes=0
  fi
  brew_mb=$(awk "BEGIN {printf \"%.2f\", $brew_bytes / 1000000}")
  add_measurement "Homebrew" "Package Manager" "$brew_bytes" "$brew_mb"
else
  log_warning "Installation of Homebrew failed"
  add_measurement "Homebrew" "Package Manager" 0 0
  measurement_failed=1
fi

# Load Homebrew
if [[ -x /home/linuxbrew/.linuxbrew/bin/brew ]]; then
  eval "$(/home/linuxbrew/.linuxbrew/bin/brew shellenv)"
elif [[ -x "$HOME/.linuxbrew/bin/brew" ]]; then
  eval "$("$HOME/.linuxbrew/bin/brew" shellenv)"
fi

# --- PHP ---
install_php() {
  if command -v brew &>/dev/null; then
    export HOMEBREW_NO_ANALYTICS=1
    export HOMEBREW_NO_AUTO_UPDATE=1
    brew install php || return
    # `brew link` prints its "Warning:" lines on a *successful* link, so the
    # output was filtered - but `| grep -v "Warning" || true` made grep's status
    # the pipeline's and then discarded it, so a link that failed was
    # indistinguishable from one that worked. The filter belongs on the output;
    # the status belongs to brew. Anchoring the pattern also stops a line that
    # merely mentions a warning from being deleted with them. (issue #123)
    local brew_link_out="" brew_link_status=0
    brew_link_out="$(brew link --overwrite --force php 2>&1)" || brew_link_status=$?
    if [ "$brew_link_status" -eq 0 ]; then
      printf '%s\n' "$brew_link_out" | grep -v '^Warning' || true
    else
      printf '%s\n' "$brew_link_out"
      log_warning "brew link --overwrite --force php failed (exit $brew_link_status)"
      return "$brew_link_status"
    fi
    local php_prefix
    php_prefix="$(brew --prefix php)" || return
    "$php_prefix/bin/php" --version
  else
    return 1
  fi
}
measure_install "PHP (via Homebrew)" "Runtime" install_php

# --- Perlbrew + Perl ---
install_perlbrew_perl() {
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
  ) || return

  if [ -f "$PERLBREW_ROOT/etc/bashrc" ]; then
    sed -i 's/\$1/${1:-}/g' "$PERLBREW_ROOT/etc/bashrc" 2>/dev/null || true
    sed -i 's/\$PERLBREW_LIB/${PERLBREW_LIB:-}/g' "$PERLBREW_ROOT/etc/bashrc" 2>/dev/null || true
    sed -i 's/\$outsep/${outsep:-}/g' "$PERLBREW_ROOT/etc/bashrc" 2>/dev/null || true

    set +u
    source "$PERLBREW_ROOT/etc/bashrc"
    set -u

    LATEST_PERL=$(perlbrew available 2>&1 | grep -oE 'perl-5\.[0-9]+\.[0-9]+' | head -1 || true)
    if [ -n "$LATEST_PERL" ]; then
      local perl="$PERLBREW_ROOT/perls/$LATEST_PERL/bin/perl"
      [[ -x "$perl" ]] || perlbrew install -j 4 "$LATEST_PERL" --notest || return
      perlbrew switch "$LATEST_PERL" || return
      "$perl" -v
    else
      return 1
    fi
  else
    return 1
  fi
}
measure_install "Perlbrew + Perl (latest)" "Runtime" install_perlbrew_perl

# --- rbenv + Ruby ---
install_rbenv_ruby() {
  git clone https://github.com/rbenv/rbenv.git "$HOME/.rbenv" || return
  mkdir -p "$HOME/.rbenv/plugins" || return
  git clone https://github.com/rbenv/ruby-build.git "$HOME/.rbenv/plugins/ruby-build" || return

  export PATH="$HOME/.rbenv/bin:$PATH"
  eval "$(rbenv init - bash)"

  LATEST_RUBY=$(rbenv install -l 2>/dev/null | grep -E '^[[:space:]]*[0-9]+\.[0-9]+\.[0-9]+$' | tail -1 | tr -d '[:space:]')
  if [ -n "$LATEST_RUBY" ]; then
    rbenv install "$LATEST_RUBY" || return
    rbenv global "$LATEST_RUBY" || return
    "$HOME/.rbenv/versions/$LATEST_RUBY/bin/ruby" --version
  else
    return 1
  fi
}
measure_install "rbenv + Ruby (latest)" "Runtime" install_rbenv_ruby

# --- Swift ---
install_swift() {
  ARCH=$(uname -m)
  case "$ARCH" in
    x86_64) SWIFT_DIR="ubuntu2404"; SWIFT_FILE_SUFFIX="ubuntu24.04" ;;
    aarch64) SWIFT_DIR="ubuntu2404-aarch64"; SWIFT_FILE_SUFFIX="ubuntu24.04-aarch64" ;;
    *) SWIFT_DIR=""; SWIFT_FILE_SUFFIX="" ;;
  esac

  if [ -n "$SWIFT_DIR" ]; then
    # Newest release that actually publishes a build for this Ubuntu/arch (#112)
    SWIFT_RELEASE="RELEASE"
    SWIFT_VERSION=""
    SWIFT_URL=""
    SWIFT_PACKAGE=""
    if ! command -v remote_file_exists >/dev/null 2>&1; then
      # -L matters: download.swift.org redirects a missing tarball to
      # swift.org/404.html, and curl treats the 302 itself as success.
      remote_file_exists() { curl -fsSIL --max-time 30 "$1" >/dev/null 2>&1; }
    fi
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

    if [ -z "$SWIFT_URL" ]; then
      log_warning "No Swift build found for ${SWIFT_FILE_SUFFIX}"
      return 1
    fi
    mkdir -p "$HOME/.swift" || return
    curl -fsSL "$SWIFT_URL" | tar -xz -C "$HOME/.swift" --strip-components=1 "$SWIFT_PACKAGE/usr" || return
    export PATH="$HOME/.swift/usr/bin:$PATH"
    "$HOME/.swift/usr/bin/swift" --version
  else
    log_warning "Swift is unavailable on architecture $ARCH"
    return 1
  fi
}
measure_install "Swift 6.x" "Runtime" install_swift

log_info "Box user measurement attempts complete"
exit "$measurement_failed"
EOF_BOX

chmod +x /tmp/box-measure.sh

# Resolve JSON output path to absolute before passing to box user.
# 'su - box' and 'sudo -i -u box' both create login shells that change
# the working directory to the box user's home (/home/box). Relative
# paths like 'data/disk-space-measurements.json' would then resolve to the wrong
# location, causing "No such file or directory" errors.
# See docs/case-studies/issue-46 for the full root cause analysis.
JSON_OUTPUT_FILE_ABS="$(realpath "$JSON_OUTPUT_FILE")"
# The box user needs to read and write the JSON file, but the GitHub Actions
# workspace directories (e.g. /home/runner/work/box/box/) are owned by
# 'runner' and typically have mode 750, so 'box' (not in the 'runner' group)
# cannot traverse them even if the file itself is world-readable.
# Solution: copy the JSON file to /tmp (world-accessible, mode 1777), run the
# box measurements against that copy, then copy the result back.
JSON_TMP_COPY="$(mktemp /tmp/disk-space-measurements-XXXXXX.json)"
cp "$JSON_OUTPUT_FILE_ABS" "$JSON_TMP_COPY"
chmod o+rw "$JSON_TMP_COPY"

log_debug "Handing to the box user: NODE_MAJOR=$NODE_MAJOR NVM_INSTALL_VERSION=$NVM_INSTALL_VERSION JAVA_MAJOR=$JAVA_MAJOR BOX_VERBOSE=$BOX_VERBOSE"
log_debug "Generated script: /tmp/box-measure.sh ($(wc -l </tmp/box-measure.sh) lines), JSON copy: $JSON_TMP_COPY"

# Execute box user measurements against the /tmp copy.
# `su -` and `sudo -i` both start a login shell with a fresh environment, so the
# versions resolved above are passed explicitly; /tmp/box-measure.sh asserts
# each one (issue #115). `env` is used rather than a bare VAR=value prefix
# because sudo's env_reset policy rejects unlisted variables.
measurement_status=0
if [ "$EUID" -eq 0 ]; then
  printf -v swift_candidates_arg '%q' "$SWIFT_CANDIDATES"
  su - box -c "env NODE_MAJOR='$NODE_MAJOR' NVM_INSTALL_VERSION='$NVM_INSTALL_VERSION' JAVA_MAJOR='$JAVA_MAJOR' SWIFT_CANDIDATES=$swift_candidates_arg BOX_VERBOSE='$BOX_VERBOSE' bash /tmp/box-measure.sh '$JSON_TMP_COPY'" || measurement_status=$?
else
  sudo -i -u box env "NODE_MAJOR=$NODE_MAJOR" "NVM_INSTALL_VERSION=$NVM_INSTALL_VERSION" "JAVA_MAJOR=$JAVA_MAJOR" "SWIFT_CANDIDATES=$SWIFT_CANDIDATES" "BOX_VERBOSE=$BOX_VERBOSE" bash /tmp/box-measure.sh "$JSON_TMP_COPY" || measurement_status=$?
fi

# Copy the updated measurements back to the original location
cp "$JSON_TMP_COPY" "$JSON_OUTPUT_FILE_ABS"
rm -f "$JSON_TMP_COPY"

rm -f /tmp/box-measure.sh

# ============================================================================
# FINALIZE
# ============================================================================
log_step "Finalizing Measurements"

cleanup_for_measurement
FINAL_MB=$(get_disk_usage_mb)
TOTAL_MB=$(awk "BEGIN {printf \"%.2f\", $FINAL_MB - $BASELINE_MB}")

finalize_json_output "$TOTAL_MB" "$measurement_status"

if [ "$measurement_status" -ne 0 ]; then
  log_error "One or more box-user measurements failed. Partial results saved to: $JSON_OUTPUT_FILE"
  exit "$measurement_status"
fi

log_step "Measurement Complete!"
log_success "Total installation size: ${TOTAL_MB}MB"
log_success "Results saved to: $JSON_OUTPUT_FILE"

# Print summary
echo ""
echo "=== DISK SPACE SUMMARY ==="
cat "$JSON_OUTPUT_FILE" | python3 -c "
import json, sys
data = json.load(sys.stdin)
print(f\"Generated: {data['generated_at']}\")
print(f\"Total Size: {data['total_size_mb']}MB\")
print()
print('Components by Category:')
categories = {}
for comp in data['components']:
    cat = comp['category']
    if cat not in categories:
        categories[cat] = []
    categories[cat].append(comp)

for cat, comps in sorted(categories.items()):
    print(f'  {cat}:')
    for c in sorted(comps, key=lambda x: x['size_mb'], reverse=True):
        print(f\"    {c['name']}: {c['size_mb']}MB\")
" 2>/dev/null || cat "$JSON_OUTPUT_FILE"
