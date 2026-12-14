#!/usr/bin/env bash
# Build a candidate box-dind image: a published image plus this branch's
# entrypoint, cgroup helper and sudoers entry (issue #139).
# Usage: bash experiments/issue-139/build-candidate.sh [BASE_IMAGE] [TAG]
set -euo pipefail

repo="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
base="${1:-konard/box-dind:2.10.2}"
tag="${2:-box-dind-issue139-candidate}"

# Send only the two files the overlay copies, not the whole repository.
context="$(mktemp -d)"
trap 'rm -rf "$context"' EXIT
mkdir -p "$context/ubuntu/24.04/dind"
cp "$repo/ubuntu/24.04/dind/dind-entrypoint.sh" "$repo/ubuntu/24.04/dind/dind-cgroup-setup.sh" \
  "$context/ubuntu/24.04/dind/"

docker build -q --build-arg BASE_IMAGE="$base" -t "$tag" \
  -f "$repo/experiments/issue-139/candidate.Dockerfile" "$context"
echo "built $tag from $base"
