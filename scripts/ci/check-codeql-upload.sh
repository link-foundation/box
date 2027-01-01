#!/usr/bin/env bash
# The local SARIF check cannot see processing errors on GitHub. Check the
# exact upload, as in the Python and JS pipeline templates (issue #154).
set -euo pipefail
id="${SARIF_ID:?Missing CodeQL upload ID}"
[[ "$id" =~ ^[a-zA-Z0-9-]+$ ]] || exit 1
if ! gh api --paginate "repos/${GITHUB_REPOSITORY:?}/code-scanning/analyses?sarif_id=$id" \
  | jq -es --arg id "$id" --arg sha "${GITHUB_SHA:?}" '
    length > 0 and all(.[]; type == "array" and length > 0 and
      all(.[]; .sarif_id == $id and .commit_sha == $sha and
        .error == "" and .warning == "" and .results_count == 0))
  ' >/dev/null; then
  echo "::error::Missing, mismatched or unclean stored CodeQL analysis for upload $id"
  exit 1
fi
