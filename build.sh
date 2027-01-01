#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT
bundle="$tmp/lanscaner.app"
app="$bundle/Contents"
mkdir -p "$app/MacOS" "$app/Resources"
swiftc -swift-version 6 -warnings-as-errors Source/VendorRegistry.swift Source/History.swift Source/Identity.swift Source/OpenWrt.swift Source/DeviceActions.swift Source/SSDP.swift Source/Inventory.swift Source/LocalNetwork.swift Source/Names.swift Source/Assistant.swift Source/Language.swift Tests/main.swift -o "$tmp/tests"
"$tmp/tests"
swiftc -swift-version 6 -warnings-as-errors Source/SSDP.swift Source/Inventory.swift Source/Names.swift Source/LocalNetwork.swift Source/Assistant.swift Source/Language.swift Tests/API.swift -o "$tmp/api-tests"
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
swiftc -swift-version 6 -warnings-as-errors Source/History.swift Source/HistoryDB.swift Source/SSDP.swift Source/Inventory.swift Source/LocalNetwork.swift Source/Names.swift Tests/ScanHistory.swift -o "$tmp/history-tests"
"$tmp/history-tests"
swiftc -swift-version 6 -warnings-as-errors Source/RouterProfiles.swift Source/Configuration.swift Source/OpenWrt.swift Source/SSDP.swift Source/Inventory.swift Source/Names.swift Source/LocalNetwork.swift Source/Language.swift Source/Theme.swift Tests/Routers.swift -o "$tmp/router-tests"
"$tmp/router-tests"
python3 Tests/languages.py
plutil -lint Source/Info.plist
cp Source/Info.plist "$app/"
cp Languages.json Icon.icns vendors.json Registries/MA-M.json Registries/MA-S.json Registries/IAB.json "$app/Resources/"
swiftc -swift-version 6 -warnings-as-errors -O -whole-module-optimization Source/*.swift -o "$app/MacOS/lanscaner"
codesign --force --sign - "$bundle"
codesign --verify --strict --deep --verbose "$bundle"
# Package only this build, even if the working tree contains previous releases.
ditto -c -k --keepParent --noextattr "$bundle" "$tmp/lanscaner.zip"
ditto -xk "$tmp/lanscaner.zip" "$tmp/unpacked"
codesign --verify --strict --deep "$tmp/unpacked/lanscaner.app"
diff -qr "$bundle" "$tmp/unpacked/lanscaner.app"
ditto --noextattr "$bundle" lanscaner.app
codesign --verify --verbose lanscaner.app
mv -f "$tmp/lanscaner.zip" lanscaner.zip
echo "PASS macOS archive matches fresh signed bundle"
