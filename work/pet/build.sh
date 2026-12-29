#!/bin/bash
set -eu
cd "$(dirname "$0")/../.."
dest="${1:-outputs/desktop pet.app}"
mkdir -p "$dest/Contents/MacOS" "$dest/Contents/Resources"
cp work/pet/Info.plist "$dest/Contents/"
gzip -dc work/cat.glb.gz > "$dest/Contents/Resources/cat.glb"
cp work/{Lids.bin,Motion.json,Chirp.wav,Pet.icns} "$dest/Contents/Resources/"
swiftc -target arm64-apple-macosx14.0 -O work/pet/{Model,Motion,CatVoice,Portrait,Desktop}.swift -o "$dest/Contents/MacOS/desktop pet"
codesign --force --sign - "$dest"
codesign --verify --strict "$dest"
