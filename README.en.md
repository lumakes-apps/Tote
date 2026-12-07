<p align="center">
  <a href="README.md">繁體中文</a> ・ <strong>English</strong>
</p>

<p align="center">
  <img src="docs/images/icon.png" width="128" alt="Tote icon">
</p>

<h1 align="center">Tote · File Shelf</h1>

<p align="center">
  <strong>Shake to sort your files faster, with quick compress, convert, and background removal</strong><br>
  macOS 26 or later · <a href="https://lumakes.com/en/apps/tote/">Product page</a>
</p>

<p align="center">
  <img src="docs/images/hero.png" alt="A Tote shelf next to a Finder window, holding three photos, with Convert, Compress, Upscale, and Remove Background actions below">
</p>

Tote lives in your macOS menu bar. While dragging files, give the mouse a quick shake and a **shelf** pops up right under the cursor. Drop your files in, switch windows, find where they belong, then drag them back out. You can also process files right on the shelf: compress, convert, remove backgrounds, recognize text, merge PDFs, AirDrop them, or upload them to the cloud and get a link.

> Tote is open source under the [GPL-3.0](LICENSE) license. **The app's interface is currently in Traditional Chinese only**; this README lists the original Chinese labels next to their English names so you can find them in the app.
>
> Tote needs to watch drags system-wide, read and write files anywhere, and run external tools, so it doesn't use the App Sandbox. That means it won't be on the Mac App Store; releases will be published on GitHub Releases.

---

## Contents

- [Why Tote](#why-tote)
- [Using the shelf](#using-the-shelf)
- [Built-in actions](#built-in-actions)
- [Third-party integrations](#third-party-integrations)
- [Cloud upload (R2 / S3)](#cloud-upload-r2--s3)
- [Custom scripts](#custom-scripts)
- [Settings](#settings)
- [Building and installing](#building-and-installing)
- [Publishing a release](#publishing-a-release)
- [Project structure](#project-structure)
- [License and credits](#license-and-credits)

---

## Why Tote

Moving files around on a Mac often stalls at "I've picked it up, but there's nowhere to put it yet":

- You drag an image from Finder to upload it, but the browser tab is buried behind other windows
- You need to gather files from several folders, then drop them into an email or chat all at once
- You dragged an image out of a browser and just want to park it, maybe compress or convert it first

Tote gives your files a bag to sit in until you need them, and lets you tidy them up along the way.

## Using the shelf

<p align="center">
  <img src="docs/images/shake-demo.gif" width="800" alt="Dragging three photos out of Finder, shaking to summon a shelf, and dropping the photos in">
</p>

| Gesture | What happens |
| --- | --- |
| **Shake while dragging** | A shelf appears right under the cursor; drop your files in. If you release without dropping anything (or press Esc), the empty shelf closes itself |
| **Menu bar → New Shelf (新增暫存框)** | Opens an empty shelf without shaking |
| **Drag files out of the shelf** | Into Finder, a browser upload field, a chat app — anywhere that accepts files |
| **Drag between shelves** | Moves files from one shelf to another |
| **Drag the name tag on top** | Moves the whole shelf |
| **Click / ⌘-click / Shift-click** | Selects, adds to, or selects a range of files; actions apply to the selection (or to everything when nothing is selected). Dragging a selected file drags the whole selection |
| **Space** | Quick Look, just like Finder. Arrow keys to switch, Space again to close |
| **Drop files onto an action tile** | Adds them to the shelf and runs that action immediately |
| **Menu bar → Recently Closed (最近關閉)** | Reopens a shelf you just closed, even after restarting the app |

What you can drop in:

- **Files and folders**: the originals are referenced, not copied
- **Images dragged from a browser**: downloaded into real files (including `data:` URLs)
- **Web links**: saved as `.webloc` shortcuts
- **Image data on the clipboard**: saved as PNG

A small touch: if another app (Shottr, Preview…) edits a file on the shelf, its thumbnail updates automatically.

## Built-in actions

An expanded shelf shows a row of action tiles (icon + name) at the bottom, listing only the actions that apply to the current selection. Overflow goes into **More (更多)**, and sharing actions always sit in **Send (傳送)** at the end. Progress shows on the shelf and every action can be cancelled. **Every action except Edit Image creates new files and leaves the originals untouched.**

| Action | What it does | Requires |
| --- | --- | --- |
| 🗜️ **Compress Image (壓縮圖片)** | Uses the same encoders as Squoosh: MozJPEG for JPEG, pngquant + OxiPNG for PNG, plus WebP and AVIF output. Can resize, and strips location and camera metadata | Works out of the box; better with the [command-line tools](#command-line-tools-for-compression) |
| 🔁 **Convert Format (轉換格式)** | Converts between JPEG, PNG, WebP, AVIF, HEIC, and TIFF (limited to formats this Mac can write) | Built into macOS |
| ✂️ **Remove Background (去背)** | Uses macOS subject detection to cut out the background, saving a transparent PNG | Built into macOS |
| 🔤 **Recognize Text (辨識文字)** | OCR — copies the text in an image to the clipboard or saves it as a text file. Runs entirely on-device | Built into macOS |
| 📄 **Merge into PDF (合併成 PDF)** | Combines PDFs and images into one PDF in shelf order, one image per page | Built into macOS |
| 🖼️ **PDF to Images (PDF 轉圖片)** | Saves every page of a PDF as an image | Built into macOS |
| 🌐 **BentoPDF** | Opens a [BentoPDF](https://www.bentopdf.com/zh-TW) tool page (merge, compress, split, edit…) in your browser and selects the files so you can drag them all in at once | Web browser |
| 🗜️ **Compress to ZIP (壓縮成 ZIP)** | Packs the selected files and folders into one ZIP, without macOS-only extras like `__MACOSX`, so it unpacks cleanly on Windows | Built into macOS |
| 🔍 **Upscale Image (放大圖片)** | Upscales images with AI models; you can choose the model | [Upscayl](https://upscayl.org) |
| ✏️ **Edit Image (編輯圖片)** | Opens images in an editor you have installed; formats the editor can't open are converted to a PNG copy first | Any image editor |
| 📤 **Send Files (傳送檔案)** | AirDrop, Blip, LocalSend, the macOS share menu, or upload to the cloud | Depends on the method |

In Settings you can turn each action on or off, reorder them by dragging, and set defaults for actions with options (for example, make Send always use AirDrop so it doesn't ask every time).

## Third-party integrations

Tote stays lightweight by handing the heavy lifting to tools you already use or that are worth installing. The **External Tools (外部工具)** page in Settings shows whether each tool is installed, its version, and a `brew install` command you can copy in one click. Actions missing a required tool appear dimmed on the shelf; clicking one takes you to the install instructions.

### Apps

| | Tool | What Tote uses it for | Install |
| --- | --- | --- | --- |
| <img src="docs/images/tools/upscayl.png" width="40" alt="Upscayl"> | [**Upscayl**](https://upscayl.org) | Runs the bundled `upscayl-bin` and models to upscale images, so models update along with Upscayl. **Required for Upscale Image** | `brew install --cask upscayl` |
| <img src="docs/images/tools/blip.png" width="40" alt="Blip"> | [**Blip**](https://blip.net) | Sends files to your other devices, at any distance | `brew install --cask blip` |
| <img src="docs/images/tools/localsend.png" width="40" alt="LocalSend"> | [**LocalSend**](https://localsend.org) | Sends files over your local network to devices on any platform (Windows, Android, Linux…) | `brew install --cask localsend` |
| | **AirDrop** | Built into macOS | — |

> Blip and LocalSend are reached through their share extensions, which must be enabled in **System Settings → General → Login Items & Extensions → Sharing**. If LocalSend's extension is off, Tote falls back to opening the files with LocalSend directly.

### Image editors (Edit Image)

Tote doesn't hard-code a list. It asks macOS which apps register themselves as image editors, so any editor you install later shows up automatically. These are listed first:

- Adobe Photoshop
- Affinity (the new Affinity and Affinity Photo 1 / 2)
- Pixelmator Pro, Photomator
- [Shottr](https://shottr.cc)
- Preview

### Command-line tools (for compression)

All optional. Without them, Compress Image falls back to macOS's built-in ImageIO, which produces somewhat larger files. The one exception is WebP: macOS can't write WebP, so WebP output needs `cwebp`.

| Tool | Purpose | Homebrew package |
| --- | --- | --- |
| [MozJPEG](https://github.com/mozilla/mozjpeg) | Compresses JPEG much smaller than the built-in encoder at the same quality | `mozjpeg` |
| [OxiPNG](https://github.com/shssoichiro/oxipng) | Lossless PNG optimization | `oxipng` |
| [pngquant](https://pngquant.org) | Reduces PNG colors for much smaller files | `pngquant` |
| [cwebp](https://developers.google.com/speed/webp) | WebP output | `webp` |
| [avifenc](https://github.com/AOMediaCodec/libavif) | Smaller AVIF output | `libavif` |

Install everything at once:

```sh
brew install mozjpeg oxipng pngquant webp libavif
brew install --cask upscayl blip localsend
```

### macOS share menu

**Other… (其他…)** under Send opens the system share menu, so Messages, Mail, Notes, and any app with a share extension work out of the box.

## Cloud upload (R2 / S3)

Add one or more storage profiles on the **Cloud Upload (雲端上傳)** page in Settings. Each profile becomes an "Upload to …" option under Send.

**Supported services**
- Cloudflare R2
- Amazon S3
- Other S3-compatible services (MinIO, etc.), with both path-style and virtual-hosted-style URLs

**Link types**
- **Public URL**: for buckets with a custom domain or public access; links never expire
- **Temporary link** (presigned): share from a private bucket; valid from 1 hour up to 7 days

**Upload modes**
- Upload separately, one link per file
- Zip everything into one archive with a single link (compressed with the system's `ditto`, so non-ASCII filenames survive intact)

**Link formats** (copied automatically when the upload finishes)

| Format | Good for |
| --- | --- |
| One link per line | Chat messages |
| Filename + link | Email |
| Markdown | Notion, GitHub |
| Table | Google Sheets, Numbers, Excel (splits into three columns) |
| CSV file | Dropped back onto the shelf |

Thoughtful details:
- Secrets are stored in the **macOS Keychain**, never in the settings file
- Paste Cloudflare's full "S3 API" URL and the trailing bucket name is split into the Bucket field automatically; stray spaces and line breaks from copying are cleaned up too
- Under **Test Connection**, Tote lists any fields that are still missing
- Object paths get a random code, so same-named files never overwrite each other and nobody can guess the URLs of your other files
- Single files are currently limited to 100 MB

## Custom scripts

Put any script in this folder and it becomes an action on the shelf — no restart needed:

```
~/Library/Application Support/Tote/Scripts/
```

Describe it with comments at the top (every line is optional):

| Header | Meaning | Default |
| --- | --- | --- |
| `@tote.name` | Action name | The file name |
| `@tote.summary` | One-line description | "Custom script: file name" |
| `@tote.icon` | [SF Symbol](https://developer.apple.com/sf-symbols/) name | `terminal` |
| `@tote.types` | Accepted file types: UTTypes or file extensions, comma-separated | Any file |
| `@tote.share` | If present, the action goes into the Send group | Regular action |

```zsh
#!/bin/zsh
# @tote.name    Upload to image host
# @tote.summary Uploads images and copies the links to the clipboard
# @tote.icon    icloud.and.arrow.up
# @tote.types   public.image, pdf
# @tote.share

for f in "$@"; do
  # process "$f"…
  echo "50%"
done
```

> Headers can have trailing comments, e.g. `# @tote.icon terminal  # SF Symbol name`: anything after a `#` preceded by whitespace is ignored. Only headers in the first 30 lines are read.

How scripts run:

- The selected file paths are passed as arguments (`"$@"`)
- Files written to `$TOTE_OUTPUT_DIR` are added back to the shelf
- If no files are produced, the last line of output is shown on the shelf
- Lines like `42%` update the progress bar
- A non-zero exit code counts as a failure
- Executable scripts run via their shebang; others are run with `zsh`

So ImageMagick, ffmpeg, rclone, your own API — if you can script it, you can plug it into Tote.

## Settings

Open **Settings… (設定…)** from the tote bag icon in the menu bar:

- **General (通用)**
  - Launch at login
  - Shelf background: Standard (light gray frost) or Frosted (clearest text)
  - Shake: can be turned off entirely; three sensitivity levels — Sensitive (2 small shakes), Standard (3 shakes), Relaxed (4 big shakes)
  - Auto cleanup: how many days to keep files received from browsers and the clipboard (or never clean up). Files still on a shelf or in Recently Closed are never deleted
  - Updates: current version, Check for Updates, and automatic checks (daily by default; new versions download in the background and install when you quit Tote). **Check for Updates… (檢查更新…)** is also in the menu bar
- **Actions (動作)**: turn on/off and drag to reorder; each action also has its own page in the sidebar
- **External Tools (外部工具)**: checks which third-party tools are installed, with install commands
- **Cloud Upload (雲端上傳)**: manage R2 / S3 profiles

## Building and installing

Official builds will be published on [GitHub Releases](https://github.com/lumakes-apps/Tote/releases). Until then, build from source as described below.

**Requirements**
- macOS 26 or later
- Xcode (Swift 6)
- [XcodeGen](https://github.com/yonaskolb/XcodeGen): `brew install xcodegen`

**Install to /Applications**

```sh
./scripts/install.sh
```

This generates the Xcode project, builds a Release version, installs it to `/Applications/Tote.app`, and relaunches it. Installing to `/Applications` matters because Launch at Login remembers the app's location, which would break every time the build folder is rebuilt.

**Development**

```sh
xcodegen generate
open Tote.xcodeproj
```

**Tests**

```sh
xcodebuild test -project Tote.xcodeproj -scheme Tote -destination 'platform=macOS'
```

The cloud upload integration tests are skipped by default. They run only when pointed at an S3-compatible server (such as a local MinIO):

```sh
TEST_RUNNER_TOTE_S3_ENDPOINT=http://127.0.0.1:9123 TEST_RUNNER_TOTE_S3_BUCKET=tote-test \
TEST_RUNNER_TOTE_S3_KEY=ak TEST_RUNNER_TOTE_S3_SECRET=secret \
xcodebuild test -project Tote.xcodeproj -scheme Tote -destination 'platform=macOS'
```

## Publishing a release

Tote updates itself with [Sparkle](https://sparkle-project.org): once a day the app reads `https://lumakes.com/apps/tote/appcast.xml` (which redirects to [`appcast.xml`](appcast.xml) at the repo root) and, if there's a newer version, downloads the DMG from GitHub Releases. The appcast and DMG are signed with an EdDSA private key, and the app only accepts updates that verify against the public key (`SUPublicEDKey` in `project.yml`).

1. Bump `CFBundleShortVersionString` in `project.yml`, write release notes in `docs/release-notes/<version>.md`, and commit
2. `./scripts/release.sh`: builds a universal app, packages `dist/Tote-<version>.dmg`, and generates a signed `appcast.xml`
3. `./scripts/publish.sh`: tags the release, uploads it to GitHub Releases (as a pre-release by default; pass `--latest` for a full release), and only then pushes `appcast.xml`

The build number (`CFBundleVersion`) is the commit count, so it increases with every release.

> **The private key lives only in the publisher's Keychain.** If it's lost, no further updates can reach existing installs. Export it with Sparkle's `generate_keys -x <backup file>` and keep it somewhere safe; import it on a new Mac with `generate_keys -f <backup file>`. The tools are in `build/SourcePackages/artifacts/sparkle/Sparkle/bin/` after the first build.

## Project structure

```
Tote/
├── App/        Menu bar icon, app entry point, brand colors
├── Shake/      Detects the shake-while-dragging gesture
├── Shelf/      Shelves: windows, receiving files, Quick Look, Recently Closed, temp file cleanup
├── Actions/    Action (plugin) architecture, external tool detection, custom scripts
│   └── Builtin/  Built-in actions: compress, convert, background removal, OCR, PDF, upscale, edit, send
├── Cloud/      S3 signing, uploads, cloud profiles
└── Settings/   Settings window pages
ToteTests/      Unit tests and cloud integration tests
scripts/        Install (install.sh), package (release.sh), publish (publish.sh)
docs/images/    Icon, screenshots, and demo animation for the README
docs/release-notes/  Release notes for each version (shared by GitHub Releases and the in-app update window)
appcast.xml     Sparkle update feed, generated by release.sh
```

## License and credits

Tote is released under the [GNU General Public License v3.0](LICENSE): you're free to use, modify, and distribute it, but if you distribute a modified version, you must also release its source code under GPL-3.0.

- Third-party app icons are the property of their respective developers
- UI icons are from [Phosphor Icons](https://phosphoricons.com); see [`Licenses/Phosphor-LICENSE.txt`](Licenses/Phosphor-LICENSE.txt)
- Automatic updates use [Sparkle](https://sparkle-project.org) (MIT license)
- The compression approach is inspired by Google's [Squoosh](https://squoosh.app)
