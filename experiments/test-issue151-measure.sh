#!/usr/bin/env bash
# Under measure_install's conditional, errexit cannot catch installer errors.
set -euo pipefail
cd "$(dirname "$0")/.."
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
export HOME="$work" TMPDIR="$work" JAVA_MAJOR=25 SDKMAN_DIR="$work/.sdkman"
mkdir -p "$SDKMAN_DIR/bin" "$HOME/.perl5/etc"
echo : >"$SDKMAN_DIR/bin/sdkman-init.sh"
echo : >"$HOME/.perl5/etc/bashrc"

sed -n '/^install_golang() {/,/^}/p; /^install_sdkman_java() {/,/^}/p; /^install_kotlin() {/,/^}/p; /^install_perlbrew_perl() {/,/^}/p; /^install_rbenv_ruby() {/,/^}/p' scripts/measure-disk-space.sh >"$work/measure"
# shellcheck source=/dev/null
source "$work/measure"
curl() {
  case "$*" in
    *go.dev*) return 22 ;;
    *) echo : ;;
  esac
}
git() { return 1; }
rbenv() { return 1; }
tar() { return 1; }
sdk() { return 1; }
perlbrew() {
  if [[ $1 == available ]]; then echo perl-5.40.0; else return 1; fi
}

failures=0
for install in install_golang install_sdkman_java install_kotlin install_perlbrew_perl install_rbenv_ruby; do
  if ("$install"); then
    echo "FAIL: $install accepted a failed installation"
    failures=$((failures + 1))
  else
    echo "PASS: $install propagated failure"
  fi
done
[[ $failures == 0 ]]
# Existing SDKMAN candidates are usable even if sdk refuses a reinstall.
mkdir -p "$SDKMAN_DIR/candidates/"{java,kotlin}/current/bin
for tool in .go/bin/go .sdkman/candidates/java/current/bin/java .sdkman/candidates/kotlin/current/bin/kotlinr .perl5/perls/perl-5.40.0/bin/perl .rbenv/versions/4.0.10/bin/ruby; do
  mkdir -p "$HOME/${tool%/*}"
  ln -s "$(type -P true)" "$HOME/$tool"
done
curl() {
  case "$*" in
    *go.dev*) echo go1.26.0 ;;
    *) echo : ;;
  esac
}
git() { :; }
tar() { :; }
rbenv() { if [[ $* == 'install -l' ]]; then echo 4.0.10; fi; }
perlbrew() { if [[ $1 == available ]]; then echo perl-5.40.0; fi; }
for install in install_golang install_sdkman_java install_kotlin install_perlbrew_perl install_rbenv_ruby; do
  ("$install") >/dev/null
  echo "PASS: $install accepted a working local runtime"
done
mv "$SDKMAN_DIR/candidates/kotlin/current/bin/"{kotlinr,kotlin}
install_kotlin
