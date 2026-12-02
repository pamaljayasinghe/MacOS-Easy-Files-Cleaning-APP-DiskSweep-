# DiskSweep: Easy File Cleaning App for macOS

DiskSweep is a free, native macOS app (built with SwiftUI) that shows what is filling up your disk and helps you remove it safely: big videos, old downloads, caches, logs, developer junk and duplicate files.

Nothing is deleted until you **review** it. By default, files go to the **Trash**, so you can restore them.

![DiskSweep overview](docs/screenshots/01-overview.png)

<table>
<tr>
<td><img src="docs/screenshots/02-downloads-preview.png" alt="Hover preview in Downloads"></td>
<td><img src="docs/screenshots/03-duplicates.png" alt="Duplicate finder"></td>
<td><img src="docs/screenshots/04-review.png" alt="Review before cleaning"></td>
</tr>
</table>

> Tested on an Intel MacBook. Apple Silicon (M-series) builds are included but not yet tested on real hardware. Feedback is welcome!

---

## Features

| Screen | What it does |
|---|---|
| **Overview** | Disk usage bar, one-click **Smart Scan**, and a chart of which kinds of files use your space |
| **Large Files** | Biggest files in your home folder or any folder you choose (≥ 10 MB … ≥ 1 GB) |
| **Downloads** | Everything in `~/Downloads` with sizes. Filter by "added over 1 week / 1 month / 3 months / 1 year ago" |
| **Caches & Junk** | App caches, logs, Trash, Xcode DerivedData / DeviceSupport / Archives, Simulator caches, npm / Yarn / Gradle / CocoaPods / Unity caches, Mail downloads, iPhone backups |
| **Duplicates** | Files with identical content (SHA-256 compared). The oldest copy is marked **KEEP** and is never ticked by bulk selection. Project internals (`.git`, `node_modules`, `venv`…) are skipped |

- **Hover preview**: move the mouse over any file to see a large preview on the right. Images and video frames show directly, and videos can play muted.
- **Filter and select by kind**: Images, Videos, Audio, Documents, Archives, Installers & Apps, Developer, Caches, Folders. The **Select** menu picks every item of one kind, safe items only, or extra duplicate copies.
- **Review before cleaning**: one sheet lists every item, the total size and warnings. Choose **Move to Trash** (restorable) or **Delete permanently** (asks you to confirm twice).
- **Safety**: system folders and your main folders (Documents, Desktop, Downloads, Library…) can never be deleted. Cache folders are emptied, but the folder itself is kept.
- Right-click any file to **Show in Finder**, **Quick Look**, **Open** or **Copy Path**.

---

## Which Macs can run it?

| Mac | Supported? |
|---|---|
| **Intel Macs** (x86_64) | ✅ Yes |
| **Apple Silicon: M1, M2, M3, M4 series** (arm64) | ✅ Yes, runs natively (no Rosetta needed) |
| **macOS version** | macOS **13 Ventura or newer** (13, 14 Sonoma, 15 Sequoia, and later) |
| macOS 12 Monterey or older | ❌ No (the app uses SwiftUI features added in macOS 13) |

By default, `./build_app.sh` makes a **Universal** app: one `DiskSweep.app` that contains both Intel and Apple Silicon code, so the same app runs on any supported Mac.

---

## How to run it on your Mac

### 1. Install the tools (one time)

You need Apple's Swift compiler. Install **one** of these:

- **Xcode** (free, from the Mac App Store), **or**
- the smaller **Command Line Tools**. Open **Terminal** and run:
  ```bash
  xcode-select --install
  ```

Check that it worked:
```bash
swift --version
```

### 2. Download the code

```bash
git clone https://github.com/pamaljayasinghe/MacOS-Easy-Files-Cleaning-APP-DiskSweep-.git
cd MacOS-Easy-Files-Cleaning-APP-DiskSweep-
```
(Or click **Code ▸ Download ZIP** on GitHub, unzip it, and `cd` into the folder.)

### 3. Build the app

```bash
./build_app.sh
```

This creates `build/DiskSweep.app` (Universal: Intel + Apple Silicon). The first build takes about 1–2 minutes.

Other options:
```bash
ARCH=x86_64 ./build_app.sh   # Intel only
ARCH=arm64  ./build_app.sh   # Apple Silicon (M-series) only
```

If you see `permission denied`, run `chmod +x build_app.sh` first.

### 4. Open it

```bash
open build/DiskSweep.app
```

To keep it with your other apps:
```bash
cp -R build/DiskSweep.app /Applications/
```
Then open it from Launchpad or Spotlight (⌘ Space → "DiskSweep").

### Quick run for development
```bash
swift run
```

---

## Permissions (first launch)

- macOS asks once whether DiskSweep may access **Desktop, Documents and Downloads**. Click **Allow**, or those folders can't be scanned.
- To scan the **Trash, Mail attachments and iPhone backups**, give the app **Full Disk Access**:
  **System Settings ▸ Privacy & Security ▸ Full Disk Access ▸ +** → choose `DiskSweep.app` → reopen the app and rescan.
  (The app has a button that opens this page for you.)

### "App can't be opened because it is from an unidentified developer"
This only happens if you got the app from someone else instead of building it yourself. Either right-click the app ▸ **Open** ▸ **Open**, or run:
```bash
xattr -cr /path/to/DiskSweep.app
```

---

## How to use

1. Open **Overview** and click **Smart Scan**.
2. Open a screen (Large Files, Downloads, Caches & Junk, Duplicates).
3. **Hover** over files to preview them, and use the kind buttons at the top to filter.
4. Tick the files you want to remove, or use **Select ▸ All Videos / All Images / Safe Items Only…**
5. Click **Review & Clean…**, check the list, and choose **Move to Trash** or **Delete permanently**.
6. If you moved files to the Trash, empty the Trash (**Caches & Junk ▸ Trash**) to actually free the space.

---

## Project structure

```
DiskSweep/
├── Package.swift                 # Swift Package (macOS 13+)
├── build_app.sh                  # Builds build/DiskSweep.app (universal by default)
├── Resources/
│   ├── Info.plist                # App bundle info + permission messages
│   └── AppIcon.icns
├── scripts/make_icon.swift       # Generates the app icon
└── Sources/DiskSweep/
    ├── DiskSweepApp.swift        # App entry point
    ├── Models.swift              # FileItem, categories, disk info
    ├── Scanner.swift             # Large files, Downloads, junk and duplicate scanning
    ├── Cleaner.swift             # Safe delete (Trash / permanent) + protected paths
    ├── Store.swift               # App state, scan tasks, actions
    └── Views/                    # SwiftUI screens (overview, browser, preview, review sheet)
```

## License

MIT. Free to use and modify.
