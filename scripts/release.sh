#!/bin/zsh
# 建置要發布的版本：通用版（Apple Silicon + Intel）的 Tote.app，打包成 DMG 放在 dist/。
#
#   ./scripts/release.sh
#
# 產出 dist/Tote-<版本>.dmg 和 SHA-256。版本號取自 project.yml 的 CFBundleShortVersionString。
# 目前沒有 Developer ID 憑證，App 是 ad-hoc 簽章、沒有公證：下載的人第一次打開要到
# 「系統設定 → 隱私權與安全性」按「仍要打開」。
set -euo pipefail
cd "$(dirname "$0")/.."

if [[ -n "$(git status --porcelain)" ]]; then
  echo "還有沒 commit 的修改，先 commit 再打包，發布的檔案才對得上原始碼。" >&2
  exit 1
fi

xcodegen generate --quiet

# 用獨立的建置資料夾，不和 install.sh 的 build/ 共用，每次從乾淨的狀態建置
rm -rf build-release
xcodebuild -project Tote.xcodeproj -scheme Tote -configuration Release \
  -destination 'generic/platform=macOS' -derivedDataPath build-release \
  ONLY_ACTIVE_ARCH=NO build -quiet

app=build-release/Build/Products/Release/Tote.app
version=$(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' "$app/Contents/Info.plist")
echo "Tote $version：$(lipo -archs "$app/Contents/MacOS/Tote")"
codesign --verify --deep --strict "$app"

# DMG：打開後看到 Tote.app 和「應用程式」捷徑，拖過去就裝好
mkdir -p dist
staging=$(mktemp -d)
ditto "$app" "$staging/Tote.app"
ln -s /Applications "$staging/Applications"
dmg="dist/Tote-$version.dmg"
rm -f "$dmg"
hdiutil create -volname "Tote $version" -srcfolder "$staging" -fs HFS+ -format UDZO -quiet "$dmg"
rm -rf "$staging"

shasum -a 256 "$dmg" | tee "$dmg.sha256"
echo "完成：$dmg"
