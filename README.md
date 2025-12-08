# Gramgram for macOS

**Gramgram** is a native **Swift 6 + SwiftUI + macOS 26 Tahoe Liquid Glass** desktop experience built over an untouched, macOS-focused sparse checkout of [`telegramdesktop/tdesktop`](https://github.com/telegramdesktop/tdesktop).

## Architecture Highlights

1. **Sparse macOS-Only Upstream Checkout (`tdesktop/`)**
   - Uses `git sparse-checkout` (`--filter=blob:none --depth 1`) to pull **only** the macOS platform layer (`Telegram/SourceFiles/platform/mac`) and untouched C++20 backend modules (`mtproto`, `api`, `data`, `core`, `storage`, `main`, `tde2e`) — ~12 MB on disk instead of 55+ GB of cross-platform Windows/Linux dependencies.
   - **Zero backend mutations**: `git -C tdesktop status` is verified clean on every launch via `run-gramgram.sh`.

2. **C++20 / Swift 6 Interop (`CTDesktopBridge` → `Gramgram`)**
   - `Sources/CTDesktopBridge` inspects `Telegram/SourceFiles/config.h` constants (`LocalEncryptIterCount`, `LocalEncryptSaltSize`, `AutoSearchTimeout`, `cGUIDStr()`), verifies upstream module integrity, checks read-only presence of macOS `tdata`, and dynamically binds `libtdjson.dylib` via `dlopen` when installed.
   - `DefaultTelegramBackendClient` + `@MainActor @Observable GramgramStore` maintain strict **Model → Client → Store → View** separation with typed throws (`throws(BackendTransportError)`) and zero network/decoding work inside SwiftUI view bodies.

3. **Authentic macOS 26 Liquid Glass (Zero AI Slop)**
   - **Two-Layer Discipline**: Liquid Glass (`GlassEffectContainer`, `.glassEffect`, `.buttonStyle(.glass)` / `.buttonStyle(.glassProminent)`, `.scrollEdgeEffectStyle(.soft, for: [.top, .bottom])`, `.backgroundExtensionEffect()`, `ToolbarSpacer`) lives strictly on the floating functional layer (sidebar filter rail, unified toolbar, pinned/search bars, morphing floating composer, and hover quick-react controls).
   - **Content Layer Restraint**: Conversation bubbles use semantic Light/Dark/Increased-Contrast fills, base-4/base-8 spacing (`4, 8, 12, 16, 20, 24, 32`), 5 semantic SF Pro / SF Mono type roles, `Canvas`-rendered voice waveforms, and rubber-banded physical drag-to-reply (`constant = 0.55`) with critically damped springs (`response = 0.30s, dampingFraction = 1.0`).
   - **Full Accessibility**: Adapts automatically to Light Mode, Dark Mode, Reduce Motion, Reduce Transparency, Bold Text, and Increase Contrast.

4. **Layered Liquid Glass App Icon (`Design/gramgram-icon/`)**
   - Authored with `app-icon-skill` as three G1-continuous editable SVG layers (`echo glider`, `origami keel`, `primary glider`) inside `Gramgram.icon` and rendered through Xcode 26's `ictool` across `Default`, `Dark`, `ClearLight`, `ClearDark`, `TintedLight`, and `TintedDark`.

## Build & Run

```bash
./run-gramgram.sh
```

To stop running instances:

```bash
./stop-gramgram.sh
```

## macOS Keyboard Shortcuts

| Shortcut | Action |
|---|---|
| `⌘K` | Quick Switcher (Jump to Chat) |
| `⌘N` | New Conversation |
| `⌘F` | Search in Active Conversation |
| `⌘1` – `⌘5` | Switch Sidebar Folder |
| `⌘⌃S` | Toggle Sidebar |
| `⌘⌥I` | Toggle Conversation Inspector |
| `⌘↑` | Edit Last Sent Message |
| `⌘Z` | Undo Message Deletion |
| `⌘,` | Settings (Live API Bridge, Appearance, Backend Integrity) |
| `Esc` | Cancel Reply / Edit / In-Chat Search |
