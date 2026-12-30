#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p Build
minimum=$(plutil -extract LSMinimumSystemVersion raw Info.plist)
xcrun clang -O2 -std=c11 -Wall -Wextra -target "arm64-apple-macosx$minimum" -c Sources/RemoteAudio.c -o Build/test-audio.o
version=$(plutil -extract CFBundleShortVersionString raw Info.plist)
plutil -create xml1 Build/TestInfo.plist
plutil -insert CFBundleShortVersionString -string "$version" Build/TestInfo.plist
plutil -insert CFBundleIdentifier -string app.airemote.g9n9n.tests Build/TestInfo.plist
xcrun swiftc -import-objc-header Sources/RemoteAudio.h Build/test-audio.o -framework AudioUnit -framework CoreAudio -target "arm64-apple-macosx$minimum" Sources/{Remote,Voice,DirectMic,Controller,Keys,UniversalButtons,AppSupport,ShortReports,Interface}.swift Tests/main.swift -o Build/TestRemote -Xlinker -sectcreate -Xlinker __TEXT -Xlinker __info_plist -Xlinker Build/TestInfo.plist
Build/TestRemote "$version"
xcrun clang -std=c11 -Wall -Wextra -Werror -O2 -target "arm64-apple-macosx$minimum" \
  Tests/RemoteAudioTest.c -framework AudioUnit -framework CoreAudio -framework CoreFoundation -o Build/TestAudio
Build/TestAudio
xcrun swiftc Sources/{Keys,ShortReports}.swift Diagnostics/Buttons/Check.swift Tests/DirectionCheck.swift -o Build/TestDirections
Build/TestDirections
