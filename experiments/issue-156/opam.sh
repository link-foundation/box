#!/usr/bin/env bash
# Exercise opam's real switch setup against an empty local repo, without building OCaml.
set -euo pipefail
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
export HOME="$work" OPAMROOT="$work/root"
unset OPAMSWITCH OPAM_SWITCH_PREFIX
mkdir -p "$work/repo/packages"
echo 'opam-version: "2.0"' >"$work/repo/repo"
opam init --bare --disable-sandboxing --auto-setup -y default "$work/repo"
opam switch create default --empty -y
opam switch list --short
eval "$(opam env --switch=default --set-switch)"
[[ "$OPAM_SWITCH_PREFIX" == "$OPAMROOT/default" ]]
echo "Selected empty default switch"
[[ -z "$(opam list --installed --short)" ]]
