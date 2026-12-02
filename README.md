# Surplus Share — Don't Waste Your Food

**Surplus Share** adalah aplikasi mobile berbasis Flutter untuk menyelamatkan makanan surplus layak konsumsi dari restoran, hotel, katering, dan bakery melalui **dua jalur distribusi terintegrasi**:

1. **Mode Diskon Surplus** (*Flash Sale* & *Surprise Bag* dengan diskon 10%–90%) bagi konsumen umum, terintegrasi dengan **Xendit Payment Session WebView**.
2. **Mode Donasi Gratis Terverifikasi** khusus bagi panti asuhan, yayasan sosial, dan komunitas terverifikasi (KYC), lengkap dengan **jaringan relawan distribusi** (*volunteer*) dari titik toko hingga titik panti penerima.

---

## Fitur Utama

### 1. Dual-Channel Surplus Listing & Keamanan Pangan

- **Publikasi Dua Jalur + Foto Wajib**: Mitra (`donorPartner`) dapat mengunggah stok sebagai **Mode Diskon** (*Flash Sale* / *Surprise Bag*) maupun langsung sebagai **Donasi Gratis**. Foto produk **wajib** diunggah melalui alur 2-tahap ke **Cloudflare R2** (presigned `PUT`).
- **Timer Stok Fleksibel**: Mitra dapat mengatur durasi pengambilan secara fleksibel melalui preset cepat (`30 mnt`–`12 jam`), penyesuaian `-15/+15 mnt`, pemilih jam berakhir WIB (`TimePicker`), serta live preview waktu berakhir.
- **Konversi ke Donasi**: Stok diskon yang belum terjual dapat dialihkan satu klik (`POST /listings/:id/convert`) ke **Donasi Gratis** menjelang jam tutup.
- **Deklarasi Halal MUI, Kategori & Alergen**: Setiap paket memuat status halal (`certified`, `friendly`, `nonhalal`) — dengan **Kode Sertifikasi Halal MUI wajib** untuk status `certified` — kategori (`prepared`, `raw`, `bakery`, `beverages`), daftar alergen (`peanut`, `dairy`, `seafood`, `egg`, `gluten`, `soy`), batas aman konsumsi (`Aman s/d HH:mm WIB`), serta konfirmasi higienitas.
- **Detail Listing Material 3, Filter Real-Time & Refresh**: Kartu listing membuka Bottom Sheet detail modern dengan zoom foto, ringkasan harga/hemat, navigasi Google Maps, filter real-time, countdown 1 detik (otomatis dijeda saat tab *off-screen*), serta *pull-to-refresh* & tombol refresh pada ke-4 tab.

### 2. Autentikasi Better Auth, RBAC, KYC 2-Tahap & Manajemen Peran Admin

- **Google OAuth + Better Auth Bearer**: Login Google mengirim `{ "idToken" }` ke `POST /auth/google`, memulihkan sesi lewat `GET /me` (dengan fallback cache offline), dan memperbarui nama profil via `PATCH /me`.
- **Kontrol Akses (RBAC)** & **KYC 2-Tahap Multi-Role**: Tahap 1 memilih peran (`donorPartner`, `verifiedRecipient`, `volunteer`), Tahap 2 mengisi formulir spesifik peran & upload dokumen R2 presign (`holderId`/`businessLegality`) via `POST /kyc` & `POST /kyc/:id/documents`.
- **Manajemen Peran Admin**: Panel admin mendukung antrean review KYC, unlock PIN (`423`), Audit Log, serta perubahan peran pengguna (dilengkapi guard anti-self-demotion).

| Backend Role | Label Flutter | Akses & Kemampuan Utama |
| --- | --- | --- |
| `user` | Konsumen (`consumer`) | Menjelajahi & memesan stok **Diskon Surplus**, checkout Xendit WebView, filter Halal/Alergen, peta sekitar 1–3 km, favorit mitra, lacak dampak pribadi. |
| `verifiedRecipient` | Penerima Donasi | Semua akses konsumen + klaim **Donasi Gratis** (kuota 30/hari), mengatur **Lokasi Panti Tetap**, dan melihat distribusi donasi masuk. |
| `donorPartner` | Mitra Donatur | Mengatur **Lokasi Toko Tetap**, unggah/edit/konversi/tutup stok, validasi **PIN 6-Digit**, membuka tugas distribusi relawan, dan mengunduh **Laporan CSR/ESG (PDF)** dari backend. |
| `volunteer` | Relawan | Mengambil, menjemput, dan menyelesaikan pengantaran distribusi donasi dari toko ke panti (`open → accepted → pickedup → delivered`). |
| `admin` | Admin | Akses penuh lintas fitur + antrean review **Persetujuan / Penolakan KYC**, manajemen peran pengguna, unlock PIN (`423`), dan **Audit Log**. |

### 3. Titik Lokasi Tetap (`PinnedLocation`), Favorit & Notifikasi Push (FCM)

- **Anti-GPS Drift**: `donorPartner` dan `verifiedRecipient` mengunci koordinat tetap (`PUT /me/location`) lewat peta interaktif (`flutter_map`).
- **GPS Bertingkat & Fallback Area**: Akuisisi lokasi 3 lapis (*Fused* → *LocationManager* → *Last Known*) + sinkronisasi `PUT /me/last-known-location` dan pemilih area manual (tidak tertimpa saat *pull-to-refresh*).
- **Peta, Favorit & Firebase Cloud Messaging (FCM)**: Daftar toko terdekat dalam radius 1–3 km (Haversine), sinkronisasi mitra favorit (`GET/POST/DELETE /favorites`), serta notifikasi push FCM (`firebase_messaging` + `flutter_local_notifications`) yang tersinkronisasi dengan `/me/notification-devices` & `/me/notification-preference` dan otomatis dilepas saat logout.

### 4. Reservasi, Xendit WebView, Validasi PIN & Struk

- **Reservasi Terpadu (`POST /reservations`)**: Mendukung pemilih jumlah porsi (`BookListingSheet`), batas kuota harian 30 porsi, dan kode pesanan `DS-xxxx` / `DN-xxxx` (tanpa pemilih metode pembayaran lokal karena seluruh kanal pembayaran dipilih langsung pada halaman Xendit).
- **Xendit Payment Session WebView (`webview_flutter`)**: Dibuka melalui rute `GoRouter` (`RouteEnum.xenditCheckout`), memuat `paymentUrl` dari `POST /reservations/:id/pay`, mencegat redirect `/payments/success` atau `/payments/cancel`, lalu melakukan polling `GET /reservations/:id` dan mengambil PIN via `POST /reservations/:id/pin`.
- **Validasi PIN & Struk**: Validasi PIN 6-digit (`POST /reservations/:id/validate`, terkunci `423` setelah 5× salah) menerbitkan bukti digital (`GET /receipts`, `GET /receipts/partner`).

### 5. Pelacakan Dampak Lingkungan & Laporan CSR/ESG (PDF)

- Menghitung estimasi kilogram pangan terselamatkan, pengurangan emisi CO₂e, dan progres lencana dampak.
- Mitra dapat mengunduh **Laporan CSR & ESG (PDF)** langsung dari `GET /csr/report/export` (dengan generator PDF lokal pada mode demo) dan membukanya via `open_filex`.

---

## Arsitektur & Struktur Proyek

Dibangun dengan **Feature-First Clean Architecture**, prinsip **SSOT**, **SRP**, dan **DRY**:

```text
lib/
├── app/
│   ├── router/          # GoRouter penuh (0 Navigator.of), safePop, auth redirect & RBAC guards
│   └── shell/           # AppShell adaptif (mobile/desktop, badge aktif, sinkronisasi awal & FCM)
├── core/
│   ├── auth/            # Google OAuth v7, Better Auth Bearer + GET/PATCH /me, SecureTokenStorage (offline cache)
│   ├── cache/           # LocalCacheService (Hive CE + TTL, compaction & eviksi > 24 jam)
│   ├── config/          # ApiConfig (SSOT isDemoMode & validasi HTTPS), AppMapConfig, LoggerConfig
│   ├── network/         # Dio clients, AuthInterceptor (dedup 401), R2PresignedUploader, ApiResponseParser ({ items })
│   ├── notification/    # FcmNotificationService (FCM + flutter_local_notifications, sinkronisasi token)
│   ├── permission/      # AppRole (SSOT backendValue), Permission, PermissionPolicy, PermissionGate
│   ├── shared/          # Reusable Material 3 widgets
│   ├── theme/           # Material 3 theming & design tokens
│   ├── time/            # Clock provider & shared 1-second countdown ticker
│   └── update/          # AppUpdateService (GitHub Releases untuk rilis, DebugManifestUpdateService untuk debug)
└── features/
    ├── admin/           # Manajemen peran pengguna admin (anti-self-demotion guard)
    ├── auth/            # LoginScreen (Google Sign-In + Hybrid Debug) & UnauthorizedScreen
    ├── distribution/    # Tugas distribusi role-scoped (/mine, /incoming, /own) & peta rute
    ├── feedback/        # Rating & laporan keamanan pangan (local-only client-side)
    ├── impact/          # Dashboard dampak, CSR backend export & sertifikat relawan
    ├── kyc/             # Pengajuan KYC 2-tahap multi-role, 2-step R2 presign, review admin & kuota harian (cap 30)
    ├── listing/         # Feed Beranda, Unggah/Edit Stok (foto wajib, kode Halal MUI, timer fleksibel) & Detail Sheet
    ├── location/        # Peta Sekitar 1–3 km, PinnedLocation, FavoriteRepository & notifikasi
    └── reservation/     # BookListingSheet, XenditCheckoutScreen (WebView via GoRouter), polling, PIN & Receipts
```

---

## Menjalankan & Membangun Aplikasi

### Prasyarat

- Flutter SDK `3.50.1` (**Dart `^3.14.0`**)
- Android Studio / Xcode (sesuai target perangkat)

### 1. Instalasi Dependensi

```bash
flutter pub get
```

### 2. Mode Demo Lokal (Debug tanpa `API_BASE_URL`)

```bash
flutter run
```

### 3. Terhubung ke Backend Staging / Produksi

```bash
flutter build apk --release \
  --dart-define=API_BASE_URL=https://surplus-api.hyourei.com/api/v1 \
  --dart-define=GOOGLE_SERVER_CLIENT_ID=<web_oauth_client_id>.apps.googleusercontent.com
```

### 4. Analisis Statis & Pengujian Otomatis

```bash
dart format --output=none --set-exit-if-changed lib test
flutter analyze --no-pub
flutter test --no-pub
```

---

## Dokumentasi API

Seluruh kontrak endpoint REST API v1 terdokumentasi 1:1 di:

- [`docs/API_CONTRACT.md`](docs/API_CONTRACT.md)
