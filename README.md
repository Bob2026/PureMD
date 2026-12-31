<p align="center">
  <img src="assets/app-icon.png" width="128" height="128" alt="PureMD App Icon">
</p>

<h1 align="center">PureMD</h1>

<p align="center">
  <strong>An ultra-minimal, native macOS Markdown reader. Open and read — nothing else.</strong>
</p>

<p align="center">
  <a href="https://github.com/Bob2026/PureMD/releases/latest">
    <img src="https://img.shields.io/github/v/release/Bob2026/PureMD?style=flat-square&color=3b5bdb" alt="Latest Release">
  </a>
  <img src="https://img.shields.io/badge/macOS-14.0%2B-black?style=flat-square" alt="macOS 14.0+">
  <img src="https://img.shields.io/badge/Swift-6-F05138?style=flat-square" alt="Swift 6">
  <a href="LICENSE">
    <img src="https://img.shields.io/badge/License-MIT-green?style=flat-square" alt="MIT License">
  </a>
</p>

---

## Philosophy

Most Markdown apps try to be an IDE, a note-taking database, a sync service, and a publishing suite all at once.

**PureMD** does one thing only: **open a `.md` file and let you read it in peace.**

- **Zero clutter** — No sidebars, no toolbars, no settings panes, no tabs, no editing chrome.
- **Native & featherweight** — Written in pure Swift (AppKit + WebKit + `cmark-gfm`), weighing in at under 2 MB with instant startup.
- **Full GitHub Flavored Markdown** — Headings with anchor links, tables, task lists, fenced code blocks, blockquotes, footnotes, strikethrough, autolinks, and clean YAML frontmatter hiding.
- **Automatic Light & Dark mode** — Seamlessly adapts to macOS system appearance with crisp typography for both English and CJK text.
- **Offline & secure by default** — Page JavaScript is completely disabled, strict Content Security Policy is enforced, HTML sanitization preserves code blocks while neutralizing XSS vectors, and local image access is scoped to images near the opened document.
- **Smart encoding support** — Cleanly decodes UTF-8, UTF-8 with BOM, UTF-16 (LE/BE), and GB18030 files.

---

## Download & Install

### Option 1: Download Prebuilt Release (Apple Silicon, macOS 14+)

1. Go to [**Releases**](https://github.com/Bob2026/PureMD/releases/latest) and download **`PureMD-1.0.0-arm64.dmg`** (or `.zip`).
2. Open the `.dmg` and drag **PureMD** into your **Applications** folder.
3. Because this community build is ad-hoc signed (without an Apple Developer notarization certificate), macOS Gatekeeper may ask for confirmation on first launch:
   - Right-click **PureMD.app** → **Open** → **Open**, or run once in Terminal:
     ```bash
     xattr -dr com.apple.quarantine /Applications/PureMD.app
     ```
4. **Set as default reader for `.md` files**:
   - In Finder, select any `.md` file → press `⌘I` (**Get Info**) → under **Open with**, choose **PureMD** → click **Change All…**.

### Option 2: Build & Install from Source

Requires macOS 14+ with Xcode Command Line Tools (`xcode-select --install`).

```bash
git clone https://github.com/Bob2026/PureMD.git
cd PureMD
./scripts/build_app.sh
./scripts/install_and_set_default.sh
```

`install_and_set_default.sh` installs `/Applications/PureMD.app` and automatically configures it as the default macOS application for `.md` files.

---

## Usage

- **Double-click** any `.md` file in Finder.
- **Drag & drop** `.md` files onto the PureMD window or Dock icon.
- Press **`⌘O`** to open a file, **`⌘C`** to copy selected text, **`⌘W`** to close a window, **`⌘Q`** to quit.
- Click `#anchor` links to jump within or across linked Markdown files; external `http(s)` links open in your default browser.

---

## Development & Tests

```bash
swift test --disable-xctest
```

## License

[MIT](LICENSE)
