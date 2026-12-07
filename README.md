<p align="center">
  <strong>繁體中文</strong> ・ <a href="README.en.md">English</a>
</p>

<p align="center">
  <img src="docs/images/icon.png" width="128" alt="Tote 圖示">
</p>

<h1 align="center">Tote・檔案暫存框</h1>

<p align="center">
  <strong>搖一搖，快速整理你的資料，還能順手壓縮、轉檔、去背</strong><br>
  macOS 26 以上・<a href="https://lumakes.com/apps/tote/">介紹頁</a>
</p>

<p align="center">
  <img src="docs/images/hero.png" alt="Finder 視窗旁邊的 Tote 暫存框，放了三張照片，下面有轉格式、壓縮、放大、去背等動作">
</p>

Tote 是一個住在 macOS 選單列的小工具。拖曳檔案的時候左右搖幾下滑鼠，游標下方就會出現一個「暫存框」，先把檔案丟進去，切換視窗、找好目的地之後再拖出來。框裡的檔案也可以直接處理：壓縮、轉格式、去背、辨識文字、合併 PDF、用 AirDrop 傳出去，或上傳到雲端拿連結。

> Tote 是開源軟體，採用 [GPL-3.0](LICENSE) 授權。介面目前只有繁體中文。
>
> 因為要偵測全域拖曳、讀寫任意位置的檔案、呼叫外部工具，Tote 沒有使用 App 沙盒，所以不會上架 Mac App Store，會透過 GitHub Releases 發布。

---

## 目錄

- [它解決什麼問題](#它解決什麼問題)
- [暫存框怎麼用](#暫存框怎麼用)
- [內建動作](#內建動作)
- [第三方工具整合](#第三方工具整合)
- [上傳到雲端（R2／S3）](#上傳到雲端r2s3)
- [自訂腳本](#自訂腳本)
- [設定](#設定)
- [安裝與建置](#安裝與建置)
- [發布新版本](#發布新版本)
- [專案結構](#專案結構)
- [授權與致謝](#授權與致謝)

---

## 它解決什麼問題

在 Mac 上搬檔案，常常卡在「拿起來了，卻還沒地方放」：

- 從 Finder 拖一張圖要上傳到網頁，結果瀏覽器分頁被擋住
- 要從好幾個資料夾收集檔案，再一次拖進信件或聊天視窗
- 從瀏覽器拖下來的圖片只想暫放一下，順手壓縮或轉格式後再用

Tote 讓你把檔案先「放進袋子」，需要的時候再拿出來，中途還能順便處理。

## 暫存框怎麼用

<p align="center">
  <img src="docs/images/shake-demo.gif" width="800" alt="從 Finder 拖出三張照片，搖一搖叫出暫存框，再把照片放進去">
</p>

| 操作 | 效果 |
| --- | --- |
| **拖著檔案搖一搖** | 游標正下方跳出暫存框，直接放進去。如果拉開後沒放東西就放開（或按 Esc），空框會自動收掉 |
| **從選單列「新增暫存框」** | 不用搖，直接開一個空框 |
| **把框裡的檔案拖出去** | 拖到 Finder、瀏覽器上傳欄、聊天軟體……任何收檔案的地方都可以 |
| **框與框之間拖曳** | 在不同暫存框之間搬移檔案 |
| **拖著框上方的名牌** | 移動整個暫存框 |
| **點一下／⌘ 點／Shift 點** | 選取／加選／連續選取一個範圍，動作只套用在選取的檔案上（沒選就是全部）。從選取的檔案開始拖，會一起拖出去 |
| **空白鍵** | 和 Finder 一樣用快速查看預覽，方向鍵切換，再按一次空白鍵關閉 |
| **把檔案拖到動作圖塊上** | 放進框裡後馬上執行該動作 |
| **選單列「最近關閉」** | 重新打開剛關掉的暫存框（重開 App 也還找得到） |

什麼都能丟進去：

- **一般檔案與資料夾**：直接放入原檔，不會複製
- **瀏覽器拖來的圖片**：自動下載成真正的檔案（支援 `data:` 網址）
- **網頁連結**：存成 `.webloc` 捷徑
- **剪貼簿裡的圖片資料**：存成 PNG

有個小細節：用其他 App（例如 Shottr、預覽程式）修改框裡的檔案後，縮圖會自動更新。

## 內建動作

暫存框展開後，底部有一排「圖示＋名稱」的動作圖塊，只會列出適用於目前選取檔案的動作。放不下的收在「更多」，傳送類固定在最後的「傳送」。執行時框上會顯示進度，隨時可以取消。**除了「編輯圖片」以外，每個動作都會另外產生新檔案，不會改到原檔。**

| 動作 | 說明 | 需要什麼 |
| --- | --- | --- |
| 🗜️ **壓縮圖片** | 和 Squoosh 同一套壓縮工具：JPEG 用 MozJPEG、PNG 用 pngquant＋OxiPNG，也能輸出 WebP、AVIF。可以縮小尺寸，並移除位置、相機等中繼資料 | 系統內建即可，裝了[命令列工具](#命令列工具壓縮用)效果更好 |
| 🔁 **轉換格式** | JPEG、PNG、WebP、AVIF、HEIC、TIFF 互轉（以這台 Mac 實際寫得出的格式為準） | macOS 內建 |
| ✂️ **去背** | 用 macOS 的主體辨識去掉背景，輸出透明 PNG | macOS 內建 |
| 🔤 **辨識文字** | 讀出圖片裡的文字（OCR），複製到剪貼簿或存成文字檔，全部在本機跑 | macOS 內建 |
| 📄 **合併成 PDF** | 依框裡的順序把 PDF 和圖片合併成一份，一張圖片一頁 | macOS 內建 |
| 🖼️ **PDF 轉圖片** | 把 PDF 的每一頁輸出成一張圖片 | macOS 內建 |
| 🌐 **BentoPDF** | 在瀏覽器打開 [BentoPDF](https://www.bentopdf.com/zh-TW) 的工具頁（合併、壓縮、分割、編輯…），並選取這些檔案，一次拖進網頁 | 瀏覽器 |
| 🗜️ **壓縮成 ZIP** | 把選取的檔案和資料夾壓成一個 ZIP（不含 `__MACOSX` 這類 macOS 專屬檔案，Windows 解開很乾淨） | macOS 內建 |
| 🔍 **放大圖片** | 用 AI 模型放大圖片，可以挑選模型 | [Upscayl](https://upscayl.org) |
| ✏️ **編輯圖片** | 用你裝好的圖片編輯器打開，遇到它開不了的格式會先轉成 PNG 副本 | 任何圖片編輯器 |
| 📤 **傳送檔案** | AirDrop、Blip、LocalSend、macOS 分享選單，或上傳到雲端 | 依傳送方式而定 |

在設定裡可以把每個動作開開關關、拖曳調整順序，也能替有選項的動作設定預設值（例如「傳送」預設用 AirDrop，就不會每次都問）。

## 第三方工具整合

Tote 本身維持輕量，比較重的事情交給你已經在用、或值得一裝的工具。設定裡的 **「外部工具」** 頁會列出每個工具裝了沒、版本，以及一鍵複製的 `brew install` 指令。缺少必要工具的動作在動作列會變淡，點下去會帶你到安裝說明。

### App

| | 工具 | Tote 拿它做什麼 | 安裝 |
| --- | --- | --- | --- |
| <img src="docs/images/tools/upscayl.png" width="40" alt="Upscayl"> | [**Upscayl**](https://upscayl.org) | 呼叫 App 內附的 `upscayl-bin` 和模型來放大圖片，模型跟著 Upscayl 更新。**「放大圖片」一定要裝** | `brew install --cask upscayl` |
| <img src="docs/images/tools/blip.png" width="40" alt="Blip"> | [**Blip**](https://blip.net) | 把檔案傳到你的其他裝置，不限距離 | `brew install --cask blip` |
| <img src="docs/images/tools/localsend.png" width="40" alt="LocalSend"> | [**LocalSend**](https://localsend.org) | 透過區域網路傳到任何平台的裝置（Windows、Android、Linux…） | `brew install --cask localsend` |
| | **AirDrop** | macOS 內建，不用另外裝 | — |

> Blip、LocalSend 是透過它們的「分享延伸功能」傳送，需要在 **系統設定 → 一般 → 登入項目與延伸功能 → 分享** 裡開啟。LocalSend 沒開的話，Tote 會改成直接用 LocalSend 打開檔案。

### 圖片編輯器（「編輯圖片」）

Tote 不寫死清單，而是問 macOS 有哪些 App 登記自己能「編輯」圖片，所以之後裝了新的編輯器會自動出現。以下這幾個會排在前面：

- Adobe Photoshop
- Affinity（新版與 Affinity Photo 1／2）
- Pixelmator Pro、Photomator
- [Shottr](https://shottr.cc)
- 預覽程式

### 命令列工具（壓縮用）

都不是必要的。沒裝的話，「壓縮圖片」會改用 macOS 內建的 ImageIO，只是檔案會大一些；唯一的例外是 WebP，因為系統寫不出 WebP，沒裝 `cwebp` 就不能輸出。

| 工具 | 用途 | Homebrew 套件 |
| --- | --- | --- |
| [MozJPEG](https://github.com/mozilla/mozjpeg) | 壓縮 JPEG，同畫質下檔案比系統內建的小很多 | `mozjpeg` |
| [OxiPNG](https://github.com/shssoichiro/oxipng) | 無損壓縮 PNG | `oxipng` |
| [pngquant](https://pngquant.org) | 減少 PNG 的顏色數，大幅縮小檔案 | `pngquant` |
| [cwebp](https://developers.google.com/speed/webp) | 輸出 WebP | `webp` |
| [avifenc](https://github.com/AOMediaCodec/libavif) | 輸出更小的 AVIF | `libavif` |

一次裝齊：

```sh
brew install mozjpeg oxipng pngquant webp libavif
brew install --cask upscayl blip localsend
```

### macOS 分享選單

「傳送」裡的 **「其他…」** 會打開系統的分享選單，所以訊息、郵件、備忘錄，以及任何有提供分享延伸功能的 App 都能直接用。

## 上傳到雲端（R2／S3）

在設定的「雲端上傳」頁新增一組或多組儲存空間，每一組都會變成「傳送」裡的「上傳到〇〇」。

**支援的服務**
- Cloudflare R2
- Amazon S3
- 其他相容 S3 的服務（MinIO 等），支援路徑式與虛擬主機式網址

**連結類型**
- **公開網址**：儲存桶綁了自己的網域或開了公開存取，連結永久有效
- **臨時連結**：儲存桶不公開也能分享，有效時間可以設 1 小時到 7 天

**上傳方式**
- 分別上傳，每個檔案一個連結
- 全部壓成一個 ZIP，只給一個連結（用系統的 `ditto` 壓縮，中文檔名不會亂碼）

**連結格式**（上傳完會自動複製）

| 格式 | 適合貼到 |
| --- | --- |
| 一行一個連結 | 聊天訊息 |
| 檔名＋連結 | 信件 |
| Markdown | Notion、GitHub |
| 表格 | Google 試算表、Numbers、Excel（會自動分成三欄） |
| CSV 檔 | 直接放回暫存框 |

一些貼心的設計：
- 密鑰存在 **macOS 鑰匙圈**，不會寫進設定檔
- 從 Cloudflare 後台複製「S3 API」網址整串貼上，結尾的儲存桶名稱會自動拆到「儲存桶」欄位；複製時帶到的空白、換行也會自動清掉
- 「測試連線」按鈕下方會列出還有哪些欄位沒填
- 檔案路徑會加上隨機代碼，同名檔案不會互相覆蓋，別人也猜不到其他檔案的網址
- 目前單一檔案上限是 100 MB

## 自訂腳本

把任何腳本放進這個資料夾，它就會變成暫存框裡的一個動作，不用重開 App：

```
~/Library/Application Support/Tote/Scripts/
```

在腳本開頭用註解描述它（每一行都可以省略）：

| 標頭 | 意思 | 沒寫的話 |
| --- | --- | --- |
| `@tote.name` | 動作名稱 | 用檔名 |
| `@tote.summary` | 一句話說明 | 「自訂腳本：檔名」 |
| `@tote.icon` | [SF Symbol](https://developer.apple.com/sf-symbols/) 名稱 | `terminal` |
| `@tote.types` | 接受的檔案類型，UTType 或副檔名，用逗號分隔 | 任何檔案 |
| `@tote.share` | 有這行就歸到「傳送」那一組 | 歸在一般動作 |

```zsh
#!/bin/zsh
# @tote.name    上傳到圖床
# @tote.summary 把圖片上傳到圖床，連結複製到剪貼簿
# @tote.icon    icloud.and.arrow.up
# @tote.types   public.image, pdf
# @tote.share

for f in "$@"; do
  # 處理 "$f"……
  echo "50%"
done
```

> 標頭後面可以加行尾註解，例如 `# @tote.icon terminal  # SF Symbol 名稱`：前面有空白的 `#` 之後都會忽略。只有前 30 行的標頭會被讀取。

執行時的規則：

- 選取的檔案路徑會當成參數傳進去（`"$@"`）
- 寫進 `$TOTE_OUTPUT_DIR` 的檔案會放回暫存框
- 沒有產生檔案的話，輸出的最後一行會顯示在暫存框上
- 印出 `42%` 這種行會更新進度條
- 結束碼不是 0 就視為失敗
- 有執行權限就照 shebang 執行，沒有就交給 `zsh`

這樣一來，ImageMagick、ffmpeg、rclone、自家 API……只要寫得成腳本，都能接進 Tote。

## 設定

從選單列的手提袋圖示打開「設定…」：

- **通用**
  - 登入時自動啟動
  - 暫存框背景：標準（淡灰霧面）或霧面（字最清楚）
  - 搖晃：可以整個關掉，靈敏度分三段，靈敏（小幅搖 2 下）、標準（搖 3 下）、不易觸發（大幅搖 4 下）
  - 自動清理：從瀏覽器、剪貼簿收進來的暫存檔要保留幾天（也可以永不清理）；還在框裡或「最近關閉」裡用到的檔案不會被刪
  - 更新：目前版本、檢查更新、自動檢查更新（預設每天一次，有新版會在背景下載，結束 Tote 時安裝）。選單列也有「檢查更新…」
- **動作**：開關、拖曳排序；每個動作在側邊欄也有自己的設定頁
- **外部工具**：檢查第三方工具有沒有裝好，附上安裝指令
- **雲端上傳**：管理 R2／S3 設定

## 安裝與建置

正式版會放在 [GitHub Releases](https://github.com/lumakes-apps/Tote/releases)。在那之前，請照下面的步驟從原始碼建置。

**需求**
- macOS 26 以上
- Xcode（Swift 6）
- [XcodeGen](https://github.com/yonaskolb/XcodeGen)：`brew install xcodegen`

**安裝到 /Applications**

```sh
./scripts/install.sh
```

這個腳本會產生 Xcode 專案、建置 Release 版、裝到 `/Applications/Tote.app` 並重新啟動。之所以要裝到 `/Applications`，是因為「登入時自動啟動」會記住 App 的位置，留在 build 資料夾的話，重新建置後就會失效。

**開發**

```sh
xcodegen generate
open Tote.xcodeproj
```

**測試**

```sh
xcodebuild test -project Tote.xcodeproj -scheme Tote -destination 'platform=macOS'
```

雲端上傳的整合測試預設會跳過，要接一台 S3 相容伺服器（例如本機的 MinIO）才會跑：

```sh
TEST_RUNNER_TOTE_S3_ENDPOINT=http://127.0.0.1:9123 TEST_RUNNER_TOTE_S3_BUCKET=tote-test \
TEST_RUNNER_TOTE_S3_KEY=ak TEST_RUNNER_TOTE_S3_SECRET=secret \
xcodebuild test -project Tote.xcodeproj -scheme Tote -destination 'platform=macOS'
```

## 發布新版本

Tote 用 [Sparkle](https://sparkle-project.org) 自動更新：App 每天讀一次 `https://lumakes.com/apps/tote/appcast.xml`（轉到 repo 根目錄的 [`appcast.xml`](appcast.xml)），有新版就從 GitHub Releases 下載 DMG。appcast 和 DMG 都用 EdDSA 私鑰簽章，App 只接受公鑰（`project.yml` 的 `SUPublicEDKey`）驗證得過的更新。

1. 改 `project.yml` 的 `CFBundleShortVersionString`，在 `docs/release-notes/<版本>.md` 寫更新說明，commit
2. `./scripts/release.sh`：建置通用版、打包 `dist/Tote-<版本>.dmg`、產生簽好章的 `appcast.xml`
3. `./scripts/publish.sh`：建立標籤、上傳到 GitHub Releases（預設是 Pre-release，加 `--latest` 是正式版），最後才推送 `appcast.xml`

組建編號（`CFBundleVersion`）會自動用 commit 數，每次發布都會變大。

> **私鑰只存在發布者的鑰匙圈裡**，弄丟就沒辦法再發更新給已安裝的使用者。請用 Sparkle 的 `generate_keys -x 備份檔` 匯出並妥善保存；換電腦時用 `generate_keys -f 備份檔` 匯入。工具在 `build/SourcePackages/artifacts/sparkle/Sparkle/bin/`（建置過一次就會出現）。

## 專案結構

```
Tote/
├── App/        選單列圖示、App 進入點、品牌色
├── Shake/      偵測「拖曳中搖晃」的手勢
├── Shelf/      暫存框：視窗、檔案收納、快速查看、最近關閉、暫存檔清理
├── Actions/    動作（插件）架構、外部工具偵測、自訂腳本
│   └── Builtin/  內建動作：壓縮、轉檔、去背、OCR、PDF、放大、編輯、傳送
├── Cloud/      S3 簽章、上傳、雲端設定
└── Settings/   設定視窗各頁
ToteTests/      單元測試與雲端整合測試
scripts/        安裝（install.sh）、打包（release.sh）、發布（publish.sh）
docs/images/    README 用的圖示、截圖、示範動畫
docs/release-notes/  每一版的更新說明（GitHub Release 與 App 內更新視窗共用）
appcast.xml     Sparkle 的更新資訊，由 release.sh 產生
```

## 授權與致謝

Tote 以 [GNU General Public License v3.0](LICENSE) 授權釋出：你可以自由使用、修改和散布，但散布修改後的版本時，也必須以 GPL-3.0 公開原始碼。

- 第三方 App 圖示版權屬於各自的開發者
- 介面圖示使用 [Phosphor Icons](https://phosphoricons.com)，授權條款見 [`Licenses/Phosphor-LICENSE.txt`](Licenses/Phosphor-LICENSE.txt)
- 自動更新使用 [Sparkle](https://sparkle-project.org)（MIT 授權）
- 壓縮的做法參考了 Google 的 [Squoosh](https://squoosh.app)
