# Surplus Share — Backend REST API Contract (v1)

Dokumen ini menjadi **Single Source of Truth (SSOT)** antara aplikasi Flutter (`lib/core/network/api_endpoints.dart` & `Remote*Repository`) dan Backend **Hono + Better Auth + Drizzle + Cloudflare D1/R2 + Xendit** (`/api/v1`).

---

## 1. Konvensi Global

- **Base URL**: Dikonfigurasi via `--dart-define=API_BASE_URL=https://staging-surplus-api.hyourei.com/api/v1` (atau `https://surplus-api.hyourei.com/api/v1` untuk produksi; wajib **HTTPS** pada `--release`).
- **Headers**:
  ```http
  Accept: application/json
  Content-Type: application/json
  Authorization: Bearer <opaque_better_auth_session_token>
  ```
- **Format Waktu**: **ISO-8601 UTC** (contoh: `2026-11-30T11:30:00.000Z`).
- **Format Mata Uang**: Rupiah (IDR) dalam integer tanpa desimal (`25000` = Rp 25.000).
- **Konvensi Field**: Flat **`camelCase`** dengan validasi **Zod strict** (field tak dikenal ditolak `400`).
- **Response List / Paginasi**:
  ```json
  { "items": [ ... ], "total": 25, "page": 1, "limit": 20 }
  ```
  (atau `{ "items": [ ... ] }` untuk daftar tanpa paginasi seperti lokasi & dokumen KYC).
- **Response Error Standar**:
  ```json
  {
    "error": "Invalid request body",
    "details": [{ "path": "idToken", "message": "Invalid input: expected string" }]
  }
  ```
  - `400` Validasi gagal | `401` Sesi tidak valid (klien otomatis logout) | `403` Tidak berizin / bukan pemilik | `404` Tidak ditemukan | `409` Konflik status / stok habis / kuota penuh / duplikat | `423` PIN terkunci (5× salah) | `502` Payment gateway gagal.

---

## 2. Peran (RBAC) & Auth (Better Auth Bearer)

### Role Backend (`user.role`)
| Backend Role | Flutter `AppRole` | Ringkasan Hak Akses |
| --- | --- | --- |
| `user` | `AppRole.consumer` | Browse listing diskon, buat reservasi diskon, favorit, notifikasi. |
| `verifiedRecipient` | `AppRole.verifiedRecipient` | Semua akses `user` + klaim donasi (kuota 30/hari), lokasi tetap, distribusi masuk. |
| `donorPartner` | `AppRole.donorPartner` | Lokasi toko tetap, CRUD/konversi/tutup listing, validasi PIN, buka distribusi, laporan CSR. |
| `volunteer` | `AppRole.volunteer` | Akses `user` + ambil/pickup/antar distribusi relawan. |
| `admin` | `AppRole.admin` | Akses penuh + review KYC, unlock PIN, baca Audit Log. |

### Auth Endpoints
| Method & Path | Auth | Request Body (Strict) | Response `200` |
| --- | --- | --- | --- |
| `POST /auth/google` | Public | `{ "idToken": "<google_oidc_id_token>" }` | `{ "token", "session", "user" }` |
| `POST /auth/logout` | Bearer | — | Sign-out status |
| `GET /me` | Bearer | — | `{ "session", "user" }` |
| `PATCH /me` | Bearer | `{ "name"?: string, "image"?: string \| null }` | `{ "session", "user" }` |

> **Catatan Offline Restore**: Aplikasi menyimpan token beserta cache `session`/`user` di `SecureTokenStorage`. Saat cold start offline (`connectionError`/timeout), sesi yang belum kedaluwarsa tetap dipertahankan; hanya `401` yang menghapus token lokal.

---

## 3. Listings & 2-Step Cloudflare R2 Presign

### Enum Wire Values
- `channel`: `discount` | `donation`
- `promoFormat`: `flashsale` | `surprisebag` *(hanya untuk `discount`, dilarang untuk `donation`)*
- `status`: `active` | `soldout` | `expired` | `closed`
- `halal`: `certified` | `friendly` | `nonhalal`
- `category`: `prepared` | `raw` | `bakery` | `beverages`
- `allergens[]`: `peanut` | `dairy` | `seafood` | `egg` | `gluten` | `soy`

### Alur Upload Foto (2-Step R2 Presign)
1. `POST /listings/images/presign` (Bearer) dengan `{ "mimeType": "image/jpeg" | "image/png" | "image/webp" }` → `{ "key", "uploadUrl" }`.
2. `PUT <uploadUrl>` **tanpa header `Authorization`** dengan raw bytes & `Content-Type: <mimeType>`.
3. Kirim `"imageKey": "<key>"` pada `POST /listings` atau `PATCH /listings/:id`.

### Endpoints Listings
| Method & Path | Auth | Ringkasan |
| --- | --- | --- |
| `GET /listings` | Bearer | Query: `channel`, `category`, `halal`, `allergens`, `hygienist`, `q`, `sort` (`newest`\|`expiring`), `page`, `limit`. Response `{ items, total, page, limit }` (tiap item memuat `partner` & `location`). |
| `GET /listings/mine` | `donorPartner` | Daftar listing milik mitra di semua status. |
| `GET /listings/:id` | Bearer | Detail 1 listing. |
| `POST /listings` | `donorPartner` | Flat camelCase (`additionalProperties: false`): `name`, `title`, `description`, `channel`, (`promoFormat`, `originalPrice`, `discountedPrice` untuk discount), `remainingQty`, `safeUntil`, `halal`, `category`, `allergens`, `hygienist`, `note?`, `imageKey` (**wajib**). Wajib punya lokasi (`409` jika belum). |
| `PATCH /listings/:id` | Owner | Update field aktif (`additionalProperties: false`; `name` & `channel` tidak diterima — gunakan `/convert` untuk ubah ke donasi). |
| `POST /listings/:id/convert` | Owner | Konversi listing `discount` aktif → `donation`. |
| `POST /listings/:id/close` | Owner | Menutup listing (`active`/`soldout` → `closed`). |

> **Catatan Kode Sertifikasi Halal MUI**: Selama kolom khusus `halalCertificateCode` belum tersedia pada OpenAPI 3.1.0 (`additionalProperties: false`), klien menyandikan kode sertifikat ke field `note` dengan format `Sertifikat Halal MUI: <kode>` (opsional diikuti `\n<catatan penyimpanan>`) dan mem-parse kembali secara otomatis di `FoodSafetyDeclaration.fromJson` (serta otomatis membaca field `halalCertificateCode` begitu backend menambahkannya).

---

## 4. Reservations, Xendit Payment Session & Receipts

- Status reservasi: `pending` | `confirmed` | `completed` | `cancelled` | `expired`.
- Kode pesanan: `DS-0001` (diskon), `DN-0001` (donasi).

| Method & Path | Auth | Request / Response |
| --- | --- | --- |
| `POST /reservations` | Bearer | Body: `{ "listingId", "qty", "pickupBy"? }`. Diskon → `pending`; Donasi → `confirmed` + `pin` (konsumsi kuota & stok atomik). |
| `GET /reservations` | Bearer | Daftar reservasi milik sendiri (`{ items, total, page, limit }`). |
| `GET /reservations/partner` | `donorPartner` | Pesanan masuk ke gerai mitra. |
| `GET /reservations/:id` | Consumer/Partner | Detail 1 reservasi (juga dipakai untuk polling pasca-Xendit). |
| `POST /reservations/:id/pay` | Consumer | Membuat Xendit Payment Session → `200 { "paymentUrl", "expiresAt" }`. Aplikasi membuka `paymentUrl` di `XenditCheckoutScreen` (`webview_flutter`), mencegat `<origin>/payments/success` atau `/cancel`, lalu melakukan polling `GET /reservations/:id`. |
| `POST /reservations/:id/pin` | Consumer | Menerbitkan PIN 6 digit baru sekali tampil `{ "pin" }` pada reservasi `confirmed`. |
| `POST /reservations/:id/validate` | Owner Partner | Body `{ "pin" }`. Benar → `completed` + receipt; Salah → `409 { "error", "attempts" }`; 5× salah → `423`. |
| `POST /reservations/:id/cancel` | Consumer/Partner | Membatalkan (`pending`/`confirmed` → `cancelled`), melepas stok & refund kuota donasi. |
| `POST /reservations/:id/unlock` | `admin` | Membuka kunci PIN yang terkunci (`423`). |
| `GET /receipts` / `GET /receipts/partner` | Bearer / Partner | Daftar struk transaksi selesai (`{ items, total, page, limit }`). |

---

## 5. Locations, Distributions, KYC & Donation Quota

### Locations
- `GET /me/location` (`404` bila belum ada) & `PUT /me/location` (`{ "label"?, "address", "lat", "lng" }`).
- `GET /partners/locations` & `GET /recipients/locations` → `{ items }`.

### Distributions
- Status: `open` | `accepted` | `pickedup` | `delivered` | `cancelled`.
- `POST /distributions` (`donorPartner`): `{ "listingId", "recipientId", "qty" }`.
- `GET /distributions/mine` (volunteer), `GET /distributions/incoming` (recipient), `GET /distributions/own` (partner).
- Transisi tanpa body: `POST /distributions/:id/accept`, `/pickup`, `/deliver`, `/cancel`.

### KYC Multi-Role & 2-Step R2 Presign (`KYC_STORAGE`)
- `POST /kyc`: `{ "requestedRole": "donorPartner" | "verifiedRecipient" | "volunteer" }`.
- `POST /kyc/documents/presign`: `{ "mimeType" }` → `{ "key", "uploadUrl" }`, lalu `PUT <uploadUrl>` tanpa header `Authorization`.
- `POST /kyc/:id/documents`: `{ "docType": "holderId" | "businessLegality", "r2Key", "mimeType", "sizeBytes" }`.
- `GET /kyc/:id/documents`: `{ items }` (masing-masing membawa presigned GET `url`).
- `GET /kyc/mine` (paginated `{ items }`), `GET /kyc?status=pending` (`admin`), `POST /kyc/:id/approve` (tanpa body), `POST /kyc/:id/reject` (`{ "reason" }`).

### Donation Quota
- `GET /me/donation-quota` (`verifiedRecipient`): `{ "day": "YYYY-MM-DD", "used": 5, "remaining": 25 }` (batas harian tetap **30**).

---

## 6. Favorites, Notifications, CSR Report & Audit Log

- **Favorites**: `GET /favorites` (`{ items, total, page, limit }`), `POST /favorites` (`{ "partnerId" }`), `DELETE /favorites/:partnerId`.
- **Notifications**:
  - `GET /me/notification-devices` (`{ items }`), `POST /me/notification-devices` (`{ "token", "platform": "android" | "ios" }`), `DELETE /me/notification-devices/:id`.
  - `GET /me/notification-preference` & `PUT /me/notification-preference` (`{ "enabled": true | false }`).
  - `PUT /me/last-known-location` (`{ "lat", "lng" }`).
- **CSR Report (`donorPartner`)**:
  - `GET /csr/report?from=YYYY-MM-DD&to=YYYY-MM-DD` → `{ "from", "to", "donatedItems", "completedDistributions" }`.
  - `GET /csr/report/export?from=...&to=...` → `application/pdf` binary.
- **Audit Log (`admin`)**:
  - `GET /audit?actorId=&action=&resource=&page=&limit=` → `{ items, total, page, limit }`.
- **Manajemen Peran Pengguna (`admin` — Planned / Belum di OpenAPI 3.1.0 Staging)**:
  - `GET /users?q=` → `{ items: [{ id, name, email, role, kycStatus }] }`.
  - `PATCH /users/:id/role` (`{ "role": "user" | "verifiedRecipient" | "donorPartner" | "volunteer" | "admin" }`) → objek pengguna terbaru.

> **Fitur Lokal Client-Side (di luar Backend SPEC v1)**: Rating/ulasan keamanan pangan (`FeedbackRepository`) dan sertifikat relawan PDF berjalan lokal di perangkat tanpa memanggil endpoint backend.
