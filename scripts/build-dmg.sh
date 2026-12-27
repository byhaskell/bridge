#!/bin/zsh
set -e
cd "${0:A:h}/.."
scripts/build-app.sh
image=$(mktemp -d)
ditto build/Bridge.app "$image/Bridge.app"
ln -s /Applications "$image/Applications"
hdiutil create -quiet -ov -volname Bridge -srcfolder "$image" -format UDZO build/Bridge-mac-arm64.dmg
rm -r "$image"
