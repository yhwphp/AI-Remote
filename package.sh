#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
export LC_ALL=en_US.UTF-8
mkdir -p Distribution
bash Installer/build.sh
cmp Info.plist "Build/AI Remote.app/Contents/Info.plist" || { echo "请先运行 ./build.sh 更新应用" >&2; exit 1; }
version=$(plutil -extract CFBundleShortVersionString raw Info.plist)
image="Distribution/AI-Remote-${version}-AppleSilicon.dmg"
stage=$(mktemp -d Build/Package.XXXXXXXX)
python3 - <<'PY'
from pathlib import Path
from base64 import b64encode
import plistlib
info=plistlib.loads(Path('Info.plist').read_bytes())
page=Path('Resources/guide.html').read_text()
page=page.replace('{{VERSION}}',info['CFBundleShortVersionString']).replace('{{MIN_OS}}',info['LSMinimumSystemVersion'])
for n in ['0','1common','1composer','1','2direct','3']:
 page=page.replace('PREVIEW'+str(n),b64encode(Path('Build/page%s.png'%n).read_bytes()).decode())
assert 'PREVIEW' not in page and '{{' not in page
Path('Distribution/安装与使用.html').write_text(page)
PY
pkg="AI-Remote-${version}-AppleSilicon.pkg"
cp "Distribution/$pkg" "$stage/"
cp Distribution/安装与使用.html "$stage/"
hdiutil create -ov -srcfolder "$stage" -fs HFS+ -volname "AI Remote" -format UDZO "$image"
hdiutil verify "$image" >/dev/null
mount=$(mktemp -d Build/Check.XXXXXXXX)
hdiutil attach -nobrowse -noautoopen -readonly -mountpoint "$PWD/$mount" "$image" >/dev/null
trap 'hdiutil detach "$PWD/$mount" >/dev/null' EXIT
cmp "$mount/安装与使用.html" "Distribution/安装与使用.html"
cmp "$mount/$pkg" "Distribution/$pkg"
shasum -a 256 "$image" | tee -a Distribution/SHA256.txt
shasum -a 256 -c Distribution/SHA256.txt
du -h "$image"
