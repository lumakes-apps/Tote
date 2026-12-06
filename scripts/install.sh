#!/bin/zsh
# 建置 Release 版並安裝到 /Applications，然後重新啟動 Tote。
#
# 為什麼要裝到 /Applications：
# - 登入時自動啟動會記住 App 的位置，build 資料夾重新建置後會失效
# - 選單列管理工具（例如 Dimble）會把 build 資料夾裡的 App 當成開發版另外處理，圖示可能一直被藏起來
set -euo pipefail
cd "$(dirname "$0")/.."

xcodegen generate --quiet
xcodebuild -project Tote.xcodeproj -scheme Tote -configuration Release \
  -destination 'platform=macOS' -derivedDataPath build build -quiet

pkill -x Tote 2>/dev/null && sleep 1 || true
ditto build/Build/Products/Release/Tote.app /Applications/Tote.app
open /Applications/Tote.app
echo "已安裝並啟動 /Applications/Tote.app"
