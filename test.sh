#!/bin/bash
# A synthetic wrapper. No game, Wine, network or real home directory needed.
set -euo pipefail
cd "$(dirname "$0")"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp"
app="$HOME/Applications/Sikarugir/Mir Tankov.app"
support="$app/Contents/SharedSupport"
game="$support/prefix/drive_c/Games/Tanki"
mkdir -p "$game/win64" "$support/wine"
touch "$game/win64/Tanki.exe"
echo 'wine sikarugir 11.0 (revision 1)' > "$support/wine/version"
info="$app/Contents/Info.plist"
plutil -create xml1 "$info"
plutil -insert CFBundleVersion -string 1.0.31 "$info"
for key in DXVK D3DMETAL; do plutil -insert "$key" -integer 0 "$info"; done
a="$game/dxmt.conf"
b="$game/win64/dxmt.conf"
bash tanki.sh check
[[ ! -e "$a" && ! -e "$b" ]]
bash tanki.sh apply
cmp "$a" "$b"
grep -Fx 'd3d11.maxFeatureLevel = 10_0' "$a"
cp "$a" "$tmp/reference"
bash tanki.sh apply
echo custom >> "$b"
if bash tanki.sh undo; then exit 1; fi
cmp "$a" "$tmp/reference"
cp "$a" "$b"
bash tanki.sh undo
[[ ! -e "$a" && ! -e "$b" ]]
echo custom > "$b"
if bash tanki.sh apply; then exit 1; fi
[[ ! -e "$a" && $(cat "$b") == custom ]]
cp "$tmp/reference" "$b"
bash tanki.sh apply
bash tanki.sh undo
[[ ! -e "$a" ]]
cmp "$b" "$tmp/reference"
plutil -replace DXVK -integer 1 "$info"
if bash tanki.sh apply; then exit 1; fi
[[ ! -e "$a" ]]
echo PASS
