<div align="center">
  <img src="Docs/media/app-icon.png" alt="Gramgram App Icon" width="128" height="128" />
  <h1>Gramgram for macOS</h1>
  <p>
    <strong>A native Swift 6, SwiftUI &amp; AppKit Telegram client crafted for macOS 26 Tahoe Liquid Glass.</strong>
  </p>
  <p>
    <a href="https://github.com/williamcachamwri/Gramgram/actions/workflows/ci.yml"><img src="https://github.com/williamcachamwri/Gramgram/actions/workflows/ci.yml/badge.svg" alt="CI" /></a>
    <a href="https://github.com/williamcachamwri/Gramgram/actions/workflows/release.yml"><img src="https://github.com/williamcachamwri/Gramgram/actions/workflows/release.yml/badge.svg" alt="Release" /></a>
    <a href="https://www.apple.com/macos/"><img src="https://img.shields.io/badge/macOS-26%20Tahoe-007AFF?style=flat-square&logo=apple&logoColor=white" alt="macOS 26 Tahoe" /></a>
    <a href="https://swift.org"><img src="https://img.shields.io/badge/Swift-6.0-F05138?style=flat-square&logo=swift&logoColor=white" alt="Swift 6.0" /></a>
    <a href="https://core.telegram.org/tdlib"><img src="https://img.shields.io/badge/TDLib-1.8.71-26A5E4?style=flat-square&logo=telegram&logoColor=white" alt="TDLib 1.8.71" /></a>
    <a href="https://sparkle-project.org"><img src="https://img.shields.io/badge/Updates-Sparkle%202-34C759?style=flat-square" alt="Sparkle 2 Auto-Updates" /></a>
    <img src="https://img.shields.io/badge/Version-0.1.0-5856D6?style=flat-square" alt="Version 0.1.0" />
    <a href="LICENSE"><img src="https://img.shields.io/badge/License-MIT-blue?style=flat-square" alt="MIT License" /></a>
  </p>
</div>

---

## Overview

**Gramgram** is a native macOS desktop client for Telegram built from the ground up in **Swift 6**, **SwiftUI**, and **AppKit**, powered directly by **TDLib 1.8.71**.

Rather than wrapping a web view or cross-platform toolkit, Gramgram is engineered to feel like a first-party Apple application—combining the visual language of **Apple Messages** and **Apple Contacts** on **macOS 26 Tahoe** with Telegram's full protocol feature set for high-volume supergroups, forum topics, broadcast channels, stories, and private messaging.

---

## Live Demo

Watch Gramgram in action—featuring live message send throw physics, synchronized native macOS sound cues, Chat Inspector transitions, and GPU particle unsend with smooth row collapse:

<div align="center">
  <a href="https://github.com/williamcachamwri/Gramgram/raw/main/Docs/media/gramgram-showcase.mp4">
    <img src="Docs/media/gramgram-showcase.gif" alt="Gramgram Live Demo (Click for HD MP4 with Audio)" width="100%" />
  </a>
  <p><em>Inline animated preview — <a href="https://github.com/williamcachamwri/Gramgram/raw/main/Docs/media/gramgram-showcase.mp4">watch or download the full HD video with audio (<code>Docs/media/gramgram-showcase.mp4</code>)</a>.</em></p>
</div>

---

## Design Language

Gramgram's interface is modeled after **Apple Messages** and **Apple Contacts** on **macOS 26 Tahoe**, adhering strictly to Apple's **Two-Layer Liquid Glass** architecture:

- **Floating Functional Layer (Liquid Glass):** Real macOS `NSGlassEffectView` / `.glassEffect(...)` materials live exclusively on floating navigation and chrome elements—the inset floating sidebar, Liquid Glass search capsule, top peer identity header pill, floating composer bar, scroll-to-bottom pill, context menu & reaction strip, and inspector surfaces.
- **Content Layer (Calm Semantic Surfaces):** Message bubbles, reply quotes, code blocks, and media mosaics use crisp semantic Light/Dark/High-Contrast fills with zero glass clutter behind readable text, ensuring high legibility across long conversations.
- **Contacts-Inspired Profile & Inspector Chrome:** Both the right-hand **Chat Inspector** and the modal **My Profile** / **Group Member Profile** sheets adopt macOS Contacts' ambient color-sampled header gradient, circular quick-action buttons, grouped metadata cards, and segmented shared media browser.
- **Full Accessibility Adaptation:** Automatically adapts to Light Mode, Dark Mode, **Reduce Motion**, **Reduce Transparency**, **Bold Text**, and **Increase Contrast**.

---

## Showcase

### Conversation Workspace
Floating Liquid Glass sidebar with Stories tray, chat folder pills (`All`, `Unread`, `Personal`), real-time typing indicators, grouped bubbles with reply thumbnails, and floating composer chrome.

![Gramgram Conversation Workspace](Docs/media/chat-workspace.png)

### Chat Inspector & Shared Media
Slide-over inspector with ambient avatar-sampled header tint, member/subscriber counts, boost progress, conversation translation toggle, custom chat backdrops, and tabbed `Media`, `GIFs`, `Files`, `Links`, and `Voice` grids.

![Gramgram Chat Inspector](Docs/media/chat-inspector.png)

### Liquid Glass Search & Compact Avatar Rail
| Liquid Glass Search & Recent Peers | Compact Avatar Rail |
| :---: | :---: |
| ![Liquid Glass Search & Recent Peers](Docs/media/search-recents.png) | ![Compact Avatar Rail](Docs/media/compact-rail.png) |

### Contacts-Style Profile Sheets
Clicking your avatar opens **My Profile**; clicking any member's avatar inside a group opens a full **Contacts-style Peer Profile** with a primary **Send Message** action, call/mute controls, and shared media history.

| My Profile | Group Member Profile |
| :---: | :---: |
| ![My Profile Sheet](Docs/media/my-profile.png) | ![Peer Profile Sheet](Docs/media/peer-profile.png) |

### About Gramgram (`v0.1.0`)
Layered Liquid Glass app icon (`Icon/AppIcon.icon`), version diagnostics, open-source acknowledgments, and built-in **Sparkle 2** automatic updates (`Gramgram → Check for Updates…`).

<div align="center">
  <img src="Docs/media/about-gramgram-v0.1.0.png" alt="About Gramgram v0.1.0" width="520" />
</div>

---

## Key Features & Engineering

- **Direct TDLib 1.8.71 + C++20 Bridge (`CTDesktopBridge`):** Native Swift 6 concurrency over `TDLibFramework.xcframework` with typed transport errors, granular `FileTransferSlot` observation (preventing download progress updates from re-rendering unrelated views), and bounded timeline windows for multi-thousand-member supergroups.
- **120Hz ProMotion Motion & Physics:**
  - `CADisplayLink`-driven critically damped scroll glide synchronized with outgoing message throw animations (full curved throw for normal sends, rapid burst mode for fast consecutive sends, automatic return to curved throw after pause).
  - Synchronized native macOS send sound effects via a 6-voice preloaded audio pool.
  - GPU dust-particle disintegration (`Canvas`) paired with smooth 120fps row-height collapse on single, consecutive, and multi-select message deletions (`Delete for Me` and `Unsend for Everyone`).
- **Progressive Media & Story Streaming:** Custom `AVAssetResourceLoaderDelegate` backed by TDLib `readFilePart` enables instant progressive playback for videos and Stories without waiting for full file downloads.
- **High-Throughput Custom Emoji & Sticker Engine:** Micro-sliced `.tgs` (Lottie), `.webm` (VP9), and `.webp` rendering with zero-stall main-thread decoding and fast disk/memory avatar caching.
- **Full Telegram Feature Coverage:** Multi-account support, Forum Topics with instant cached slice switching, detached historical jump-to-reply with return stack, multi-message selection & batch forwarding/deletion, reaction picker & reaction actor popover, E2EE Secret Chats, Stories, Polls, Drafts, Scheduled & Silent messages, and Voice/Video Calls.

---

## Is It Safe?

**Yes.** Gramgram is designed with strict client-side security and transparency:

1. **Official TDLib Protocol Stack:** All authentication, encryption, networking, and MTProto 2.0 transport are handled directly by Telegram's official **TDLib (1.8.71)**—the same core library used by official Telegram clients.
2. **Direct Connection to Telegram Servers:** Gramgram connects **directly** to Telegram's data centers. There are **no third-party proxy servers, no backend relays, no analytics SDKs, and no telemetry** of any kind.
3. **100% Open-Source Client Code:** Every line of Swift, SwiftUI, AppKit, and C++ bridge code in `Sources/` is readable, auditable, and compiled locally on your Mac.
4. **Local-Only Session & Media Storage:** Your session database, downloaded media, and caches remain strictly on your local Mac inside your user Application Support directory—never uploaded or synced anywhere outside Telegram.
5. **End-to-End Encrypted Secret Chats:** Supports Telegram's E2EE Secret Chats (`createNewSecretChat`) with local key verification and self-destruct timers.
6. **Clean Upstream Verification:** If you optionally keep a read-only `tdesktop/` reference checkout, `run-gramgram.sh` verifies `git -C tdesktop status` is untouched before building.

> **Note:** As with any third-party open-source Telegram client, you are encouraged to review the source code and build from source using your own Telegram `api_id` and `api_hash` (obtainable from [my.telegram.org](https://my.telegram.org)).

---

## Requirements & Build

### Prerequisites
- **macOS 26 (Tahoe)** or later (Apple Silicon recommended)
- **Xcode 26** / Swift 6.0 toolchain
- Prebuilt `TDLibFramework.xcframework` placed at `.Frameworks/TDLibFramework.xcframework`

### Build & Run
```bash
git clone https://github.com/williamcachamwri/Gramgram.git
cd Gramgram
./run-gramgram.sh
```

To stop any running instance:
```bash
./stop-gramgram.sh
```

---

## Keyboard Shortcuts

| Shortcut | Action |
| :--- | :--- |
| `⌘K` | Quick Switcher (Jump to Chat) |
| `⌘N` | New Conversation |
| `⌘F` | Search in Active Conversation |
| `⌘1` – `⌘5` | Switch Sidebar Folder |
| `⌘⌃S` | Toggle Sidebar |
| `⌘⌥I` | Toggle Chat Inspector |
| `⌘↑` | Edit Last Sent Message |
| `⌘,` | Settings |
| `Esc` | Cancel Reply / Edit / Search / Selection |

---

## License & Acknowledgments

- **Gramgram** is licensed under the **[MIT License](LICENSE)**.
- Built on **[TDLib](https://github.com/tdlib/td)** (Boost Software License 1.0) and **[Lottie](https://github.com/airbnb/lottie-ios)** (Apache License 2.0).
- Telegram is a trademark of Telegram FZ-LLC. Gramgram is an independent open-source macOS client and is not affiliated with or endorsed by Telegram FZ-LLC.
