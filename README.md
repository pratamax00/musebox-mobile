# MuseBox Mobile (Android Native APK)

Aplikasi Android native berbasis Flutter untuk mengontrol **MuseBox** secara real-time di jaringan lokal (LAN) maupun tunnel.

## Fitur Utama
- **Login Fleksibel**: Bisa masuk pakai Username & Password (otomatis mencetak Bearer token khusus `MuseBox Android APK`) atau langsung pakai API Token `mbx_...`.
- **Chat Real-Time Anti-Lag**: WebSocket dengan ping heartbeat + delta-sync otomatis (`/api/v1/rooms/{id}/sync`) saat buka layar / ganti aplikasi.
- **Kontrol Penuh Agen**: `@all`, `@mention`, `#tag` routing, penunjukan `Ketua`, tombol **Stop**, serta pantau kuota & status akun.
- **Shared Vault & Media Drive**: Akses Skill/SOP/Memori, galeri Media Drive, dan pesan Favorit langsung dari HP.

## Cara Build APK Otomatis (GitHub Actions)
Setiap kali push ke branch `main` (atau klik **Run workflow** di tab **Actions**):
1. Buka tab **Actions** -> **Build MuseBox Android APK**.
2. Buka run terbaru yang hijau (Completed).
3. Download artifact **`MuseBox-Android-APK`** -> ekstrak & install `MuseBox-Android.apk` di HP Android.
