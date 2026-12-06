# MuseBox Mobile

Native Android client for **MuseBox** — a multi-account AI agent command hub powered by a Rust (`Axum` + `Tokio` + `PostgreSQL`) backend. Designed with a **True AMOLED OLED Monochrome** interface and native **120Hz/144Hz** high refresh rate rendering.

---

## Architecture Overview

```mermaid
flowchart LR
    APK["MuseBox Android APK\n(Flutter + Kotlin 120Hz)"] -- "REST /api/v1/*\nDelta-Sync /sync" --> API["MuseBox Server\n(Rust Axum Binary)"]
    APK <-- "WebSocket /api/v1/ws\n20s Heartbeat + Backoff" --> API
    API --> DB[("PostgreSQL\nEncrypted Vault")]
    API --> GDrive["Google Drive\n(rclone Media Vault)"]
    API --> CDP["Chrome CDP Engine\n(2-Tab Queue + 5m Auto-Sleep)"]
```

---

## Key Features

- **True AMOLED OLED Monochrome UI**: Pure `#000000` background, Carbon `#141414` surfaces, Stark White `#FFFFFF` CTAs, and micro semantic indicators (`#22C55E` live, `#F59E0B` warning/lead, `#EF4444` stop/destructive), with optional Light mode toggle.
- **120fps Native Android Performance**:
  - Native Kotlin `preferredDisplayModeId` lock in `MainActivity.kt` for 120Hz/144Hz displays.
  - Edge-to-edge true black Android status & navigation bars.
  - `RepaintBoundary` per message/card, `BouncingScrollPhysics`, and lightweight skeleton loading.
- **Android-Native Navigation & Gestures**:
  - **Hold-to-Select** multi-action Contextual Action Bar on both Room List (Pin, Mark Read, Delete, Select All) and Chat Messages (Combined Copy, Bookmark, `@mention`).
  - **Swipe Gestures** on room cards (swipe right to pin, swipe left to mark read).
  - **Smart Back Navigation (`PopScope`)**: exits selection mode → returns to Chat tab → double-back within 2s to exit.
- **Offline-First Sync Engine**:
  - Instant `0ms` cold-start room & account cache via `SharedPreferences`.
  - Exponential backoff WebSocket reconnect (`1s → 2s → 4s → 8s → 15s`) + `/api/v1/rooms/{id}/sync` delta-sync on app resume.
  - Persistent per-room message drafts.
- **Flexible Networking**:
  - Works seamlessly over **Tailscale VPN** (recommended), **Local Wi-Fi (LAN)**, or **HTTPS reverse proxy / tunnel**.
  - 1-tap **Switch Server without Logout** with saved recent server URLs.
- **Full Command Hub Control**:
  - Create rooms (`+ Ruang`), assign `Ketua`, summon `@all` / `@slug` / `#tag`, `/slash` quick prompt chips, emergency `Stop`, quota monitoring, Google Drive media links, and Shared Vault inspection.

---

## Download & Install

1. Open **[Releases](https://github.com/pratamax00/musebox-mobile/releases/latest)**.
2. Download **`MuseBox-Android.apk`** directly (no `.zip` extraction required).
3. Install on Android (allow *Install unknown apps* if prompted).
4. Enter your MuseBox server URL (e.g., Tailscale `http://100.x.x.x:8105`, LAN `http://192.168.x.x:8105`, or `https://...`) and sign in with owner credentials or a Bearer token (`mbx_...`).

---

## Project Structure

```text
musebox-mobile/
├── .github/workflows/
│   └── build-apk.yml          # CI: 4x icon render, Kotlin 120Hz, keystore signing, GitHub Release
├── lib/
│   ├── main.dart              # App entry, OLED/Light themes, splash screen
│   ├── models.dart            # Strongly typed DTOs (Room, Message, Account, Vault, Media, Bookmark)
│   ├── api_client.dart        # REST/WS client, offline cache, backoff reconnect, persistent drafts
│   ├── widgets/
│   │   └── musebox_logo.dart  # Solid geometric folded 3D M-ribbon vector mark
│   └── screens/
│       ├── setup_screen.dart  # Login Akun / API Token setup
│       ├── home_shell.dart    # 4-tab shell (Chat, Akun, Vault, Setelan) + Android CAB & swipes
│       └── chat_room_screen.dart # Live chat room, multi-select CAB, delta-sync, quick chips
├── analysis_options.yaml      # Strict Flutter lint rules enforced in CI
├── CHANGELOG.md               # Version history
├── DESIGN.md                  # OLED Monochrome design system specification
└── SECURITY_NOTES.md          # Security model, token handling & keystore signing guide
```

---

## CI/CD & Persistent Release Keystore

Every push to `main` runs **1 single workflow** ([build-apk.yml](.github/workflows/build-apk.yml)) that:
1. Generates clean Android Gradle scaffolding (`flutter create --platforms=android`).
2. Renders 4x supersampled anti-aliased launcher icons (`ic_launcher.png`).
3. Patches `AndroidManifest.xml` (cleartext LAN support + app label `MuseBox`) and `MainActivity.kt` (native 120Hz lock + black OLED bars).
4. Signs the release APK with a persistent keystore when repository secrets are configured (`KEYSTORE_BASE64`, `KEYSTORE_PASSWORD`, optional `KEY_ALIAS` and `KEY_PASSWORD`).
5. Runs `flutter analyze --no-fatal-infos` and `flutter build apk --release`.
6. Publishes `MuseBox-Android.apk` to **GitHub Releases** and uploads a 30-day CI artifact.
