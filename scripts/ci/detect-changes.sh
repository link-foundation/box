#!/usr/bin/env bash
#
# CI change detection for the Build and Release workflow (.github/workflows/release.yml).
#
# Decides which Docker images need to be (re)built/tested for a given event and
# writes the per-category / per-image / per-language flags plus the aggregate
# `should-build` decision to $GITHUB_OUTPUT (and stdout for the run log).
#
# A PR synchronization can push several commits at once. Compare the old
# head with the new head (second parent of the merge preview), so a later
# docs-only push stays cheap without losing changes earlier in the same push.
# Open, reopen and ready events need the entire PR. Drafts defer image jobs.
# On main, include changes since the last successful release.
#
# Testability: the file-classification logic is pure. Set CHANGED_FILES_OVERRIDE
# to a newline-separated list of paths to bypass git entirely (used by the unit
# test experiments/test-issue108-detect-changes.sh). The git-range resolution is
# itself exercised by the same test against throwaway repositories.
#
# Inputs (environment):
#   GITHUB_EVENT_NAME   - 'pull_request' | 'push' | 'workflow_dispatch' | ...
#   PR_ACTION           - synchronize can use the previous PR head
#   PR_DRAFT            - true defers the image matrix until ready
#   PR_BASE_SHA         - github.event.pull_request.base.sha (fallback only)
#   PUSH_BEFORE_SHA     - github.event.before (push or synchronize)
#   CHANGED_FILES_OVERRIDE - optional newline list of paths (skips git)
#   GITHUB_OUTPUT       - optional GitHub Actions output file
#
# Languages must stay in sync with the matrices in release.yml.

set -euo pipefail

# shellcheck source=scripts/ci/run-with-commands-stopped.sh
source "$(dirname "${BASH_SOURCE[0]}")/run-with-commands-stopped.sh"

LANGUAGES="python go rust java kotlin ruby php perl swift lean rocq cpp assembly dotnet r"

log() { echo "$@"; }

# Resolve the "A B" git range whose `git diff --name-only A B` is the set of
# files we want to classify for this event. Prints the range on stdout.
resolve_range() {
  local event="${GITHUB_EVENT_NAME:-}"

  local before="${PUSH_BEFORE_SHA:-}" candidate history
  if [ "$event" = "pull_request" ]; then
    if git rev-parse --verify -q "HEAD^2" >/dev/null 2>&1; then
      if [ "${PR_ACTION:-}" = synchronize ] && [[ "$before" =~ ^[0-9a-f]{40}$ ]] \
        && git merge-base --is-ancestor "$before" HEAD^2 2>/dev/null; then
        echo "$before HEAD^2"
      elif [ -z "${PR_ACTION:-}" ] && git rev-parse --verify -q "HEAD^2^" >/dev/null 2>&1; then
        # Local callers without an event payload request a per-commit diff.
        echo "HEAD^2^ HEAD^2"
      else
        echo "HEAD^1 HEAD"
      fi
    elif [[ "${PR_BASE_SHA:-}" =~ ^[0-9a-f]{40}$ ]]; then
      echo "$PR_BASE_SHA HEAD"
    fi
    return 0
  fi

  # Only an ancestor of the old tip can safely widen the push range.
  if [ "$event" = push ]; then
    if ! [[ "$before" =~ ^[0-9a-f]{40}$ ]] || ! git rev-parse --verify -q "$before^{commit}" >/dev/null; then
      return 0 # initial push or unavailable history: select everything
    fi
    if [ -n "${GH_TOKEN:-}" ] && [ -n "${GITHUB_REPOSITORY:-}" ]; then
      if history=$(gh api --paginate \
        "repos/$GITHUB_REPOSITORY/actions/workflows/release.yml/runs?branch=main&event=push&status=success&per_page=100" \
        --jq '.workflow_runs[].head_sha'); then
        while IFS= read -r candidate; do
          if [[ "$candidate" =~ ^[0-9a-f]{40}$ ]] && git merge-base --is-ancestor "$candidate" "$before" 2>/dev/null; then
            echo "$candidate HEAD"
            return
          fi
        done <<<"$history"
      fi
      log "::notice::No successful release ancestor verified. Checking every tracked file." >&2
      return 0
    fi
    echo "$before HEAD"
    return
  fi
  last_resort_range
}

# HEAD~1..HEAD, but only if HEAD~1 is actually reachable. It is not in a
# shallow checkout - actions/checkout defaults to fetch-depth: 1 - nor on a
# repository's root commit. Printing a range that cannot be resolved used to
# take the whole script down: `git diff` exits 128, and the `|| git diff
# --name-only HEAD~1 HEAD` fallback below re-ran the identical failing command,
# so under `set -euo pipefail` the script died with `error: Could not access
# HEAD~1` and wrote not one output. Print nothing instead and let the caller
# degrade (issue #115).
last_resort_range() {
  if git rev-parse --verify -q "HEAD~1" >/dev/null 2>&1; then
    echo "HEAD~1 HEAD"
  fi
}

# Print the newline-separated list of changed file paths for this event.
get_changed_files() {
  if [ -n "${CHANGED_FILES_OVERRIDE:-}" ]; then
    printf '%s\n' "$CHANGED_FILES_OVERRIDE"
    return
  fi
  local range files
  range=$(resolve_range)

  if [ -n "$range" ]; then
    log "Comparing range: ${range}" >&2
    # shellcheck disable=SC2086
    if files="$(git diff --no-renames --name-only $range -- 2>/dev/null)"; then
      if [ -n "${GITHUB_OUTPUT:-}" ]; then
        printf 'compare-base=%s\n' "${range%% *}" >>"$GITHUB_OUTPUT"
      fi
      printf '%s\n' "$files"
      return
    fi
    log "Range ${range} did not resolve; falling back to every tracked file" >&2
  else
    log "No verified diff range available; falling back to every tracked file" >&2
  fi

  # Never under-build. With no usable range the safe classification is "all of
  # it changed": a build that was not needed costs runner minutes, a build that
  # was needed and skipped ships an unbuilt image.
  git ls-files
}

# matches REGEX < files -> echoes "true"/"false"
matches() {
  local regex="$1"
  if grep -E "$regex" >/dev/null; then
    echo "true"
  else
    echo "false"
  fi
}

set_output() {
  local name="$1" value="$2"
  log "${name}=${value}"
  if [ -n "${GITHUB_OUTPUT:-}" ]; then
    echo "${name}=${value}" >>"$GITHUB_OUTPUT"
  fi
}

main() {
  local changed_files
  changed_files="$(get_changed_files)"
  # Git quotes paths containing non-ASCII or control bytes. Strip the
  # opening quote for prefix matching, retaining escaped line breaks.
  changed_files="$(sed 's/^"//' <<<"$changed_files")"

  log "=== Changed files (classified for build decision) ==="
  if [ -z "$changed_files" ]; then
    log "  (none)"
  else
    run_with_commands_stopped sed 's/^/  /' <<<"$changed_files"
  fi
  log ""

  # --- Top-level categories ---
  local docker scripts ubuntu workflow version
  docker=$(printf '%s\n' "$changed_files" | matches '^Dockerfile$')
  scripts=$(printf '%s\n' "$changed_files" | matches '^scripts/')
  ubuntu=$(printf '%s\n' "$changed_files" | matches '^ubuntu/')
  workflow=$(printf '%s\n' "$changed_files" | matches '^\.github/(workflows|actions)/')
  version=$(printf '%s\n' "$changed_files" | matches '^VERSION$')
  set_output docker "$docker"
  set_output scripts "$scripts"
  set_output ubuntu "$ubuntu"
  set_output workflow "$workflow"
  set_output version "$version"

  # --- Per-image categories ---
  local js essentials full common dind
  js=$(printf '%s\n' "$changed_files" | matches '^ubuntu/24\.04/js/')
  essentials=$(printf '%s\n' "$changed_files" | matches '^ubuntu/24\.04/essentials-box/')
  full=$(printf '%s\n' "$changed_files" | matches '^(ubuntu/24\.04/full-box/|Dockerfile$|scripts/)')
  common=$(printf '%s\n' "$changed_files" | matches '^ubuntu/24\.04/common\.sh$')
  # dind: image source and the CI example tests that exercise it. Documentation
  # under docs/dind/ is intentionally NOT a build trigger (issue #108: docs and
  # other non-essential files must not run the image build/test matrix).
  dind=$(printf '%s\n' "$changed_files" | matches '^(ubuntu/24\.04/dind/|tests/dind/)')
  set_output js "$js"
  set_output essentials "$essentials"
  set_output full "$full"
  set_output common "$common"
  set_output dind "$dind"

  # --- Per-language categories ---
  local lang val
  for lang in $LANGUAGES; do
    val=$(printf '%s\n' "$changed_files" | matches "^ubuntu/24\\.04/${lang}/")
    set_output "$lang" "$val"
  done

  # --- Aggregate build decision ---
  local should_build="false" reason="no relevant changes detected"
  if [ "${GITHUB_EVENT_NAME:-}" = "workflow_dispatch" ]; then
    should_build="true"
    reason="manual dispatch"
  elif [ "$docker" = "true" ]; then
    should_build="true"
    reason="Dockerfile changes"
  elif [ "$scripts" = "true" ]; then
    should_build="true"
    reason="scripts changes"
  elif [ "$ubuntu" = "true" ]; then
    should_build="true"
    reason="ubuntu modular scripts changes"
  elif [ "$workflow" = "true" ]; then
    should_build="true"
    reason="workflow/action changes"
  elif [ "$version" = "true" ]; then
    should_build="true"
    reason="VERSION file changes"
  elif [ "$dind" = "true" ]; then
    should_build="true"
    reason="dind image/test changes"
  fi
  if [ "${GITHUB_EVENT_NAME:-}" = pull_request ] && [ "${PR_DRAFT:-}" = true ]; then
    log "::notice::Draft PR runs fast checks. The full PR diff selects image builds on ready_for_review."
    should_build=false
    reason="draft PR"
  fi
  set_output should-build "$should_build"
  log ""
  if [ "$should_build" = "true" ]; then
    log "Build needed: ${reason}"
  else
    log "No build needed: ${reason}"
  fi
}

main "$@"
