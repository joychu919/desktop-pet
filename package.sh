#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
version=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' work/pet/Info.plist)
stage=$(mktemp -d)
trap 'rm -rf "$stage"' EXIT
bash work/pet/build.sh "$stage/desktop pet.app"
mkdir -p outputs
archive="desktop-pet-$version-arm64.zip"
ditto -c -k --norsrc --keepParent "$stage/desktop pet.app" "outputs/$archive"
ditto -x -k "outputs/$archive" "$stage/check"
codesign --verify --strict "$stage/check/desktop pet.app"
(cd outputs && shasum -a 256 "$archive" > "$archive.sha256")
