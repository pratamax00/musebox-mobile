# Security Notes — MuseBox Mobile

This repository is **public** so GitHub Actions builds run without private-minute limits. Strict security hygiene is enforced across code, CI, and runtime networking.

---

## 1. Zero Secrets in Repository

- No passwords, API tokens (`mbx_...`), private hostnames, personal LAN/Tailscale IPs, or `.jks` signing keystores are committed to git.
- All server URLs and credentials are entered by the user at runtime and stored locally in Android `SharedPreferences` (sandboxed to `com.pratamax.musebox_mobile`).
- Logout (`Putuskan Koneksi & Keluar`) wipes the stored Bearer token, room/account caches, and local drafts.

---

## 2. Authentication & Token Model

- **Login Akun mode**: Authenticates once against `/api/v1/auth/login`, immediately mints a dedicated device Bearer token (`MuseBox Android APK`) via `/api/v1/auth/tokens`, and discards the password from memory.
- **API Token mode**: Accepts a manually minted `mbx_...` Bearer token that can be revoked anytime from the MuseBox Web dashboard.
- **Secret Vault Protection**: Vault entries with category `secret` are encrypted at rest with **AES-256-GCM** on the MuseBox server; the Android client only displays safe metadata and never requests plaintext secrets.

---

## 3. Recommended Network Transport

| Mode | Security | Notes |
| :--- | :--- | :--- |
| **Tailscale VPN** (Recommended) | End-to-end WireGuard encrypted | Private `100.x.x.x:8105` — server is never exposed to the public internet |
| **Local Wi-Fi (LAN)** | Trusted home network only | Requires `android:usesCleartextTraffic="true"` for `http://192.168.x.x:8105` |
| **HTTPS Domain / Tunnel** | TLS 1.3 encrypted (`https://` + `wss://`) | Recommend gating behind Cloudflare Access or strong owner credentials |

---

## 4. Release APK Keystore Discipline

- Release signing uses a persistent RSA-2048 keystore stored **outside git** and injected into GitHub Actions exclusively through **GitHub Repository Secrets**:
  - `KEYSTORE_BASE64`
  - `KEYSTORE_PASSWORD`
  - `KEY_ALIAS` (default: `musebox`)
  - `KEY_PASSWORD` (defaults to `KEYSTORE_PASSWORD`)
- Never commit `*.jks`, `*.keystore`, or `key.properties` to the repository.
