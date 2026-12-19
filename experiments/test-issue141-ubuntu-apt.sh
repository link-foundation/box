#!/usr/bin/env bash
# Run real APT against an isolated, signed file archive. No network or root needed.
set -euo pipefail
export LC_ALL=C
cd "$(dirname "${BASH_SOURCE[0]}")/.."
source ubuntu/24.04/common.sh

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
mkdir -p "$work"/{sources.list.d,lists/partial,cache/archives/partial,repo,apt.conf.d,preferences.d}
export APT_CONFIG="$work/apt.conf"
cat >"$APT_CONFIG" <<CONF
Dir::Etc "$work";
Dir::State::lists "$work/lists";
Dir::Cache "$work/cache";
Dir::State::status "$work/status";
CONF
touch "$work/status"
# Never escalate to sudo or lose APT_CONFIG during the test.
maybe_sudo() { "$@"; }

export GNUPGHOME="$work/gnupg"
mkdir -m 700 "$GNUPGHOME"
gpg --batch --passphrase '' --quick-generate-key 'Box APT test' ed25519 sign 0
gpg --export >"$work/key.gpg"
cat >"$work/sources.list.d/ubuntu.sources" <<SOURCES
Types: deb
URIs: file:$work/repo
Suites: ./
Signed-By: $work/key.gpg
SOURCES

cd "$work/repo"
cat >Packages <<PACKAGES
Package: tesseract-ocr
Version: 1
Architecture: all
Filename: tesseract-ocr.deb
Size: 1
SHA256: $(printf x | sha256sum | cut -d' ' -f1)
Description: Ubuntu package fixture

PACKAGES
# Use a fixed past date. The clock suite stubs date(1), while APT uses system time.
cat >Release <<RELEASE
Date: Wed, 01 Jan 2020 00:00:00 +0000
SHA256:
 $(sha256sum Packages | cut -d' ' -f1) $(wc -c <Packages) Packages
RELEASE
gpg --batch --clearsign -o InRelease Release
gpgconf --kill gpg-agent

cran="$work/sources.list.d/cran.list"
echo "deb file:$work/missing-cran noble-cran40/" >"$cran"
status=0
apt-get update >"$work/update.log" 2>&1 || status=$?
cat "$work/update.log"
test "$status" = 100
grep -q 'missing-cran' "$work/update.log"

rm -rf "$work/lists"
mkdir -p "$work/lists/partial"
apt_get_ubuntu update
# APT parses source files even during a simulated install. A malformed
# optional source makes an accidentally unscoped install fail deterministically.
echo 'invalid source' >"$cran"
apt_get_ubuntu -s install -y tesseract-ocr | grep 'Inst tesseract-ocr'
grep -qx 'invalid source' "$cran"

# Reproduce a mirror serving Packages that does not match signed metadata.
rm -rf "$work/lists"
mkdir -p "$work/lists/partial"
sed -i 's/Version: 1/Version: 2/' Packages
if apt_get_ubuntu update >"$work/skew.log" 2>&1; then
  echo 'Mismatched Ubuntu metadata was accepted' >&2
  exit 1
fi
grep 'Hash Sum mismatch' "$work/skew.log"

sed -i 's/Version: 2/Version: 1/' Packages
rm InRelease
if apt_get_ubuntu update >"$work/unsigned.log" 2>&1; then
  echo 'Unsigned Ubuntu metadata was accepted' >&2
  exit 1
fi
grep 'is not signed' "$work/unsigned.log"
