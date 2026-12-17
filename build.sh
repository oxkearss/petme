#!/bin/bash
set -euo pipefail
umask 077
fail() { printf '%s\n' "$1" >&2; exit 1; }
[[ $(uname -s) == Darwin ]] || fail '当前仅支持 macOS，请在 Mac 本机运行。'
if ! xcode-select -p >/dev/null 2>&1 || ! xcrun --find swiftc >/dev/null 2>&1 ||
   ! xcrun --sdk macosx --show-sdk-path >/dev/null 2>&1 || ! swiftc --version >/dev/null 2>&1; then
  fail 'Swift 或 macOS SDK 不可用。请先征得用户同意，再通过 App Store 安装或打开 Xcode 完成首次设置。'
fi
if [[ $# == 1 && $1 == --check ]]; then
  echo 'Mac、Swift 和 macOS SDK 检查通过。构建测试还需要登录图形桌面。'
  exit 0
fi
launch=no
if [[ ${1:-} == --launch ]]; then launch=yes; shift; fi
(( $# >= 1 && $# <= 3 )) || fail '需要 1–2 张 4×4 透明动作图（可选第 3 张 2×2 亲亲互动图）。用法 bash build.sh [--launch] main.png [partner.png] [kiss.png]'
for sheet in "$@"; do
  [[ -f "$sheet" && -r "$sheet" && -s "$sheet" ]] || fail "动作图不存在、为空或不可读：$sheet"
done
dest=$(mktemp -d "$PWD/PetMe-build.XXXXXXXX")
app="$dest/PetMe.app"
bin="$app/Contents/MacOS/PetMe"
mkdir -p "$app/Contents/"{MacOS,Resources}
cat > "$app/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>PetMe</string>
<key>CFBundleIdentifier</key><string>local.kears.petme</string>
<key>CFBundleName</key><string>PetMe</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>LSUIElement</key><true/>
</dict></plist>
PLIST
swiftc "$(dirname "$0")/main.swift" -o "$bin"
"$bin" --normalize "$1" "$app/Contents/Resources/pet0.png"
if (( $# >= 2 )); then
  "$bin" --normalize "$2" "$app/Contents/Resources/pet1.png"
fi
if (( $# == 3 )); then
  cp "$3" "$app/Contents/Resources/kiss.png"
fi
codesign --force --sign - "$app"
"$bin" --test
codesign --verify --strict "$app"
echo "$app"
if [[ $launch == yes ]]; then
  /usr/bin/open -n "$app" || fail '构建已完成，启动失败。请在访达中打开上方应用并查看系统提示。'
  echo '已请求启动。请检查菜单栏「◉ 伴」，退出请点「退出桌宠」。'
fi
