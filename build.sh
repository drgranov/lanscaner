#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT
bundle="$tmp/lanscaner.app"
app="$bundle/Contents"
mkdir -p "$app/MacOS" "$app/Resources"
swiftc -swift-version 6 -warnings-as-errors Source/VendorRegistry.swift Source/History.swift Source/Identity.swift Source/OpenWrt.swift Source/DeviceActions.swift Source/SSDP.swift Source/Inventory.swift Source/LocalNetwork.swift Source/Names.swift Source/Assistant.swift Tests/main.swift -o "$tmp/tests"
"$tmp/tests"
swiftc -swift-version 6 -warnings-as-errors Source/SSDP.swift Source/Inventory.swift Source/Names.swift Source/LocalNetwork.swift Source/Assistant.swift Tests/API.swift -o "$tmp/api-tests"
"$tmp/api-tests"
mkdir -p "$app/Helpers"
helper="$app/Helpers/lanscaner-mcp"
swiftc -swift-version 6 -warnings-as-errors -O Source/LocalChannel.swift MCP/main.swift -o "$helper"
codesign --force --sign - "$helper"
python3 Tests/mcp.py "$helper"
swiftc -swift-version 6 -warnings-as-errors -D MCP_TEST Source/LocalChannel.swift Source/MCPBridge.swift Tests/Bridge.swift -o "$tmp/bridge-tests"
"$tmp/bridge-tests" "$tmp/mcp"
swiftc -swift-version 6 -warnings-as-errors Source/Theme.swift Tests/Appearance.swift -o "$tmp/theme-tests"
"$tmp/theme-tests"
swiftc -swift-version 6 -warnings-as-errors Source/History.swift Source/SSDP.swift Source/Inventory.swift Source/LocalNetwork.swift Source/Names.swift Tests/ScanHistory.swift -o "$tmp/history-tests"
"$tmp/history-tests"
plutil -lint Source/Info.plist
cp Source/Info.plist "$app/"
cp Icon.icns vendors.json Registries/MA-M.json Registries/MA-S.json Registries/IAB.json "$app/Resources/"
swiftc -swift-version 6 -warnings-as-errors -O -whole-module-optimization Source/*.swift -o "$app/MacOS/lanscaner"
codesign --force --sign - "$bundle"
ditto --noextattr "$bundle" lanscaner.app
codesign --verify --strict --verbose "$bundle"
codesign --verify --verbose lanscaner.app
