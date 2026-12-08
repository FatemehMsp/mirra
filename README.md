# Mirra

**Your phone, on your desktop.** Mirror, debug and manage Android phones from one native app — on macOS and on Ubuntu.

Mirra is a native macOS app (SwiftUI) for mirroring, controlling and inspecting Android phones over USB or Wi‑Fi, with an early preview of iPhone / iPad support. Android is built on `adb`; iOS uses Apple's own tooling. Nothing is installed on the phone. **The same engine also ships as a native GTK4 app for Ubuntu (24.04+, amd64/arm64)** — see [Mirra on Ubuntu](#mirra-on-ubuntu) — installed by the same one-line command.

<p align="center">
  <img src="docs/screenshots/files.png" alt="Mirror and file browser" width="100%">
</p>

| Apps with icons | Colored logcat with filters |
|---|---|
| <img src="docs/screenshots/apps.png" alt="Apps grid"> | <img src="docs/screenshots/logcat.png" alt="Logcat"> |

<p align="center">
  <img src="docs/screenshots/network.png" alt="Network simulation: presets and custom latency, bandwidth and failure rate" width="100%">
</p>

| Test state | Scenarios |
|---|---|
| <img src="docs/screenshots/state.png" alt="State tab"> | <img src="docs/screenshots/scenarios.png" alt="Scenarios tab"> |

| Perf | Timeline |
|---|---|
| <img src="docs/screenshots/perf.png" alt="Perf tab"> | <img src="docs/screenshots/timeline.png" alt="Timeline tab"> |

*Screenshots are taken with Privacy mode on: file names, app names, packages and the device serial are masked.*

## Features

**Mirror and control**
- Live screen mirror (H.264 via `screenrecord`, decoded with VideoToolbox / `AVSampleBufferDisplayLayer`)
- Mouse click, drag-to-swipe, scroll wheel / trackpad scrolling; right click = Back, middle click = Home
- Keyboard typing and special keys (Enter, Delete, Tab, arrows, Esc = Back)
- Unicode typing: with the ADBKeyboard IME (installed on demand), typing from the Mac keyboard — Persian, emoji, any script — lands in the focused field; the phone's own keyboard is restored on disable
- Clipboard: ⌘V / ⌘C / ⌘X / ⌘A act on the phone, and anything copied on the phone is synced to the Mac (text, full Unicode)
- Back / Home / Recents / Power buttons, screenshot, screen recording
- The stream pauses automatically when the window is hidden or the app has been inactive for 5 seconds; a toggle turns the mirror off entirely to save memory

**Screen recording**
- Device-side `screenrecord` with a live REC timer in the toolbar and a badge over the mirror; recording keeps running with the mirror off, the window hidden or another device selected
- Quality tiers (8 / 4 / 2 Mbps) picked from the toolbar, remembered across launches; segments are chained past Android's 3-minute cap and merged losslessly
- Touch markers burned into the saved video (pulsing circles for taps, fading paths for swipes) — both physical touches on the phone and clicks on the mirror
- Timestamped file names (`recording-SM_A325F-20261112-153004.mp4`); the save panel appears after Stop, never before

**Crash & ANR alerts**
- Logcat is watched per device; a crash or ANR raises a macOS notification with the stack trace ready to copy

**Daily QA tools**
- Quick actions: clear app data, grant all runtime permissions, dark / light mode
- Device settings: language (per-app locale, or open the phone's own language screen), font scale, animation speed, rotation, Wi‑Fi / data / airplane toggles, DPI and screen size — applied instantly, no manual tap on the mirror needed
- Permission manager: list an app's runtime permissions, toggle each one, grant or revoke all
- Packaged bug report: screenshot, recent logcat, `getprop` and `dumpsys` sections in one zip
- Crash recording: a rolling three-minute buffer on the device that saves the moment before a crash automatically
- Video tools: lossless trimming and GIF export
- Deep-link launcher: saved links and launch history per device
- Network simulation: Offline, GPRS, 2G, 3G, slow/good 4G, flaky Wi‑Fi or custom latency, bandwidth and failure rate, applied to the phone's HTTP(S) traffic through a local throttling proxy (no root; apps that bypass the system proxy, raw sockets and QUIC are not affected)
  - Timed scenarios (elevator, metro commute, weak Wi‑Fi) that switch conditions on a timer
  - Live request list (method, host, size, time, outcome); HTTPS shows host and size only, not content
  - Host faults: refuse one host, or answer plain-HTTP requests from it with a fixed 500 / 503
- State tab: Don't keep activities, deep Doze, fake low battery, kill an app's process in the background, show touches / pointer location / layout bounds / GPU overdraw, force RTL, time zone and 24 h clock, fill the storage; one button resets everything
- Scenarios tab: one-click bundles (huge text, dark + large text, dense screen, RTL, reduced motion) that revert to the exact settings you had; screenshot matrix that captures the open screen in light/dark × three font sizes and builds a contact sheet
- UI inspector: capture the on-screen element tree, filter it, copy resource ids, copy a UiAutomator / Espresso / Compose selector, tap an element, highlight it on the mirror, and run an accessibility audit (missing labels, touch targets under 48 dp)
- Perf tab: live memory, CPU, janky-frame percentage and battery temperature for one app, plus a cold-start timer
- Timeline tab: records warnings, errors, crashes, network requests and your own marks during a session and exports one HTML report; with a recording attached, clicking a row seeks the video
- Mirror input to other phones: one toolbar switch replays your taps, swipes, scrolling and Back / Home / Recents on every other connected phone, scaled to its screen (typing is not mirrored)
- Privacy mode: hides file names, app names, packages and the device serial for screenshots and screen sharing
- Settings (⌘,): privacy mode, default save folder, how long the mirror waits before pausing in the background

**Files**
- Folder browser with size and date, quick links (Internal, Download, DCIM, …)
- Upload (including drag and drop), download, rename, delete, new folder
- Open text files in an editor and save them back to the device

**Apps**
- Grid with real app icons, search, and User / System / Debuggable filters
- Launch, force stop, app info, clear data, uninstall, install APK, save APK

**Logcat** (Android Studio style)
- Package column: each line shows the app it came from (pid → process name)
- One query box: `package:com.app tag:OkHttp level:warn -tag:Choreographer is:crash timeout`, with exact (`tag=:`) and regex (`tag~:`) matches; same key twice is OR, different keys AND
- App picker and minimum level, colored level badges, search highlighting, pause, clear, save
- Streams only while the tab is visible; buffers are capped and trimmed under memory pressure

**iPhone / iPad: preview** ⚠️

iOS support is early and lighter than Android. The screen feed is one-way, but Mirra can inject touches through Apple's WebDriverAgent (built with your own Apple ID) — see the touch-control row below.

| Feature | Status | Needs |
|---|---|---|
| Device in the sidebar, device info | Works | Xcode 15+ on the Mac, iOS 17+, device unlocked and trusted |
| Live screen (view-only, same feed as QuickTime) | Works | USB cable, Camera permission for Mirra |
| Screenshot (save / copy) and screen recording | Built, lightly tested | Live screen running |
| Two-way text clipboard sync (toggle in the header) | Works (tested with `devicectl`) | Device reachable |
| Apps list | Works | Developer Mode on the device |
| Launch, uninstall, install `.ipa` | Not verified yet | Developer Mode on the device |
| Touch control (tap / drag / scroll on the mirror) | Built, not yet verified on a device | Your Apple ID in Xcode (free is fine) — Mirra builds WebDriverAgent on the device; a free signature lasts 7 days and must be renewed from the toolbar |
| Keyboard input, files, logs | Not available | — |

Known issues: the connection label (USB / Wi‑Fi) reported by `devicectl` is not always accurate, and devices that sleep or are locked drop out of the list until they are reachable again.

**More**
- Shell, device information, Data explorer with Normal / Debuggable (`run-as`) / Root (`su`, only after confirmation) access
- Multiple devices in the sidebar, one active at a time
- Wi‑Fi connection: switch a USB phone to Wi‑Fi, QR pairing, pairing code, or connect by IP

## Download

One line in Terminal installs the latest release — on macOS **and** on Ubuntu:

```bash
curl -fsSL https://raw.githubusercontent.com/FatemehMsp/mirra/main/install.sh | sh
```

It finds the newest GitHub release, verifies the download against the published sha256 and installs the right build for your platform:
- **macOS** — downloads `Mirra.dmg`, replaces any existing copy in `/Applications` (or `INSTALL_DIR`) and launches the app (re-running it is how you upgrade from the terminal).
- **Ubuntu 24.04** — downloads `mirra_<version>_<arch>.deb` and installs it with `apt`, which pulls in `adb`, `ffmpeg` and the GTK4 runtime automatically.

Or manually: grab `Mirra.dmg` (macOS) or `mirra_*.deb` (Ubuntu) from the [Releases](../../releases) page.

**The app updates itself.** It checks GitHub Releases on launch and every 7 days, and you can check manually from the app menu (**Check for Updates…**, ⌘U). When a newer version exists, the sidebar shows an Update button that downloads the DMG, verifies it against the published sha256, replaces the app and relaunches.

- **Not notarized.** The app is not notarized (there is no paid Apple Developer account behind it), so macOS blocks the first launch. Either right-click the app → **Open** → **Open**, or run:

  ```bash
  xattr -dr com.apple.quarantine "/Applications/Mirra.app"
  ```

- **Apple Silicon and macOS 14 or newer only.**
- Google's `adb` (Apache 2.0) is bundled inside the app; see [NOTICE](NOTICE).

## Requirements (to build from source)

- macOS 14 or newer, Apple Silicon
- Xcode and [XcodeGen](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`)
- Android platform-tools, or internet access so the build can download them
- On the phone: Developer options → USB debugging

## Build and run

```bash
cd AndroidMonitor
./Scripts/build-release.sh      # fetches adb, generates the Xcode project, builds dist/Mirra.app
open "dist/Mirra.app"
```

The build is ad-hoc signed for local use. Distribution (Developer ID signing, notarization, DMG) is not set up yet; see `Scripts/create-dmg.sh`.

## Connecting a phone

| Method | Steps |
|---|---|
| USB | Plug in, accept the RSA prompt on the phone |
| USB → Wi‑Fi | Pair over Wi‑Fi → *Via USB* → *Switch USB phone to Wi‑Fi* (phone and Mac on the same network) |
| QR code | Phone: Wireless debugging → *Pair device with QR code*, scan the code shown by the app |
| Pairing code | Phone: *Pair device with pairing code*; pick the phone in the app and type the code |
| IP | Enter IP and port from the Wireless debugging screen |

QR and pairing-code discovery use mDNS (`adb mdns`). Some office or VPN networks block it; use the USB switch or the manual IP fields there.

## Mirra on Ubuntu

The same Android engine ships as a **native GTK4 desktop app** for Ubuntu 24.04 (amd64 and arm64). It is not a port of the UI — the macOS app and the Linux app build against one shared `AndroidMonitorCore`, so logcat parsing, permission handling, device settings, crash detection and the bug-report packaging behave identically on both platforms.

| Area | Status on Ubuntu |
|---|---|
| Device list, live screen mirror, input keys (Back/Home/Recents/Power) | Works |
| Logcat with the same filters as macOS | Works |
| Screen recording / video tools (trim, GIF) | Works — via the system `ffmpeg` |
| Quick device settings, permission manager, bug report zip | Works — same code as macOS |
| iOS mirroring | Not available on Linux (Apple tooling is macOS-only) |
| Unicode typing (ADBKeyboard IME), clipboard sync | Planned |

Install from the [Releases](../../releases) page (`mirra_<version>_<arch>.deb`) or with the one-liner above; `apt` pulls in `adb`, `ffmpeg` and the GTK4 runtime. Build it yourself:

```bash
cd Linux/MirraLinux
docker build --platform linux/$(uname -m | sed 's/x86_64/amd64/;s/arm64/arm64/') -t mirra-linux-builder .
MIRRA_VERSION=0.0.0-dev ./Scripts/build-deb.sh     # builds and packages dist/mirra_*.deb
```

Everything runs inside the Docker image (Swift 6.1, GTK 4, libadwaita, ffmpeg), so no host toolchain is needed.

## Releases

Releases are automatic. Every push to `main` is checked against its [Conventional Commit](https://www.conventionalcommits.org) messages since the last tag:

| Commit | Release |
|---|---|
| `feat: …` | minor (0.1.0 → 0.2.0) |
| `fix: …`, `perf: …` | patch (0.1.0 → 0.1.1) |
| `feat!: …` or `BREAKING CHANGE` in the body | major |
| `docs`, `chore`, `ci`, `test`, `build`, `refactor`, `style` only, or `[skip release]` | no release |

When a release is due, GitHub Actions builds the DMG, tags the version and publishes the release with generated notes. The logic lives in `AndroidMonitor/Scripts/next-version.sh` and `.github/workflows/release.yml`; pull requests only run a build check (`ci.yml`).

## How it works

- `Sources/AndroidMonitorCore`: UI-independent services (ADB process runner, device registry, files, logcat parsing, pairing, privilege detection)
- `Sources/AndroidMonitorApp`: SwiftUI / AppKit UI, mirror view, input and clipboard bridges
- `Scripts/cliphelper`: two tiny Java helpers (`ClipHelper`, `AppsHelper`) compiled to `Resources/amclip.jar` and run on the phone through `app_process` for the clipboard and app icons; rebuild with `Scripts/build-cliphelper.sh` (needs a JDK and the Android SDK, `platforms/android-33` and `d8`)
- `Scripts/make-icon.swift`: generates the app icon

Mirroring uses `adb exec-out screenrecord`, so latency depends on the phone's encoder. A scrcpy-style server would lower it; that is a possible future step.

## Safety

- Root and protected-file writes run only after an explicit confirmation showing device, path and access level
- Pairing codes, clipboard contents and file contents are not written to logs
- Helpers run through `adb shell`; nothing persistent is installed on the phone

## Limitations

- iOS is a preview: one-way screen with opt-in touch control via WebDriverAgent, no file access or logs; app management needs Developer Mode (see the table above)
- Without Unicode typing enabled, typing in the mirror sends ASCII keystrokes; enable Unicode typing (Actions) or use ⌘V for other scripts
- The clipboard bridge handles text only (no images or files)
- One device is shown at a time (input can be mirrored to the others); Apple Silicon only for now

## License

MIT, see [LICENSE](LICENSE). Third-party notices, including the Apache 2.0 text for `adb`, are in [NOTICE](NOTICE). `adb` is Google's tool; it is downloaded at build time, not stored in this repository, and bundled unmodified in release builds.
