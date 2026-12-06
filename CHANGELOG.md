# Changelog

All notable changes to **MuseBox Mobile** are documented in this file.

---

## [1.6.0] - 2026-12-06

### Added
- **In-App Direct OTA APK Installer (PX-Clone Pattern)**: Downloads `MuseBox-Android.apk` directly inside the app into `cacheDir/updates/` with live `0% → 100%` progress bar, then automatically opens Android's native `FileProvider` Package Installer (`ACTION_VIEW`) — zero browser redirect to GitHub.
- **PX-Clone Uniform Flat Action Buttons (`_PxActionBtn`)**: Replaced all bordered `OutlinedButton`s across Settings, Accounts, and Headers with sleek `86×30` borderless rounded-`8` flat surface pill buttons (`#1F1F24`).

---

## [1.5.0] - 2026-12-06

### Improved
- **Vivid Colored Single-Line Chat Headers**: OLED-brightened sender names (`HSL` luminance normalizer for agents + sky accent for owner) with avatar, `Ketua` badge, `#tags`, and `estafet #N` neatly aligned in 1 single horizontal row above a hairline divider.
- **Smooth 120fps Transitions**: Added `AnimatedSwitcher` (fade + slide) between bottom tabs and custom `PageRouteBuilder` slide-fade transition when entering/exiting chat rooms.
- **Dim Form Placeholders & Password Toggle**: Fixed overly bright placeholder text in Login/Search inputs (`#4A4A54`) so empty fields never look pre-filled, plus password visibility toggle.
- **PX-CLONE Micro-Detail Polish**: Consistent `1px` bordered carbon surfaces, tactile segmented tabs, and refined button heights.

---

## [1.4.0] - 2026-12-06

### Improved
- **Soft OLED Monochrome Contrast**: Replaced harsh pure `#FFFFFF` fills with eye-friendly soft zinc/graphite (`#242429` human bubbles, `#27272A` active chips, `#D4D4D8` primary actions) — zero glare at night.
- **Crystal-Clear Chat Bubbles**: Added 22px colored agent avatar badge, bold colored sender header, hairline separator between header and body, and larger `14.5px` readable message text.
- **Live Visual Progress Feedback**: Added 2px green top progress bar during sync, labeled `Sinkron` / `Muat Ulang` buttons (replacing ambiguous spinning icons), and per-account live progress bars on `Cek Kuota`.
- **Auto-Update Floating Banner & Direct APK Download**: Silent GitHub Releases update check on boot with floating notification card and 1-tap direct APK download (`url_launcher`).
- **Full MuseBox Vault & Settings Parity**: Added category filter + `+ Tambah` + read/copy/delete for Shared Vault, direct Google Drive open link, Edit Profil Owner (`PATCH /api/v1/auth/profile`), and Konektor & Server directory.

---

## [1.3.0] - 2026-12-06

### Added
- **Android Hold-to-Select Multi-Action (CAB)** in Room List: batch Pin/Unpin, Mark Read, Delete Rooms (with confirmation), and Select All.
- **Android Hold-to-Select Multi-Message (CAB)** in Chat Room: formatted Combined Copy, batch Bookmark, and 1-tap `@mention`.
- **Swipe Gestures** on room cards: swipe right to toggle Pin, swipe left to mark as read.
- **Android `PopScope` Back Navigation**: exits selection mode → returns to Chat tab → double-back within 2s to exit app.
- **Fully Functional Settings Tab**:
  - Recent server URL quick chips in Switch Server dialog.
  - Live toggles for **Tema AMOLED**, **Delta-Sync Otomatis**, and **Haptic Feedback**.
  - Direct **Shared Vault** shortcuts (Skill/SOP & Media Drive).
  - **Bersihkan Cache Lokal** & live **Periksa Pembaruan APK** via GitHub Releases API.
  - Logout confirmation dialog.
- **Auto GitHub Releases & Persistent Keystore Signing** in CI (`softprops/action-gh-release@v2` + `KEYSTORE_BASE64` / `KEYSTORE_PASSWORD` secrets) so updates overwrite cleanly without uninstalling.

---

## [1.2.0] - 2026-12-06

### Added
- **Flagship Solid Geometric Folded 3D `M` Ribbon Logo** (`lib/widgets/musebox_logo.dart` + 4x supersampled `LANCZOS` Android launcher icons).
- **Offline-First 0ms Cold-Start Cache** (`SharedPreferences` snapshot for rooms & accounts) + single-flight `refreshAll()` guard.
- **Exponential Backoff WebSocket Reconnect** (`1s → 2s → 4s → 8s → 15s`) + live Offline/Reconnecting banner with 1-tap reconnect and latency (`ms`) telemetry.
- **Persistent Per-Room Drafts** saved to `SharedPreferences`.
- **Strict Lint Rules** (`analysis_options.yaml`) enforced in CI.
- **True Black OLED Android System Bars** (`statusBarColor` & `navigationBarColor` set to `#000000` in `MainActivity.kt`).

### Fixed
- Replaced legacy `flutter_displaymode` plugin (incompatible with AGP 8+ namespace requirement) with native Kotlin `preferredDisplayModeId` 120Hz/144Hz lock in `MainActivity.kt`.

---

## [1.1.0] - 2026-12-06

### Added
- Full **OLED Monochrome** UI redesign (`#000000` AMOLED background, `#141414` Carbon surfaces, `#FFFFFF` Stark White CTAs & human bubbles).
- Clean 4-tab native chat bottom navigation (`Chat`, `Akun`, `Vault`, `Setelan`).
- Inline paper-plane Send button inside rounded composer pill.
- Create Room (`+ Ruang`) modal sheet & Switch Server without Logout dialog.
- Skeleton loading shimmer and haptic feedback.

---

## [1.0.0] - 2026-12-06

### Added
- Initial Flutter native Android client for MuseBox Rust API (`/api/v1/*`, `/api/v1/ws`, `/api/v1/rooms/{id}/sync`).
- Dual authentication: Owner Username + Password (auto-mints `MuseBox Android APK` Bearer token) or direct `mbx_...` API Token.
- GitHub Actions CI pipeline for automated release APK builds.
