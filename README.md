# Surplus Share — Don't Waste Your Food

**Surplus Share** adalah aplikasi mobile berbasis Flutter untuk menyelamatkan makanan surplus layak konsumsi dari restoran, hotel, katering, dan bakery melalui **dua jalur distribusi terintegrasi**:

1. **Mode Diskon Surplus** (*Flash Sale* & *Surprise Bag* dengan diskon 10%–90%) bagi konsumen umum, terintegrasi dengan **Xendit Payment Session WebView**.
2. **Mode Donasi Gratis Terverifikasi** khusus bagi panti asuhan, yayasan sosial, dan komunitas terverifikasi (KYC), lengkap dengan **jaringan relawan distribusi** (*volunteer*) dari titik toko hingga titik panti penerima.

---

## Fitur Utama

### 1. Dual-Channel Surplus Listing & Keamanan Pangan

- **Publikasi Dua Jalur**: Mitra (`donorPartner`) dapat mengunggah stok sebagai **Mode Diskon** (*Flash Sale* / *Surprise Bag*) maupun langsung sebagai **Donasi Gratis**, dilengkapi upload foto 2-tahap ke **Cloudflare R2** (presigned `PUT`).
- **Konversi ke Donasi**: Stok diskon yang belum terjual dapat dialihkan satu klik (`POST /listings/:id/convert`) ke **Donasi Gratis** menjelang jam tutup.
- **Deklarasi Halal, Kategori & Alergen**: Setiap paket memuat status halal (`certified`, `friendly`, `nonhalal`), kategori (`prepared`, `raw`, `bakery`, `beverages`), daftar alergen (`peanut`, `dairy`, `seafood`, `egg`, `gluten`, `soy`), batas aman konsumsi (`Aman s/d HH:mm WIB`), serta konfirmasi higienitas.
- **Filter Real-Time & Countdown**: Pencarian, pengurutan, filter halal/alergen, serta countdown 1 detik yang otomatis dijeda saat tab tidak aktif (*off-screen*).

### 2. Autentikasi Better Auth, RBAC & KYC Multi-Role

- **Google OAuth + Better Auth Bearer**: Login Google mengirim `{ "idToken" }` ke `POST /auth/google`, memulihkan sesi lewat `GET /me` (dengan fallback cache offline), dan memperbarui nama profil via `PATCH /me`.
- **Kontrol Akses (RBAC)** & **KYC Multi-Role** (`POST /kyc { requestedRole }` + upload dokumen R2 presign `holderId`/`businessLegality`):

| Backend Role | Label Flutter | Akses & Kemampuan Utama |
| --- | --- | --- |
| `user` | Konsumen (`consumer`) | Menjelajahi & memesan stok **Diskon Surplus**, checkout Xendit WebView, filter Halal/Alergen, peta sekitar 1–3 km, favorit mitra, lacak dampak pribadi. |
| `verifiedRecipient` | Penerima Donasi | Semua akses konsumen + klaim **Donasi Gratis** (kuota 30/hari), mengatur **Lokasi Panti Tetap**, dan melihat distribusi donasi masuk. |
| `donorPartner` | Mitra Donatur | Mengatur **Lokasi Toko Tetap**, unggah/edit/konversi/tutup stok, validasi **PIN 6-Digit**, membuka tugas distribusi relawan, dan mengunduh **Laporan CSR/ESG (PDF)** dari backend. |
| `volunteer` | Relawan | Mengambil, menjemput, dan menyelesaikan pengantaran distribusi donasi dari toko ke panti (`open → accepted → pickedup → delivered`). |
| `admin` | Admin | Akses penuh lintas fitur + antrean review **Persetujuan / Penolakan KYC**, unlock PIN (`423`), dan **Audit Log**. |

### 3. Titik Lokasi Tetap (`PinnedLocation`), Favorit & Eksplorasi 1–3 km

- **Anti-GPS Drift**: `donorPartner` dan `verifiedRecipient` mengunci koordinat tetap (`PUT /me/location`) lewat peta interaktif (`flutter_map`).
- **GPS Bertingkat & Fallback Area**: Akuisisi lokasi 3 lapis (*Fused* → *LocationManager* → *Last Known*) + sinkronisasi `PUT /me/last-known-location` dan pemilih area manual.
- **Peta, Favorit & Notifikasi**: Daftar toko terdekat dalam radius 1–3 km (Haversine), sinkronisasi mitra favorit (`GET/POST/DELETE /favorites`), dan manajemen perangkat/preferensi notifikasi (`/me/notification-*`).

### 4. Reservasi, Xendit WebView, Validasi PIN & Struk

- **Reservasi Terpadu (`POST /reservations`)**: Mendukung pemilih jumlah porsi (`BookListingSheet`), batas kuota harian 30 porsi, dan kode pesanan `DS-xxxx` / `DN-xxxx`.
- **Xendit Payment Session WebView (`webview_flutter`)**: Membuka `paymentUrl` dari `POST /reservations/:id/pay`, mencegat redirect `/payments/success` atau `/payments/cancel`, lalu melakukan polling `GET /reservations/:id` dan mengambil PIN via `POST /reservations/:id/pin`.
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
│   ├── router/          # GoRouter dengan auth redirect & RBAC route guards
│   └── shell/           # AppShell adaptif (mobile/desktop, badge aktif, sinkronisasi awal)
├── core/
│   ├── auth/            # Google OAuth v7, Better Auth Bearer + GET/PATCH /me, SecureTokenStorage (offline cache)
│   ├── cache/           # LocalCacheService (Hive CE + TTL, compaction & eviksi > 24 jam)
│   ├── config/          # ApiConfig (SSOT isDemoMode & validasi HTTPS), AppMapConfig, LoggerConfig
│   ├── network/         # Dio clients, AuthInterceptor (dedup 401), R2PresignedUploader, ApiResponseParser ({ items })
│   ├── permission/      # AppRole, Permission, PermissionPolicy, PermissionGate
│   ├── shared/          # Reusable Material 3 widgets
│   ├── theme/           # Material 3 theming & design tokens
│   └── time/            # Clock provider & shared 1-second countdown ticker
└── features/
    ├── auth/            # LoginScreen (Google Sign-In + Hybrid Debug) & UnauthorizedScreen
    ├── distribution/    # Tugas distribusi role-scoped (/mine, /incoming, /own) & peta rute
    ├── feedback/        # Rating & laporan keamanan pangan (local-only client-side)
    ├── impact/          # Dashboard dampak, CSR backend export, sertifikat relawan & AuditLogRepository
    ├── kyc/             # Pengajuan KYC multi-role, 2-step R2 presign, review admin & kuota harian (cap 30)
    ├── listing/         # Feed Beranda, Unggah/Edit Stok + R2 presign, filter Halal/Alergen
    ├── location/        # Peta Sekitar 1–3 km, PinnedLocation, FavoriteRepository & notifikasi
    └── reservation/     # BookListingSheet, XenditCheckoutScreen (WebView), polling, PIN & Receipts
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

## CI/CD (GitHub Actions)

Pipeline terpadu berada di [`.github/workflows/ci-cd.yml`](.github/workflows/ci-cd.yml) langsung pada branch `master`:

1. **Pull Request ke `master`**: Menjalankan job `test` (`dart format`, `flutter analyze`, `flutter test`). Tidak membangun APK maupun merilis.
2. **Push ke `master` / Tag `v*`**: Menjalankan job `test` terlebih dahulu. Job `build_and_release` memiliki `needs: [test]` — **bila test gagal, build APK dan GitHub Release otomatis dibatalkan**.
3. **GitHub Repository Secrets Wajib**:
   - `API_BASE_URL` *(wajib diawali `https://`)*
   - `GOOGLE_SERVER_CLIENT_ID` *(Web OAuth Client ID)*
   - `GOOGLE_CLIENT_ID` *(opsional)*

---

## Dokumentasi API

Seluruh kontrak endpoint REST API v1 terdokumentasi 1:1 di:
- [`docs/API_CONTRACT.md`](docs/API_CONTRACT.md)
