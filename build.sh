#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT
bundle="$tmp/lanscaner.app"
app="$bundle/Contents"
mkdir -p "$app/MacOS" "$app/Resources"
swiftc -swift-version 6 -warnings-as-errors Source/DeviceActions.swift Source/Inventory.swift Source/LocalNetwork.swift Source/Names.swift Source/Assistant.swift Tests/main.swift -o "$tmp/tests"
"$tmp/tests"
swiftc -swift-version 6 -warnings-as-errors Source/Inventory.swift Source/Names.swift Source/LocalNetwork.swift Source/Assistant.swift Tests/API.swift -o "$tmp/api-tests"
"$tmp/api-tests"
plutil -lint Source/Info.plist
cp Source/Info.plist "$app/"
cp Icon.icns vendors.json "$app/Resources/"
swiftc -swift-version 6 -warnings-as-errors -O -whole-module-optimization Source/*.swift -o "$app/MacOS/lanscaner"
codesign --force --sign - "$bundle"
ditto --noextattr "$bundle" lanscaner.app
codesign --verify --strict --verbose "$bundle"
codesign --verify --verbose lanscaner.app
