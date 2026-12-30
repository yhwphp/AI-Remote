#!/bin/bash
# Build the GitHub application package. Do not redistribute third-party drivers.
set -euo pipefail
cd "$(dirname "$0")/.."
export LC_ALL=en_US.UTF-8
app="Build/AI Remote.app"
source Installer/signing.sh
verify_remote_signature "$app"
cmp Info.plist "$app/Contents/Info.plist"
version=$(plutil -extract CFBundleShortVersionString raw Info.plist)
minimum=$(plutil -extract LSMinimumSystemVersion raw Info.plist)
test "$(lipo -archs "$app/Contents/MacOS/AIRemote")" = arm64
test "$(xcrun vtool -show-build "$app/Contents/MacOS/AIRemote" | awk '$1 == "minos" {print $2}')" = "$minimum"
mkdir -p Distribution/Public
stage=$(mktemp -d Build/Public.XXXXXXXX)
mkdir -p "$stage/root" "$stage/components"
ditto --norsrc --noextattr "$app" "$stage/root/AI Remote.app"
pkgbuild --analyze --root "$stage/root" "$stage/Components.plist"
plutil -replace 0.BundleIsRelocatable -bool false "$stage/Components.plist"
plutil -replace 0.BundleOverwriteAction -string upgrade "$stage/Components.plist"
pkgbuild --root "$stage/root" --component-plist "$stage/Components.plist" --install-location /Applications \
  --identifier app.airemote.g9n9n.desktop.pkg --version "$version" "$stage/components/AIRemote.pkg"
cat > "$stage/Distribution" <<XML
<installer-gui-script minSpecVersion="2">
  <title>AI Remote $version · Mac 试用版</title>
  <domains enable_anywhere="false" enable_currentUserHome="false" enable_localSystem="true"/>
  <options customize="never" require-scripts="false" hostArchitectures="arm64"/>
  <volume-check><allowed-os-versions><os-version min="$minimum"/></allowed-os-versions></volume-check>
  <choices-outline><line choice="app"/></choices-outline>
  <choice id="app" title="AI Remote"><pkg-ref id="app.airemote.g9n9n.desktop.pkg"/></choice>
  <pkg-ref id="app.airemote.g9n9n.desktop.pkg" version="$version">#AIRemote.pkg</pkg-ref>
  <pkg-ref id="app.airemote.g9n9n.desktop.pkg">
    <must-close><app id="app.airemote.g9n9n.desktop"/></must-close>
  </pkg-ref>
</installer-gui-script>
XML
name="AI-Remote-$version-macOS-arm64.pkg"
productbuild --distribution "$stage/Distribution" --package-path "$stage/components" "$stage/$name"
pkgutil --expand-full "$stage/$name" "$stage/check"
payload="$stage/check/AIRemote.pkg/Payload/AI Remote.app"
verify_remote_signature "$payload"
cmp "$payload/Contents/MacOS/AIRemote" "$app/Contents/MacOS/AIRemote"
installer -showChoicesXML -pkg "$stage/$name" -target / > "$stage/choices.plist"
cp "$stage/$name" Distribution/Public/
(cd Distribution/Public && shasum -a 256 "$name" > SHA256SUMS && shasum -a 256 -c SHA256SUMS)
cp Distribution/Public/SHA256SUMS SHA256SUMS
