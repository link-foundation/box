#!/usr/bin/env bash
# Exercise the installer in the generated measurement script without downloads.
set -euo pipefail
cd "$(dirname "$0")/.."
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
export HOME="$work" OPAMROOT="$work/.opam"
sed -n '/^install_opam_rocq() {/,/^}/p' scripts/measure-disk-space.sh >"$work/rocq"
# shellcheck source=/dev/null
source "$work/rocq"
sudo() { :; }
bash() { :; }
command_exists() { [[ $1 == rocq ]]; }
rocq() { [[ $1 == -v ]]; }
opam() {
  echo "$*" >>"$work/commands"
  case "$1 ${2:-}" in
    'switch list') if [[ -d "$OPAMROOT/default" ]]; then echo default; fi ;;
    'switch create') mkdir -p "$OPAMROOT/default" ;;
    'env --switch=default') echo 'export OPAMSWITCH=default' ;;
    'install rocq-prover') [[ ${OPAMSWITCH:-} == default ]] ;;
    'install coq') return 1 ;;
  esac
}
unset OPAMSWITCH
install_opam_rocq
install_opam_rocq
[[ $(grep -c '^switch create default --empty' "$work/commands") == 1 ]]
[[ $(grep -c '^install rocq-prover -y' "$work/commands") == 2 ]]
echo 'PASS: fresh and existing switches select Rocq without a preliminary compiler build'

for file in scripts/{measure-disk-space,ubuntu-24-server-install}.sh ubuntu/24.04/{rocq,full-box}/install.sh; do
  grep -q 'opam init --bare ' "$file"
  grep -q 'opam switch create default --empty' "$file"
  grep -q 'opam env --switch=default --set-switch' "$file"
  echo "PASS: $file leaves compiler selection to the Rocq solver"
done
for file in scripts/{measure-disk-space,ubuntu-24-server-install}.sh ubuntu/24.04/{perl,full-box}/install.sh; do
  grep -Eq 'perlbrew install -j [2-4] "\$LATEST_PERL" --notest' "$file"
  echo "PASS: $file bounds parallel Perl compilation"
done
