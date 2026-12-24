#!/bin/sh
# Builds Fridge.app (ad-hoc signed) without Xcode.
set -e
cd "$(dirname "$0")"
# Universal: Apple silicon and Intel.
pids=
for arch in arm64 x86_64; do
    swift build -c release --triple "$arch-apple-macosx14.0" --scratch-path ".build/$arch" &
    pids="$pids $!"
done
for pid in $pids; do wait "$pid"; done
rm -rf Fridge.app
mkdir -p Fridge.app/Contents/MacOS Fridge.app/Contents/Resources
cp AppIcon.icns Fridge.app/Contents/Resources/
lipo -create -output Fridge.app/Contents/MacOS/Fridge \
    .build/arm64/arm64-apple-macosx/release/Fridge .build/x86_64/x86_64-apple-macosx/release/Fridge
cat > Fridge.app/Contents/Info.plist <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>io.github.4nand1.fridge</string>
<key>CFBundleIconFile</key><string>AppIcon</string>
<key>CFBundleName</key><string>Fridge</string>
<key>CFBundleExecutable</key><string>Fridge</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>0.1.0</string>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>LSUIElement</key><true/>
<key>NSDownloadsFolderUsageDescription</key><string>Fridge shows how old your downloads are. Nothing leaves your Mac.</string>
</dict></plist>
PLIST
codesign --force -s - Fridge.app
echo "Built Fridge.app"
