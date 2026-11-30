# Idlix for iOS & macOS

[![Platform](https://img.shields.io/badge/Platform-iOS%20%7C%20macOS-000000?logo=apple)](https://developer.apple.com/)
[![Language](https://img.shields.io/badge/Swift-5-F05138?logo=swift&logoColor=white)](https://swift.org/)
[![UI](https://img.shields.io/badge/UI-SwiftUI-0A84FF?logo=swift&logoColor=white)](https://developer.apple.com/xcode/swiftui/)
[![Version](https://img.shields.io/badge/Version-1.0.4-yellow)](#)

<p align="center">
  <img src="https://cdn.abdilah.id/uploads/idlix-apple.png">
</p>

<p align="center">
  <a href="https://saweria.co/everydaysammmy" target="_blank">
    <img src="https://img.shields.io/badge/☕_Buy_Me_a_Coffee-Saweria-faad14?style=for-the-badge" alt="Buy Me a Coffee (Saweria)" />
  </a>
</p>

> ☕ **Dukungan & Kontribusi:** Suka dengan proyek ini? Anda dapat mendukung pengembangan aplikasi ini melalui [**Saweria: Buy me a coffee**](https://saweria.co/everydaysammmy).

Aplikasi klien **IDLIX** native untuk **iPhone/iPad (iOS)** dan **Mac (macOS)** yang dibangun menggunakan **Swift** dan **SwiftUI** tanpa dependensi pihak ketiga (*zero external dependencies*).

> **Parent Repository:** Repository ini merupakan hasil **porting** ke platform iOS dari Parent Repository versi Android TV & Mobile: **[samdgea/idlix-androidtv](https://github.com/samdgea/idlix-androidtv)**.

---

## Fitur Utama

- **Eksplorasi Katalog Lengkap**
  - **iOS**: Navigasi 5 tab utama (**Home**, **Movies**, **Series**, **Search**, dan **Library**).
  - **macOS**: Navigasi sidebar native (`NavigationSplitView`) dengan grid responsif, efek hover desktop, tombol refresh (`⌘R`), serta jendela **Settings** (`⌘,`).
  - Halaman detail film & serial lengkap dengan informasi episode, sinopsis, rating, dan pemilih subtitle.
- **Pemutar Video Native (`AVFoundation` / `AVKit`)**
  - **Local HLS Reverse Proxy Server (`LocalHlsServer`)** menggunakan framework `Network` untuk menangani streaming HLS secara lokal dengan header, origin, dan cookie yang konsisten.
  - **Picture-in-Picture (PiP)** lengkap dengan dukungan tampilan subtitle WebVTT saat mode PiP aktif (iOS & macOS).
  - **Kontrol Gestur (iOS)**: double-tap kiri/kanan untuk seek `-10 detik` / `+10 detik`, gestur vertikal di sisi kiri untuk kecerahan (*brightness*), dan sisi kanan untuk volume.
  - **Kontrol Desktop & Pintasan Keyboard (macOS)**: auto-hide HUD saat kursor bergerak, kontrol volume inline, double-click untuk fullscreen native macOS, serta pintasan keyboard `Space` (Play/Pause), `←`/`→` (Seek ±10d), `↑`/`↓` (Volume), `M` (Mute), `F` (Fullscreen), `P` (PiP), `C` (Subtitle), dan `Esc` (Keluar Fullscreen / Tutup Player).
  - Mendukung orientasi **Portrait & Landscape** (iPhone) serta pemutaran audio di latar belakang (*background audio*).
  - Penanganan verifikasi **Cloudflare Turnstile** langsung di dalam aplikasi (`TurnstileVerificationSheet`) saat dibutuhkan oleh stream.
- **Subtitle & Kustomisasi Tampilan**
  - Integrasi **SubDL** untuk pencarian subtitle pihak ketiga, mendukung mode **API Key Default** maupun **Custom API Key (BYOK)** yang disimpan aman di iOS Keychain.
  - Kustomisasi tampilan player & subtitle dengan **Live Mini-Preview 16:9** (warna latar belakang player, ukuran teks, warna teks, warna kotak subtitle, serta editor posisi subtitle interaktif).
- **Library: Riwayat Tontonan & Unduhan Offline**
  - **Watch History**: menyimpan progres tontonan secara lokal untuk melanjutkan pemutaran dengan cepat.
  - **Offline Downloads**: mengunduh playlist & segmen HLS (`DownloadManager` & `HlsPlaylistParser`) untuk ditonton tanpa koneksi internet.
- **Manajemen Akun & Sesi**
  - Mendukung mode **Guest** maupun login akun **IDLIX** dengan penyimpanan kredensial aman menggunakan **iOS Keychain**.
  - Penanganan batas perangkat aktif (*device limit*) dengan opsi mengganti sesi perangkat yang sedang aktif.
- **Jaringan & DNS-over-HTTPS (DoH)**
  - Resolver **DoH** bawaan dengan pilihan **Google DNS**, **Cloudflare 1.1.1.1**, **AdGuard DNS**, atau **System Default**, dilengkapi cache DNS dan *circuit breaker*.
  - Mendukung pengaturan URL server kustom dan uji koneksi langsung dari halaman **Settings**.
- **Dukungan Multibahasa**
  - Tersedia dalam **Bahasa Indonesia (`id`)** dan **Bahasa Inggris (`en`)**.

---

## Teknologi & Arsitektur

Proyek ini dibangun 100% menggunakan framework bawaan Apple:

- **UI**: `SwiftUI`, `UIKit` (iOS), `AppKit` (macOS)
- **Media & Streaming**: `AVFoundation`, `AVKit`, `Network` (`NWListener`)
- **Keamanan & Penyimpanan**: `Security` (Keychain), `UserDefaults`, `FileManager`
- **Web & Concurrency**: `WebKit`, `Combine`, Swift Concurrency (`async/await`, `actor`)

### Struktur Direktori

```text
.
├── IdlixMobile.xcodeproj          # Proyek Xcode (Scheme & Target: IdlixMobile)
├── IdlixMobile/
│   ├── App/                       # Entry point aplikasi (IdlixMobileApp, AppDelegate)
│   ├── Core/
│   │   ├── Models/                # Model data (Movie, Series, Playback, Subtitle, Auth, Download, WatchHistory)
│   │   ├── Network/               # ApiClient, DoHResolver, LocalHlsServer, IdlixRepository, SubdlClient, AuthRepository
│   │   ├── Storage/               # KeychainHelper, AuthSessionStore, DownloadStore, WatchHistoryStore, PlayerAppearanceStore
│   │   └── Utils/                 # CachedAsyncImage, ColorMath, L10n, LocaleHelper
│   ├── Features/
│   │   ├── Account/               # Login, profil, dan manajemen sesi akun
│   │   ├── Detail/                # Halaman detail konten & pemilih subtitle
│   │   ├── Download/              # Pengelola unduhan HLS & parser playlist
│   │   ├── Home/                  # Halaman beranda & kartu konten
│   │   ├── Library/               # Riwayat tontonan & daftar unduhan offline
│   │   ├── Movies/                # Katalog film
│   │   ├── Navigation/            # MainTabView
│   │   ├── Player/                # Video player, PiP, subtitle overlay/parser, kontrol gestur, Turnstile
│   │   ├── Search/                # Pencarian konten
│   │   ├── Series/                # Katalog serial TV
│   │   └── Settings/              # Pengaturan DNS, server, SubDL BYOK, dan tampilan subtitle
│   ├── Resources/                 # Assets.xcassets & file lokalisasi (en, id, Localizable.xcstrings)
│   └── Info.plist
└── IdlixMobileTests/              # Unit tests (Auth, Playback, Subtitle CueRepositioner, Appearance, SafeBounds)
```

---

## Prasyarat & Cara Build

### Prasyarat
- **macOS 14.0+** dengan **Xcode** yang mendukung iOS & macOS SDK (`IPHONEOS_DEPLOYMENT_TARGET = 26.0`, `MACOSX_DEPLOYMENT_TARGET = 14.0`, Swift 5).
- Perangkat iPhone, iOS Simulator, atau Mac (Apple Silicon & Intel Universal).

### Menjalankan via Xcode
1. Clone repository ini:
   ```bash
   git clone https://github.com/samdgea/Idlix-for-iOS.git
   cd Idlix-for-iOS
   ```
2. Buka proyek di Xcode:
   ```bash
   open IdlixMobile.xcodeproj
   ```
3. Pilih scheme sesuai target:
   - **`IdlixMobile`** untuk iOS (iPhone / iOS Simulator).
   - **`IdlixMac`** untuk macOS (menghasilkan aplikasi native **`Idlix.app`**).
4. (Opsional untuk perangkat fisik / distribusi) Masuk ke tab **Signing & Capabilities** pada target terkait, lalu pilih **Development Team** Anda dan sesuaikan **Bundle Identifier** bila diperlukan (iOS: `com.idlix.mobile.ios`, macOS: `com.idlix.mobile.macos`).
5. Tekan **`⌘ + R`** untuk build dan menjalankan aplikasi.

### Build via Command Line (`xcodebuild`)

**macOS (`.app` Universal arm64 + x86_64):**
```bash
xcodebuild \
  -project IdlixMobile.xcodeproj \
  -scheme IdlixMac \
  -configuration Release \
  -destination 'platform=macOS' \
  -derivedDataPath ./DerivedData \
  CODE_SIGN_STYLE=Manual CODE_SIGN_IDENTITY="-" DEVELOPMENT_TEAM="" \
  build

# Salin hasil Idlix.app ke dist/Idlix.app
mkdir -p dist && rm -rf dist/Idlix.app
ditto DerivedData/Build/Products/Release/Idlix.app dist/Idlix.app
```

**iOS Simulator:**
```bash
xcodebuild \
  -project IdlixMobile.xcodeproj \
  -scheme IdlixMobile \
  -configuration Debug \
  -destination 'generic/platform=iOS Simulator' \
  build
```

---

## Pengujian (Unit Tests)

Direktori `IdlixMobileTests/` mencakup beberapa kontrak dan pengujian unit untuk komponen inti:
- `AuthContractTests.swift` — kontrak autentikasi dan manajemen sesi.
- `Z3PlaybackContractTests.swift` — kontrak resolusi playback.
- `CueRepositionerTests.swift` — logika reposisi cue subtitle.
- `PlayerAppearanceStoreTests.swift` — persistensi pengaturan tampilan player & subtitle.
- `SafeBoundsTests.swift` — validasi batas aman posisi overlay subtitle.

---

## Kredit & Parent Repository

Aplikasi ini adalah hasil porting dari proyek induk versi Android TV & Mobile:
- **Parent Repository (Android TV & Mobile)**: [https://github.com/samdgea/idlix-androidtv](https://github.com/samdgea/idlix-androidtv)

---

## Disclaimer

Repository ini dibuat sebagai proyek porting klien iOS untuk tujuan pembelajaran dan penggunaan pribadi. Proyek ini tidak berafiliasi secara resmi dengan layanan penyedia konten mana pun.
