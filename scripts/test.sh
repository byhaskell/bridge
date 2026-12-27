#!/bin/zsh
set -e
cd "${0:A:h}/.."
# Без Xcode SwiftPM не знаходить Testing.framework сам.
dev="$(xcode-select -p)/Library/Developer"
swift test --build-system native \
  -Xswiftc -F -Xswiftc "$dev/Frameworks" \
  -Xlinker -F -Xlinker "$dev/Frameworks" \
  -Xlinker -rpath -Xlinker "$dev/Frameworks" \
  -Xlinker -rpath -Xlinker "$dev/usr/lib" "$@"
