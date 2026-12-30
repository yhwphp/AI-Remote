#!/bin/bash
# Download the pinned public package and open Apple's Installer for approval.
set -euo pipefail
export PATH=/usr/bin:/bin:/usr/sbin:/sbin LC_ALL=en_US.UTF-8
cd "$(dirname "$0")"
repo="yhwphp/AI-Remote"
die() { echo "$*" >&2; exit 1; }
[[ $(uname -s) == Darwin ]] || die "当前仅支持 Mac。Windows 版即将发布，敬请期待。"
[[ $(sysctl -n hw.optional.arm64 2>/dev/null || true) == 1 ]] || die "需要 Apple 芯片的 Mac，暂不支持 Intel。"
IFS=. read -r major minor rest <<<"$(sw_vers -productVersion)"
(( major > 14 || (major == 14 && minor >= 2) )) || die "需要 macOS 14.2 或更高版本。"
mode=install
mic=yes
for arg in "$@"; do
  case "$arg" in
    --local) mic=no ;;
    --download-only) mode=download ;;
    --verify-only) mode=verify ;;
    *) die "用法：bash install.sh [--local] [--download-only | --verify-only]" ;;
  esac
done
read -r hash package extra < SHA256SUMS
[[ $hash =~ ^[0-9a-f]{64}$ && $package =~ ^AI-Remote-([0-9]+\.[0-9]+\.[0-9]+)-macOS-arm64\.pkg$ && -z $extra ]] || die "安装清单格式不正确。"
version=${BASH_REMATCH[1]}
driver=BlackHole2ch-0.7.1.pkg
driverHash=57b540f27a3e29c37e310e01bee0fdfab76733087e47f997ef9dccf851400dcf
if [[ -e /Library/Audio/Plug-Ins/HAL/BlackHole2ch.driver ]]; then mic=no; fi
if [[ $mode == verify ]]; then
  dir=$PWD/Distribution/Public
else
  mkdir -p "$HOME/Downloads"
  dir=$(mktemp -d "$HOME/Downloads/AI-Remote-$version.XXXXXXXX")
fi
fetch() {
  local name="$1" url="$2" expected="$3"
  if [[ $mode != verify ]]; then
    curl --proto '=https' --proto-redir '=https' -fLsS --retry 2 --max-time 180 "$url" -o "$dir/$name.part"
    mv "$dir/$name.part" "$dir/$name"
  fi
  (cd "$dir" && echo "$expected  $name" | shasum -a 256 -c -) || die "校验失败，已停止安装。"
}
fetch "$package" "https://github.com/$repo/releases/download/v$version/$package" "$hash"
if [[ $mic == yes ]]; then
  fetch "$driver" "https://existential.audio/downloads/$driver" "$driverHash"
  pkgutil --check-signature "$dir/$driver" | grep -Fq 'Existential Audio Inc. (Q5C99V536K)' || die "驱动签名不匹配。"
fi
echo "安装文件在 $dir"
[[ $mode == install ]] || exit 0
echo "AI Remote 为本地签名测试版，安装包未签名且未经 Apple 公证。请查看系统提示，自行确认安装。"
echo "若系统或公司策略阻止安装，请停止，不要关闭安全设置。"
if [[ $mic == yes ]]; then
  echo "安装应用后，请在该目录打开 $driver 安装微信语音所需的虚拟麦克风。首次装驱动后请自行安排重启。"
  open -R "$dir/$driver"
fi
open "$dir/$package"
