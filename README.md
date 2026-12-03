<div align="center">
  <img src="assets/icon/tancarplay_logo.png" alt="TanCarPlay Logo" width="112" />
  <h1>TanCarPlay — Liquid Glass CarPlay for Android</h1>
  <p>
    Aplikasi head-unit & dashboard berkendara bergaya <strong>Apple CarPlay Liquid Glass</strong> berbasis Flutter, dirancang 100% bebas iklan dan dioptimalkan khusus agar berjalan mulus di HP Android kelas menengah (~2019/2020 ke atas).
  </p>
</div>

---

## Tentang Aplikasi

**TanCarPlay** mengubah smartphone atau head-unit Android menjadi tampilan kokpit **Apple CarPlay** modern dengan desain **Liquid Glass & Glass Motion**. Seluruh komponen dibangun secara native-performant dengan **Flutter + Impeller (OpenGLES)** serta jembatan **Kotlin Android Native** untuk kontrol media, notifikasi WhatsApp langsung, navigasi peta 3D vektor gratis, dan asisten suara AI hands-free (**Agnes AI**).

Aplikasi ini dirancang dan diuji langsung pada perangkat kelas menengah 2019 (**Samsung Galaxy A30 — Exynos 7904, Mali-G71 MP2, Android 11**) baik dalam mode **Landscape** maupun **Portrait**, lengkap dengan dukungan layar penuh *edge-to-edge* di belakang kamera poni (*display cutout*).

---

## Fitur Utama

### 1. Apple CarPlay Liquid Glass Dashboard (Landscape & Portrait)
- Tata letak **Split-Screen** otomatis: Peta 3D di kiri/atas, Speedometer GPS, Cuaca & Nama Kecamatan real-time, serta Mini Media Player + Lirik di kanan/bawah.
- **Splash Screen Video Intro** (`assets/media/splash_intro.mp4`) yang otomatis diputar ulang jika aplikasi ditinggalkan ≥ 5 menit di latar belakang tanpa me-refresh status aplikasi.
- **Sticky 4×2 CarPlay App Grid** di tab Menu: terkunci rapi bila ≤ 8 aplikasi dan otomatis mengaktifkan *1-row snapping scroll* saat jumlah aplikasi bertambah.
- Pilihan preset performa **Liquid Glass** & **Smooth 60fps** serta 4 preset **Ambient Wallpaper** (termasuk warna dinamis mengikuti album yang sedang diputar).

### 2. Peta 3D Vektor Gratis & Navigasi (MapLibre + OpenFreeMap + OSRM)
- Menggunakan **MapLibre GL Native (`SurfaceView`)** + tile vektor gratis **OpenFreeMap** (*Fiord* Dark Mode & *Liberty* 3D Buildings Day Mode) — **tanpa API key**.
- Label nama jalan tetap tegak terbaca saat mode **Heading-Up** dan kemiringan **3D Tilt**.
- Transisi mulus **Dashboard ↔ Peta Fullscreen** tanpa reload peta, dengan *vanishing point* otomatis terpusat via `updateContentInsets`.
- Pencarian tujuan (Nominatim), kalkulasi rute jalan raya (**OSRM**), dan deteksi otomatis nama **Kecamatan** Indonesia berdasarkan GPS real-time.

### 3. Kontrol Musik Android MediaSession (0% Iklan)
- Terhubung langsung ke `MediaSessionManager` Android untuk mengontrol pemutar musik apa pun yang sedang aktif di HP (**Spotify, YouTube Music, Apple Music, pemutar MP3/FLAC lokal**).
- Menampilkan cover album asli (dengan *smart caching* di sisi Kotlin agar hemat memori & bebas GC stutter), progres waktu real-time, serta daftar antrean lagu asli (`MediaController.queue`).

### 4. Live Synced Karaoke Lyrics (LRCLIB)
- Mengambil lirik tersinkronisasi (`.lrc`) otomatis dari **LRCLIB** lengkap dengan efek sapuan karaoke per karakter ala **Apple Music Sing**.
- Tampilan 3 baris *frameless* di Dashboard dan layar penuh *auto-center* di tab Musik, dilengkapi pemilih multi-versi lirik serta *Quick Sync Offset* (`-0.5s` / `+0.5s`) yang tersimpan per lagu.

### 5. Agnes AI Voice Co-Pilot (Hands-Free)
- Tombol mengapung magnetik (*4-edge snap*) yang bisa digeser ke tepi kanan, kiri, atas, atau bawah layar.
- Mendukung input suara **Google Voice** (dengan fallback otomatis ke `GoogleRecognitionService`) dan keluaran suara **Google Text-to-Speech Bahasa Indonesia** natural dengan *AudioFocus ducking* (musik mengecil otomatis saat Agnes berbicara).
- Mendukung model **`agnes-3.0-flash`** & **`agnes-2.5-flash`** (`apihub.agnes-ai.com/v1`) dan mampu mengeksekusi aksi CarPlay secara langsung via suara:
  - Ganti lagu, lagu sebelumnya, jeda, atau lanjutkan musik.
  - Navigasi langsung ke tujuan tertentu & ubah tema peta gelap/terang.
  - Pindah antar tab (Dashboard, Peta, Musik, Telepon, WhatsApp, YouTube, Menu).
  - Cek waktu real-time & prakiraan cuaca langsung (**Open-Meteo**) untuk lokasi saat ini maupun kota mana saja.

### 6. WhatsApp CarPlay Native & YouTube Embedded
- **WhatsApp CarPlay**: menangkap pesan masuk WhatsApp & WhatsApp Business secara live melalui `NotificationListenerService`, menampilkan banner notifikasi CarPlay mengapung, membacakan pesan lewat **Google TTS**, serta membalas langsung menggunakan **balasan cepat, ketikan, atau suara Google Voice** via Android `RemoteInput`.
- **YouTube Embedded**: pemutar YouTube terintegrasi langsung di dalam antarmuka CarPlay (`webview_flutter`) lengkap dengan tombol pintasan Beranda, Musik, Podcast, dan Berita.

---

## Minimum & Recommended Requirements

| Komponen | Minimum Requirement | Recommended Requirement |
| :--- | :--- | :--- |
| **Sistem Operasi** | **Android 7.0 (Nougat / API 24)** | **Android 10 (API 29) – Android 15** |
| **Arsitektur CPU** | ARM64 (`arm64-v8a`) — Quad-core 1.6 GHz+ | Octa-core 1.8 GHz+ (Exynos 7904 / Snapdragon 636 / Helio G70 ke atas) |
| **RAM** | **3 GB RAM** | **4 GB RAM atau lebih** |
| **GPU** | OpenGL ES 3.0 (Mali-G71 / Adreno 509 ke atas) | OpenGL ES 3.2 / Vulkan compatible GPU |
| **Penyimpanan Kosong** | **~150 MB** (APK + cache tile peta vektor) | **300 MB+** |
| **Koneksi Internet** | 4G / Wi-Fi (untuk peta vektor, routing, lirik, cuaca, YouTube, & Agnes AI) | 4G stabil / 5G |
| **Sensor & Layanan** | GPS aktif, Mikrofon, **Google App** (Google Voice) & **Speech Recognition & Synthesis from Google** (Google TTS) | Sama + *Notification Access* aktif untuk MediaSession & WhatsApp CarPlay |

> **Catatan Performa:** Aplikasi sudah teruji berjalan mulus di **Samsung Galaxy A30** (Exynos 7904, 4 GB RAM, Mali-G71 MP2, Android 11). Untuk perangkat dengan GPU lebih rendah, aktifkan preset **Smooth 60fps** di tab **Menu**.

---

## Izin Android yang Digunakan

- **Lokasi (`ACCESS_FINE_LOCATION` / `ACCESS_COARSE_LOCATION`)** — Posisi kendaraan di peta 3D, speedometer GPS, routing, cuaca, dan nama Kecamatan.
- **Mikrofon (`RECORD_AUDIO`)** — Perintah suara Agnes AI & balasan suara WhatsApp.
- **Akses Notifikasi (`BIND_NOTIFICATION_LISTENER_SERVICE`)** — Opsional namun sangat disarankan untuk kontrol musik **Android MediaSession** (Spotify/YT Music/dll.) dan **WhatsApp CarPlay** (*live banner* & balas langsung via `RemoteInput`).
- **Internet & Wake Lock (`INTERNET`, `WAKE_LOCK`)** — Memuat peta vektor, lirik, cuaca, YouTube, Agnes AI, serta menjaga layar tetap menyala saat berkendara.

---

## Arsitektur & Teknologi

- **UI & Engine**: Flutter (`3.44+` / Dart `3.12+`) dengan Impeller OpenGLES.
- **Native Android Bridge (Kotlin)**:
  - `com.tancarplay/media` — `MediaSessionManager`, antrean lagu, & cache cover album.
  - `com.tancarplay/voice` — Google Voice (`RecognizerIntent` + `GoogleRecognitionService`) & Google TTS (`com.google.android.tts`).
  - `com.tancarplay/whatsapp` — `CarPlayMediaNotificationListener` + balasan langsung `RemoteInput`.
- **Peta & Lokasi**: `maplibre_gl`, `geolocator`, OpenFreeMap, OSRM, Nominatim, Open-Meteo.
- **Media, Web & Lirik**: `video_player`, `webview_flutter`, LRCLIB API.

---

## Panduan Setup & Build dari Source

### Prasyarat Developer
- Flutter SDK `>= 3.44` (Dart `>= 3.12.2`)
- Android SDK (API 24+ / Java 17)

### Langkah Instalasi
1. **Clone repository:**
   ```bash
   git clone https://github.com/fatankhayiss/Tan-CarPlay.git
   cd Tan-CarPlay
   ```
2. **Buat file konfigurasi lokal dari template:**
   ```bash
   cp lib/config/secrets.example.dart lib/config/secrets.local.dart
   ```
3. **Isi API Key Agnes AI** di `lib/config/secrets.local.dart` *(atau isi langsung lewat ikon gembok di dalam aplikasi)*.
   > File `lib/config/secrets.local.dart` otomatis diabaikan oleh `.gitignore` sehingga API key Anda tetap aman dan tidak pernah ter-push ke GitHub.
4. **Install dependencies & jalankan:**
   ```bash
   flutter pub get
   flutter run --release
   ```
5. **Build APK Release (ARM64):**
   ```bash
   flutter build apk --release --target-platform android-arm64
   ```
   Output APK tersedia di `build/app/outputs/flutter-apk/app-release.apk`.

---

## Struktur Proyek Singkat

```text
lib/
├── config/
│   ├── secrets.example.dart      # Template konfigurasi API key (aman di-commit)
│   └── secrets.local.dart        # Konfigurasi lokal (di-ignore .gitignore)
├── services/
│   ├── agnes_ai_service.dart     # Klien Agnes AI & eksekutor aksi CarPlay
│   └── lyrics_service.dart       # Fetcher & parser lirik sinkron LRCLIB
├── state/
│   └── carplay_controller.dart   # State global GPS, cuaca, rute, media, WA
├── theme/
│   └── carplay_theme.dart        # Palet warna, tipografi, & preset Liquid Glass
├── views/
│   ├── dashboard_view.dart       # Panel Speedometer, Cuaca, & Mini Media
│   ├── media_view.dart           # Pemutar Media, Antrean, & Lirik Fullscreen
│   ├── phone_view.dart           # Kontak Cepat & Dialer
│   ├── whatsapp_view.dart        # WhatsApp CarPlay (baca & balas via RemoteInput)
│   ├── youtube_view.dart         # YouTube Embedded WebView
│   └── apps_settings_view.dart   # Sticky 4x2 App Grid & Pengaturan Performa
└── widgets/
    ├── agnes_floating_ai.dart    # Orb mengapung 4-tepi & overlay suara Agnes
    ├── album_artwork.dart        # Cover album & equalizer
    ├── carplay_dock.dart         # Apple CarPlay Liquid Glass Dock
    ├── carplay_map_widget.dart   # MapLibre 3D Vector Map & HUD Navigasi
    ├── karaoke_lyrics.dart       # Efek karaoke per huruf & auto-center
    ├── liquid_glass.dart         # Permukaan Liquid Glass & tombol Glass Motion
    └── video_splash_overlay.dart # Splash video intro & auto-replay 5 menit
```
