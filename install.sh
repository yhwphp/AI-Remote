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
https() {
  curl --proto '=https' --proto-redir '=https' -fLsS --connect-timeout 15 "$@"
}
# Some connections stall on the release redirect. Retry the same GitHub
# asset in small ranges, still requiring the original pinned checksum.
fetch_ranges() {
  local api="https://api.github.com/repos/$repo/releases" meta="$dir/release.json"
  local i id size start end pid part failed=0
  local pids=() parts=()
  https --max-time 30 "$api/tags/v$version" -o "$meta" || return 1
  for ((i=0; i<32; i++)); do
    [[ "$(plutil -extract "assets.$i.name" raw "$meta" 2>/dev/null)" == "$package" ]] && break
  done
  (( i < 32 )) || return 1
  id=$(plutil -extract "assets.$i.id" raw "$meta") || return 1
  size=$(plutil -extract "assets.$i.size" raw "$meta") || return 1
  [[ $id =~ ^[0-9]+$ && $size =~ ^[1-9][0-9]{0,6}$ ]] || return 1
  ((size <= 3000000)) || return 1
  for ((start=0; start<size; start+=300000)); do
    end=$((start+299999))
    if (( end >= size )); then end=$((size-1)); fi
    part="$dir/range-$start"
    parts+=("$part")
    https -H 'Accept: application/octet-stream' --max-time 90 --retry 1 \
      --range "$start-$end" "$api/assets/$id" -o "$part" &
    pids+=("$!")
  done
  for pid in "${pids[@]}"; do wait "$pid" || failed=1; done
  ((failed == 0)) || return 1
  cat "${parts[@]}" > "$dir/$package.part" || return 1
  rm -f "$meta" "${parts[@]}"
}
fetch() {
  local name="$1" url="$2" expected="$3" file="$1"
  if [[ $mode != verify ]]; then
    file="$name.part"
    if ! https --speed-limit 512 --speed-time 25 --max-time 150 "$url" -o "$dir/$file"; then
      [[ $name == "$package" ]] || die "驱动下载失败，已停止。"
      echo "正在从同一 GitHub 发布页分段重试…"
      fetch_ranges || die "无法完成下载，已停止安装。"
    fi
  fi
  (cd "$dir" && echo "$expected  $file" | shasum -a 256 -c -) || die "校验失败，已停止安装。"
  if [[ $mode != verify ]]; then mv "$dir/$file" "$dir/$name"; fi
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
