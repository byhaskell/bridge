#!/bin/zsh
set -e
cd "${0:A:h}/.."
swift build --build-system native -c release --product USBMobile

app="build/Bridge.app"
version=$(awk '/^## /{print $2; exit}' CHANGELOG.md)
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp .build/release/USBMobile "$app/Contents/MacOS/USBMobile"
cp -R Resources/*.lproj "$app/Contents/Resources/"

iconset="$(mktemp -d)/icon.iconset"
mkdir "$iconset"
swift scripts/make-icon.swift "$iconset"
iconutil -c icns "$iconset" -o "$app/Contents/Resources/icon.icns"
rm -rf "${iconset:h}"

cat > "$app/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleIdentifier</key><string>local.usb-mobile</string>
    <key>CFBundleName</key><string>Bridge</string>
    <key>CFBundleExecutable</key><string>USBMobile</string>
    <key>CFBundleIconFile</key><string>icon</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>$version</string>
    <key>CFBundleVersion</key><string>1</string>
    <key>CFBundleDevelopmentRegion</key><string>en</string>
    <key>CFBundleLocalizations</key><array><string>en</string><string>uk</string></array>
    <key>LSMinimumSystemVersion</key><string>14.0</string>
    <key>NSHighResolutionCapable</key><true/>
</dict>
</plist>
PLIST
codesign --force --sign - "$app"
echo "Готово: $app"
