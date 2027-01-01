#!/usr/bin/env bash
# BuildKit validates FROM without --build-arg even when the example overrides it.
set -euo pipefail
cd "$(dirname "$0")/.."
export DIND_IMAGE=box-dind-js
docker() {
  case "$1" in
    info | rmi) ;;
    build)
      [[ "$3" == "BASE_IMAGE=$DIND_IMAGE" ]] || exit 1
      grep -Fxq 'ARG BASE_IMAGE=konard/box-dind:latest' "${!#}/Dockerfile" || exit 1
      ;;
    run) echo 0 ;;
    *) exit 1 ;;
  esac
}
export -f docker
bash tests/dind/example-sudoers-extension.sh
