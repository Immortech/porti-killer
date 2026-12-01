#!/bin/bash
set -euo pipefail

if [[ $# -gt 1 ]]; then
    echo "Usage: $0 [output-directory]" >&2
    exit 2
fi
if [[ $(uname -s) != Darwin ]]; then
    echo "Porti Killer requires macOS." >&2
    exit 1
fi

project_dir=$(cd "$(dirname "$0")/.." && pwd -P)
output_dir=${1:-"$project_dir/build"}
bundle_id=org.immortech.PortiKiller
if [[ -z ${DEVELOPER_DIR:-} && $(xcode-select -p) == /Library/Developer/CommandLineTools && -d /Applications/Xcode.app/Contents/Developer ]]; then
    export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
fi

xcrun swift build --package-path "$project_dir" -c release --product PortiKiller
binary_dir=$(xcrun swift build --package-path "$project_dir" -c release --show-bin-path)
mkdir -p "$output_dir"
output_dir=$(cd "$output_dir" && pwd -P)
stage=$(mktemp -d "$output_dir/.porti-killer.XXXXXX")
trap 'rm -rf "$stage"' EXIT
app="$stage/Porti Killer.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
install -m 755 "$binary_dir/PortiKiller" "$app/Contents/MacOS/PortiKiller"
install -m 644 "$project_dir/Resources/AppIcon.icns" "$app/Contents/Resources/AppIcon.icns"
cat > "$app/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleIdentifier</key><string>$bundle_id</string>
    <key>CFBundleExecutable</key><string>PortiKiller</string>
    <key>CFBundleIconFile</key><string>AppIcon</string>
    <key>CFBundleName</key><string>Porti Killer</string>
    <key>CFBundleDisplayName</key><string>Porti Killer</string>
    <key>CFBundleInfoDictionaryVersion</key><string>6.0</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>0.1.0</string>
    <key>CFBundleVersion</key><string>1</string>
    <key>LSMinimumSystemVersion</key><string>14.0</string>
    <key>LSUIElement</key><true/>
</dict>
</plist>
PLIST

/usr/bin/plutil -lint "$app/Contents/Info.plist"
/usr/bin/codesign --force --sign - --timestamp=none "$app"
/usr/bin/codesign --verify --strict "$app"

# Publish the entire signed bundle in one rename, including during a reinstall.
destination="$output_dir/Porti Killer.app"
xcrun swift - "$app" "$destination" "$bundle_id" <<'SWIFT'
import Darwin
import Foundation

let source = CommandLine.arguments[1]
let destination = CommandLine.arguments[2]
let bundleID = CommandLine.arguments[3]
if renamex_np(source, destination, UInt32(RENAME_EXCL)) != 0 {
    guard errno == EEXIST else {
        perror("Publish Porti Killer")
        exit(1)
    }
    let attributes = try FileManager.default.attributesOfItem(atPath: destination)
    guard attributes[.type] as? FileAttributeType == .typeDirectory,
          Bundle(path: destination)?.bundleIdentifier == bundleID else {
        FileHandle.standardError.write(Data("Another item occupies \(destination). Choose a different output directory.\n".utf8))
        exit(1)
    }
    guard renamex_np(source, destination, UInt32(RENAME_SWAP)) == 0 else {
        perror("Replace Porti Killer")
        exit(1)
    }
}
SWIFT
printf 'Built %s\n' "$destination"
