#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
APP_NAME="PureMD"
OLD_APP="/Applications/MD阅读.app"
SRC_APP="$ROOT_DIR/dist/${APP_NAME}.app"
DEST_APP="/Applications/${APP_NAME}.app"
STAGING_APP="/Applications/.${APP_NAME}.app.staging.$$"
LSREGISTER="/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister"

cleanup() {
    rm -rf "$STAGING_APP" 2>/dev/null || true
}
trap cleanup EXIT

if [[ ! -d "$SRC_APP" ]]; then
    echo "Error: $SRC_APP does not exist. Run scripts/build_app.sh first." >&2
    exit 1
fi

echo "==> Stopping previously installed instance (if running)..."
pkill -f "/Applications/${APP_NAME}.app/Contents/MacOS/${APP_NAME}" 2>/dev/null || true
pkill -f "/Applications/MD阅读.app/Contents/MacOS/MDReader" 2>/dev/null || true
sleep 0.2

if [[ -d "$OLD_APP" ]]; then
    echo "==> Removing previous Chinese-named install ($OLD_APP)..."
    "$LSREGISTER" -u "$OLD_APP" 2>/dev/null || true
    rm -rf "$OLD_APP"
fi

echo "==> Safely installing to $DEST_APP..."
cp -R "$SRC_APP" "$STAGING_APP"
xattr -dr com.apple.quarantine "$STAGING_APP" 2>/dev/null || true

swift - "$STAGING_APP" "$DEST_APP" << 'SWIFT'
import Foundation

let stagingURL = URL(fileURLWithPath: CommandLine.arguments[1])
let destURL = URL(fileURLWithPath: CommandLine.arguments[2])
let fm = FileManager.default

do {
    if fm.fileExists(atPath: destURL.path) {
        _ = try fm.replaceItemAt(destURL, withItemAt: stagingURL, backupItemName: nil, options: [])
    } else {
        try fm.moveItem(at: stagingURL, to: destURL)
    }
} catch {
    fputs("Error: Failed to install \(destURL.path): \(error)\n", stderr)
    exit(1)
}
SWIFT

echo "==> Unregistering build-dir copy and registering $DEST_APP with LaunchServices..."
"$LSREGISTER" -u "$SRC_APP" 2>/dev/null || true
"$LSREGISTER" -f "$DEST_APP"

echo "==> Setting ${APP_NAME}.app as default handler for .md documents..."
swift - "$DEST_APP" << 'SWIFT'
import Foundation
import AppKit
import UniformTypeIdentifiers
import CoreServices

let appURL = URL(fileURLWithPath: CommandLine.arguments[1]).standardizedFileURL
let bundleID = "com.bob2026.puremd"

var contentTypes: [UTType] = []
for t in UTType.types(tag: "md", tagClass: .filenameExtension, conformingTo: nil) {
    if !t.isDynamic && !contentTypes.contains(t) {
        contentTypes.append(t)
    }
}
if let daring = UTType("net.daringfireball.markdown"), !daring.isDynamic, !contentTypes.contains(daring) {
    contentTypes.append(daring)
}
if let pubMD = UTType("public.markdown"), !pubMD.isDynamic, !contentTypes.contains(pubMD) {
    contentTypes.append(pubMD)
}

for utType in contentTypes {
    let status = LSSetDefaultRoleHandlerForContentType(utType.identifier as CFString, .all, bundleID as CFString)
    print("LSSetDefaultRoleHandlerForContentType(\(utType.identifier)) -> \(status)")
}

let tempFile = FileManager.default.temporaryDirectory.appendingPathComponent("verify-\(UUID().uuidString).md")
try? "# test".write(to: tempFile, atomically: true, encoding: .utf8)

// Allow LaunchServices daemon a moment to propagate the updated default handler
var resolved: URL?
for _ in 0..<10 {
    resolved = NSWorkspace.shared.urlForApplication(toOpen: tempFile)
    if resolved?.standardizedFileURL == appURL {
        break
    }
    Thread.sleep(forTimeInterval: 0.3)
}
try? FileManager.default.removeItem(at: tempFile)

guard let resolved else {
    fputs("ERROR: No default app resolved for .md file\n", stderr)
    exit(1)
}

print("Verified default app for .md file: \(resolved.path)")
if resolved.standardizedFileURL != appURL {
    fputs("ERROR: Default app mismatch! Expected \(appURL.path), got \(resolved.path)\n", stderr)
    exit(1)
}
SWIFT

echo "==> Refreshing Finder, QuickLook, and IconServices icon caches..."
touch "$DEST_APP"
qlmanage -r >/dev/null 2>&1 || true
qlmanage -r cache >/dev/null 2>&1 || true
rm -rf "$(getconf DARWIN_USER_CACHE_DIR)com.apple.iconservices" 2>/dev/null || true
killall -u "$USER" iconservicesagent com.apple.quicklook.ThumbnailsAgent QuickLookUIService Finder 2>/dev/null || true

echo "==> Installation and default handler setup complete!"
