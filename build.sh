#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
APP="Build/AI Remote.app"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" Distribution
plutil -lint Info.plist
cp Info.plist "$APP/Contents/Info.plist"
cp Notices/*.txt "$APP/Contents/Resources/"
xcrun swift Design/Icon.swift
iconutil -c icns Build/AppIcon.iconset -o "$APP/Contents/Resources/AppIcon.icns"
minimum=$(plutil -extract LSMinimumSystemVersion raw Info.plist)
xcrun clang -O2 -std=c11 -Wall -Wextra -target "arm64-apple-macosx$minimum" -c Sources/RemoteAudio.c -o Build/build-audio.o
xcrun swiftc -import-objc-header Sources/RemoteAudio.h Build/build-audio.o -framework AudioUnit -framework CoreAudio -module-name AIRemote -O -target "arm64-apple-macosx$minimum" Sources/*.swift -o "$APP/Contents/MacOS/AIRemote"
actual=$(xcrun vtool -show-build "$APP/Contents/MacOS/AIRemote" | awk '$1 == "minos" {print $2}')
if [[ "$actual" != "$minimum" ]]; then
  echo "最低系统版本不一致：可执行文件 $actual，Info.plist $minimum" >&2
  exit 1
fi
source Installer/signing.sh
if [[ "$signing_identity" == "-" ]]; then
  echo "未配置固定证书，本次使用临时签名。升级可能需要重新授权。" >&2
fi
codesign --force --timestamp=none --sign "$signing_identity" "$APP"
verify_remote_signature "$APP"
