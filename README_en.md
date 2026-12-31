<div align="center">
  <img src="assets/icon.png" alt="OrbitRing Logo" width="88" height="88" />
  <h1>OrbitRing</h1>
  <p><strong>Lightweight Native macOS Radial Launcher</strong></p>
  <p>Menu-bar resident · Screen-centered radial ring · Double-tap ⌘ trigger · 3–8 customizable slots · 100% local & offline</p>
  <p>
    <a href="https://github.com/RyanYi8/orbit-ring/releases"><img src="https://img.shields.io/github/v/release/RyanYi8/orbit-ring?label=Release&color=007AFF" alt="Release" /></a>
    <a href="https://github.com/RyanYi8/orbit-ring/actions/workflows/ci.yml"><img src="https://img.shields.io/github/actions/workflow/status/RyanYi8/orbit-ring/ci.yml?branch=main&label=CI" alt="CI" /></a>
    <img src="https://img.shields.io/badge/macOS-15.0%2B-black?logo=apple" alt="macOS 15.0+" />
    <img src="https://img.shields.io/badge/Swift-6.2-F05138?logo=swift&logoColor=white" alt="Swift 6.2" />
    <img src="https://img.shields.io/badge/Dependencies-Zero-28CD41" alt="Zero Dependencies" />
    <a href="LICENSE"><img src="https://img.shields.io/badge/License-MIT-blue.svg" alt="MIT License" /></a>
  </p>
  <p><a href="README.md">简体中文</a> | <strong>English</strong></p>
</div>

<p align="center">
  <img src="assets/en/demo.gif" alt="OrbitRing interactive demo" width="760" />
</p>

---

## Key Features

- **Menu-Bar Resident & Zero Distraction**: Runs silently in the macOS menu bar with the Dock icon hidden. Non-activating floating overlay with zero idle background polling and minimal CPU/memory footprint.
- **Flexible Global Trigger**: Supports standard modifier+key shortcuts (e.g. `⌥ Space`, `⌘ O`) as well as **double-tap modifier triggers** (such as `Double-tap ⌘`, `⌥`, `⌃`, or `⇧`), with built-in protection against accidental `⌘C / ⌘V` and long-press triggers.
- **Large Screen-Centered Ring with Crisp Feedback**: Opens centered on your active display with large app icons and inline labels. Confirming an item launches it asynchronously with zero delay, accompanied by sector pulse highlighting, icon press-and-bounce animation, radial ripple, and subtle trackpad haptic feedback.
- **Lossless 3–8 Slot Configuration**: Switch freely between `3` and `8` slots at any time. Reducing the slot count safely hides trailing slots without deleting them—increasing the count restores them intact.
- **4 Core Action Types**: Launch or raise **Applications**, open **Folders**, open **Files**, or open **Web URLs**, with automatic broken-path detection and one-click repair.
- **Accidental-Trigger Protection & Backup**: Pause automatically in full-screen apps, maintain an excluded-app list, toggle Launch at Login, pause/resume from the menu bar, and export/import local JSON backups.

---

## Download, Installation & First-Time Setup

> **System Requirements**: **macOS 15.0 (Sequoia) or later** · **Universal Binary** (ships native Apple Silicon `arm64` and Intel `x86_64` binaries in a single `.dmg`—no need to pick separate builds).

### 1. Download & Install
1. Download the latest Universal installer `OrbitRing-*-universal.dmg` from [**GitHub Releases**](https://github.com/RyanYi8/orbit-ring/releases) (runs natively on both Apple Silicon and Intel Macs).
2. Double-click the `.dmg` and drag **`OrbitRing.app`** into the **`Applications`** folder.
3. Launch **OrbitRing** from Applications or Spotlight. A circular OrbitRing icon will appear in your macOS menu bar.

> **First-launch Gatekeeper note**: Because this open-source release is not notarized with a paid Apple Developer ID, macOS may show an unverified-developer prompt on first launch. Go to **System Settings → Privacy & Security** and click **Open Anyway** (or run `xattr -dr com.apple.quarantine /Applications/OrbitRing.app`), or build and sign locally in Xcode with your free Apple ID.

### 2. Grant Accessibility Permission
OrbitRing requires macOS **Accessibility** permission to listen for global shortcuts, capture ring clicks without pass-through, and restore running app windows.

<p align="center">
  <img src="assets/en/permission-guide.png" alt="OrbitRing Accessibility permission guide" width="460" />
</p>

1. When launched without permission, OrbitRing automatically shows the onboarding guide. Click **Open System Settings**.
2. In **System Settings → Privacy & Security → Accessibility**, enable **OrbitRing**.
3. **No manual refresh needed**: The guide automatically detects permission changes and immediately switches to ready state once enabled, activating your global shortcut right away.

> If a future update or re-signing invalidates an older Accessibility entry, OrbitRing detects it on launch and prompts you to toggle or re-add the app in System Settings.

---

## User Guide

### 1. Summoning & Using the Ring

<p align="center">
  <img src="assets/en/hero-ring.png" alt="OrbitRing floating radial overlay" width="760" />
</p>

- **Open the Ring**: Press your configured global shortcut (e.g. **Double-tap `⌘`**) in any non-excluded app. The radial menu appears centered on the screen containing your cursor.
- **Launch an Item**: Move the pointer onto a configured sector (the sector and outer arc highlight live while the center displays the item's name and type), then **left-click** to trigger the confirmation animation and launch or raise the target immediately.
- **Quick Settings Access**: Move the pointer to the center disk (`偏好设置 / 点击打开`) and left-click anytime to jump straight to OrbitRing Settings.
- **Dismiss the Ring**:
  - Click anywhere **outside the ring** to close immediately (clicks are consumed and never pass through to underlying windows);
  - Press `Esc` or press your global shortcut again;
  - Clicking an empty slot keeps the ring open without passing clicks through.

### 2. Configuring Slots & Slot Count
Click the OrbitRing icon in the menu bar → **Settings…** (`⌥⌘,`) and open the **Ring Layout** tab:

<p align="center">
  <img src="assets/en/settings-ring.png" alt="OrbitRing slot configuration settings" width="820" />
</p>

- **Choose Slot Count (`3–8`)**: Use the segmented control at the top to pick between `3` and `8` slots. Sectors divide `360°` evenly clockwise starting at 12 o'clock (Slot 1). Lowering the count hides extra configured slots without losing data; increasing it restores them automatically.
- **Add or Replace Targets**: Select a slot and use the **Add / Replace Target** menu to pick an Application, Folder, File, or Web URL—or simply **drag and drop an item directly from Finder** onto any slot.
- **Reorder & Rename**: **Drag any two slots** in the visual ring editor to swap their positions, customize display names, or clear slots. All changes save automatically and take effect immediately.

### 3. Global Shortcut & Trigger Mode
Switch to the **Trigger & General** tab:

<p align="center">
  <img src="assets/en/settings-trigger.png" alt="OrbitRing trigger and general settings" width="780" />
</p>

- **Record Global Shortcut**: Click the shortcut button to record (press `Esc` to cancel):
  - **Double-tap Modifier**: Quickly tap `⌘`, `⌥`, `⌃`, or `⇧` twice (e.g. **`Double-tap ⌘`**);
  - **Standard Key Combo**: Press any modifier + primary key combination (e.g. `⌥ Space`, `⌘ O`), with automatic system hotkey conflict checks.
- **Two Trigger Modes**:
  - **Stay open until clicking an item or outside (Default)**: Release the shortcut after opening; the ring stays on screen until you click a configured target or click outside.
  - **Hold shortcut, slide & release**: Hold the shortcut to show the ring, flick toward a sector (with infinite radial reach), and release the shortcut to launch.
- **Launch at Login**: Enable automatic startup when logging into macOS.

### 4. Prevention, Menu Bar Controls & Backups
- **Accidental-Trigger Prevention**: Toggle **Pause in full-screen apps** or add apps (such as games or remote desktop clients) to the **Excluded Apps** list so shortcuts pass straight through when those apps are frontmost.
- **Menu Bar Controls**: Click the menu bar icon to inspect live status, pause/resume global triggers, open Settings, or quit OrbitRing.
- **Backup & Restore**: Export all slots and preferences to a local JSON file or import a validated JSON backup from the **Backup & Permissions** tab.

---

## Roadmap

Let us know what you'd love to see next in [Issues](https://github.com/RyanYi8/orbit-ring/issues) or [Discussions](https://github.com/RyanYi8/orbit-ring/discussions)!

- [ ] **Placement preference**: Toggle between screen-centered and cursor-centered opening
- [ ] **Multiple rings & nested sub-rings**: Bind different rings to separate shortcuts or submenus
- [ ] **Context-aware rings**: Automatically switch rings based on the active frontmost app
- [ ] **Expanded actions**: Shell / AppleScript runners, Shortcuts integration, and system controls
- [ ] **Keyboard selection & theming**: Number keys `1–8` quick launch, customizable ring size and colors

---

## Local Build & Development

### Requirements
- **OS**: macOS 15.0 (Sequoia) or later
- **Toolchain**: Xcode 26.2 / 26.3+ (or Swift 6.2+ Command Line Tools)
- **Dependencies**: Zero third-party packages (built exclusively with native macOS frameworks)

### Run & Test in Xcode
1. Open `OrbitRing.xcodeproj`.
2. In the `OrbitRing` target's **Signing & Capabilities** tab, keep **Automatically manage signing** checked and select your Apple ID (a free Personal Team works and keeps Accessibility permissions stable across rebuilds).
3. Press **`⌘R`** to build and run `OrbitRing.app`, or **`⌘U`** to run the full unit test suite.

### Command-Line Testing & Packaging
```bash
# Run all Swift Testing unit tests
./scripts/test.sh

# Build Release .app and drag-to-Applications .dmg (output in .build/dist/)
./scripts/package-app.sh
```

---

## Privacy, Feedback & License

- **100% Local & Offline**: No accounts, no network calls, no telemetry, and no crash uploads. Configuration is stored atomically at `~/Library/Application Support/OrbitRing/config.json`.
- **Feedback & Contributions**: Found a bug? Open a [**Bug Report**](https://github.com/RyanYi8/orbit-ring/issues/new?template=bug_report.yml). Have an idea? Submit a [**Feature Request**](https://github.com/RyanYi8/orbit-ring/issues/new?template=feature_request.yml) or Pull Request!
- **License**: Released under the [MIT License](LICENSE). If OrbitRing makes your Mac workflow smoother, consider giving it a ⭐ **Star**!
