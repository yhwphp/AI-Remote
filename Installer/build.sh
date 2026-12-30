#!/bin/bash
# Personal, local assembly. The application and BlackHole remain separate components.
set -euo pipefail
cd "$(dirname "$0")/.."
export LC_ALL=en_US.UTF-8
app="Build/AI Remote.app"
cmp Info.plist "$app/Contents/Info.plist"
source Installer/signing.sh
verify_remote_signature "$app"
version=$(plutil -extract CFBundleShortVersionString raw Info.plist)
minimum=$(plutil -extract LSMinimumSystemVersion raw Info.plist)
work=$(mktemp -d Build/Installer.XXXXXXXX)
mkdir -p "$work"/{components,root,resources} Build/AudioRoute Distribution
sourcepkg=Build/AudioRoute/BlackHole2ch-0.7.1.pkg
if [[ ! -f "$sourcepkg" ]]; then
  curl --proto '=https' --proto-redir '=https' -fLsS --max-time 90 \
    https://existential.audio/downloads/BlackHole2ch-0.7.1.pkg -o "$work/driver.pkg"
  sourcepkg="$work/driver.pkg"
fi
echo "57b540f27a3e29c37e310e01bee0fdfab76733087e47f997ef9dccf851400dcf  $sourcepkg" | shasum -a 256 -c -
pkgutil --check-signature "$sourcepkg" | grep -F 'Existential Audio Inc. (Q5C99V536K)'
pkgutil --expand "$sourcepkg" "$work/vendor"
pkgutil --flatten "$work/vendor/BlackHole.pkg" "$work/components/BlackHole.pkg"
cp "$work/vendor/Resources/LICENSE" "$work/resources/BlackHole.txt"
cp Installer/{welcome,finish}.html "$work/resources/"
ditto --norsrc --noextattr "$app" "$work/root/AI Remote.app"
pkgbuild --analyze --root "$work/root" "$work/components.plist"
plutil -replace 0.BundleIsRelocatable -bool false "$work/components.plist"
plutil -replace 0.BundleOverwriteAction -string upgrade "$work/components.plist"
pkgbuild --root "$work/root" --component-plist "$work/components.plist" --install-location /Applications \
  --identifier app.airemote.g9n9n.desktop.pkg --version "$version" "$work/components/AIRemote.pkg"
sed -e "s/@VERSION@/$version/g" -e "s/@MINIMUM@/$minimum/g" Installer/Distribution.xml > "$work/Distribution"
target="Distribution/AI-Remote-$version-AppleSilicon.pkg"
productbuild --distribution "$work/Distribution" --resources "$work/resources" \
  --package-path "$work/components" "$work/AI-Remote.pkg"
pkgutil --expand-full "$work/AI-Remote.pkg" "$work/check"
product="$work/check/AIRemote.pkg/Payload/AI Remote.app"
driver="$work/check/BlackHole.pkg/Payload/BlackHole2ch.driver"
cmp "$product/Contents/MacOS/AIRemote" "$app/Contents/MacOS/AIRemote"
verify_remote_signature "$product"
codesign --verify --deep --strict "$driver"
cmp "$work/check/BlackHole.pkg/Scripts/preinstall" "$work/vendor/BlackHole.pkg/Scripts/preinstall"
cmp "$work/check/BlackHole.pkg/Scripts/postinstall" "$work/vendor/BlackHole.pkg/Scripts/postinstall"
cmp "$work/resources/BlackHole.txt" "$work/check/Resources/BlackHole.txt"
installer -showChoicesXML -pkg "$work/AI-Remote.pkg" -target / > "$work/choices.plist"
python3 - "$work/choices.plist" <<'PY'
from pathlib import Path
import sys, plistlib
rows=plistlib.loads(Path(sys.argv[1]).read_bytes())
options={r['choiceIdentifier']:r['choiceIsSelected'] for r in rows[0]['childItems']}
print("Local installer selections:",options)
missing=not Path('/Library/Audio/Plug-Ins/HAL/BlackHole2ch.driver/Contents/MacOS/BlackHole').exists()
assert options['app']==1 and options['mic']==int(missing)
PY
cp "$work/AI-Remote.pkg" "$target"
shasum -a 256 "$target" > Distribution/SHA256.txt
echo "$target"
