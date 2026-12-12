# Portal Mahasiswa & Notifikasi Kampus — Flutter Client (v2.0.0)

[![Flutter](https://img.shields.io/badge/Flutter-3.x-02569B?logo=flutter&logoColor=white)](https://flutter.dev)
[![Release](https://img.shields.io/badge/Release-v2.0.0-success)](https://github.com/ilhammutakin620-pixel/Latihan-008-Aplikasi-Mobile/releases/tag/v2)
[![Backend](https://img.shields.io/badge/Backend-Flask%20%2B%20MySQL-000000?logo=flask&logoColor=white)](https://github.com/ilhammutakin620-pixel/Latihan-010-Aplikasi-Mobile)
[![Tunnel](https://img.shields.io/badge/Tunnel-Ngrok%20HTTPS-1F1E37?logo=ngrok&logoColor=white)](https://ngrok.com)

Aplikasi mobile Flutter untuk **autentikasi mahasiswa (Firebase Auth)**, **manajemen profil terintegrasi database MySQL**, **registrasi perangkat FCM otomatis**, serta **kotak masuk & pelacakan status baca notifikasi secara real-time** melalui REST API Flask yang diekspos ke internet menggunakan **Ngrok**.

> **Unduh APK Rilis v2:** [`app-release.apk` (GitHub Releases v2)](https://github.com/ilhammutakin620-pixel/Latihan-008-Aplikasi-Mobile/releases/tag/v2)  
> **Repositori Backend API & Web Admin:** [`Latihan-010-Aplikasi-Mobile`](https://github.com/ilhammutakin620-pixel/Latihan-010-Aplikasi-Mobile)

---

## Identitas Praktikum

| Keterangan | Detail |
| :--- | :--- |
| **Mahasiswa** | Muhammad Ilham Muttaqim |
| **NIM** | `1124160073` |
| **Kelas / Prodi** | `TI 24 P SE 1` — Teknik Informatika |
| **Institusi** | Institut Teknologi dan Bisnis Bina Sarana Global |
| **Mata Kuliah** | Pemrograman Mobile Lanjutan (Dosen: IKetut Gunawan) |
| **Proyek Firebase** | `flutter-projectse1-87fc2` |
| **Versi Aplikasi** | `2.0.0+2` (Rilis **Pertemuan 11 — Integrasi API & Multi-Device**) |

---

## Arsitektur Komunikasi (v2)

```mermaid
flowchart LR
    A["Flutter App v2.0.0<br/>(Android Multi-Device)"] -- "HTTPS + Bearer Firebase ID Token" --> B["Ngrok Public Tunnel<br/>snowman-stout-knickers.ngrok-free.dev"]
    B -- "Forwarding" --> C["Flask REST API<br/>localhost:5000"]
    C -- "SQL Query" --> D["MySQL (Laragon)<br/>DB: kampus_notif"]
    C -- "Firebase Admin SDK" --> E["Firebase Cloud Messaging"]
    E -- "Push Notification + Image" --> A
```

Alur kerja utama pada rilis **v2**:
1. Pengguna login menggunakan **Firebase Authentication** (Email & Password).
2. Saat `HomePage` dibuka, aplikasi mengambil **Firebase ID Token** lalu memanggil `POST /api/me/login` untuk menyinkronkan profil pengguna ke tabel `users` MySQL dan `POST /api/me/devices` untuk mendaftarkan **FCM Token** perangkat secara otomatis.
3. Mahasiswa dapat memperbarui biodata lengkap (**Nama, NIM, Prodi, Angkatan, No. HP, Alamat**) langsung dari aplikasi melalui `PUT /api/me` beserta validasi sisi klien & server.
4. Admin mengirim notifikasi (teks, payload kategori, dan gambar) lewat **Web Admin** yang berjalan di belakang Ngrok; perangkat menerima push FCM meski berada di jaringan seluler/Wi-Fi berbeda.
5. Setiap notifikasi yang masuk tercatat di **Kotak Masuk** (`GET /api/me/notifications`), menampilkan badge jumlah belum dibaca, dan otomatis mengubah status menjadi **Dibaca** (`PATCH /api/me/notifications/<id>/read`) ketika dibuka.
6. Saat pengguna menekan **Keluar (Sign Out)**, token perangkat otomatis dihapus dari server (`DELETE /api/me/devices/<token>`) agar tidak menerima notifikasi lagi.

---

## Pembaruan Kode pada Rilis v2

| Komponen / File | Jenis | Peran dalam Integrasi API v2 |
| :--- | :--- | :--- |
| `lib/services/api_service.dart` | Baru | HTTP client REST API dengan `Authorization: Bearer <ID Token>`, header `ngrok-skip-browser-warning`, dukungan `--dart-define=API_BASE_URL`, dan parsing error validasi per-field (`ApiException`). |
| `lib/pages/edit_profile_page.dart` | Baru | Formulir ubah profil mahasiswa (`name`, `nim`, `prodi`, `angkatan`, `phone`, `alamat`) terhubung ke `PUT /api/me`. |
| `lib/pages/inbox_page.dart` | Baru | Halaman **Kotak Masuk Notifikasi** dengan filter *Semua* / *Belum dibaca*, pull-to-refresh, thumbnail gambar, dan aksi *Tandai semua dibaca*. |
| `lib/pages/home_page.dart` | Diperbarui | Auto-sync login & FCM device saat start, banner peringatan jika profil belum lengkap, indikator status `API & Device Aktif`, badge lonceng notifikasi, navigasi *Ubah Profil* & *Kotak Masuk*, serta unregister device saat logout. |
| `lib/notification_detail_screen.dart` | Diperbarui | Memanggil `PATCH /api/me/notifications/<id>/read` otomatis saat detail notifikasi dibuka sehingga counter **Dibaca** di Web Admin bertambah real-time. |
| `lib/notification_service.dart` | Diperbarui | Menambahkan `incomingNotificationTick` untuk refresh otomatis badge/inbox serta pendaftaran ulang token otomatis saat `onTokenRefresh`. |
| `android/app/src/main/AndroidManifest.xml` | Diperbarui | Menambahkan `<uses-permission android:name="android.permission.INTERNET"/>` agar komunikasi API berjalan normal pada build release APK. |
| `pubspec.yaml` | Diperbarui | Menambahkan dependensi `http: ^1.6.0` dan menaikkan versi aplikasi menjadi `2.0.0+2`. |

### Daftar Endpoint Mobile API

| Method | Endpoint | Fungsi |
| :--- | :--- | :--- |
| `POST` | `/api/me/login` | Sinkronisasi user Firebase ke tabel `users` MySQL saat login |
| `GET` | `/api/me` | Mengambil data profil mahasiswa aktif |
| `PUT` | `/api/me` | Memperbarui biodata mahasiswa (`name`, `nim`, `prodi`, `angkatan`, `phone`, `alamat`) |
| `POST` | `/api/me/devices` | Mendaftarkan / memperbarui FCM token perangkat aktif |
| `DELETE` | `/api/me/devices/<token>` | Menghapus registrasi token perangkat saat sign out |
| `GET` | `/api/me/notifications` | Mengambil riwayat kotak masuk beserta counter `unread_count` |
| `PATCH` | `/api/me/notifications/<id>/read` | Menandai satu notifikasi sebagai sudah dibaca |
| `PATCH` | `/api/me/notifications/read-all` | Menandai seluruh notifikasi pengguna sebagai sudah dibaca |

---

## Bukti Pengujian End-to-End (Server, Ngrok & 7 Perangkat Android)

Pengujian dilakukan menggunakan **`app-release.apk` (v2.0.0)** yang dipasang pada **7 perangkat Android nyata** (1 perangkat utama + 6 perangkat rekan mahasiswa) yang terhubung ke server lokal melalui tunnel **Ngrok**.

### 1. Tunnel Ngrok & Panel Web Admin (Server-Side)

| Ngrok Forwarding & HTTP Log | Panel Kirim Notifikasi & Statistik |
| :---: | :---: |
| ![Ngrok Tunnel](docs/screenshots/01-ngrok-tunnel.jpg) | ![Web Admin Kirim](docs/screenshots/02-web-admin-kirim.jpg) |
| *Forwarding `snowman-stout-knickers.ngrok-free.dev -> localhost:5000` (`200 OK` / `201 CREATED`)* | *Statistik live: 13 User terdaftar, 8 Device aktif, 26 Notifikasi terkirim* |

| Data User Tersinkronisasi di MySQL | Daftar Device & FCM Token Otomatis |
| :---: | :---: |
| ![Data User MySQL](docs/screenshots/03-web-admin-users.jpg) | ![Device Terdaftar](docs/screenshots/04-web-admin-devices.jpg) |
| *Biodata 7 penguji tersimpan lengkap di database MySQL via `PUT /api/me`* | *7 perangkat Android teregistrasi otomatis via `POST /api/me/devices`* |

**Riwayat Pengiriman & Status Baca Real-Time (`Push FCM: 1 ok` & `Dibaca: 1 / 1`):**

![Riwayat Notifikasi Web Admin](docs/screenshots/05-web-admin-riwayat.jpg)

---

### 2. Pengujian Perangkat Utama (Muhammad Ilham Muttaqim — `1124160073`)

Menguji alur lengkap: sinkronisasi login, perubahan profil (`Alamat: -` menjadi `tangerang, banten`), penerimaan notifikasi di **Kotak Masuk**, hingga perubahan status **Dibaca** setelah membuka **Detail Notifikasi**.

<table>
  <tr>
    <td align="center" width="25%">
      <img src="docs/screenshots/06-hp-ilham-dashboard-before.jpg" width="210" alt="Dashboard Sebelum Edit" /><br/>
      <sub><b>1. Dashboard Awal</b><br/>Alamat masih <code>-</code>, status <code>API & Device Aktif</code></sub>
    </td>
    <td align="center" width="25%">
      <img src="docs/screenshots/07-hp-ilham-dashboard-after.jpg" width="210" alt="Dashboard Sesudah Edit" /><br/>
      <sub><b>2. Setelah Ubah Profil</b><br/>Alamat terbarui ke <code>tangerang, banten</code></sub>
    </td>
    <td align="center" width="25%">
      <img src="docs/screenshots/08-hp-ilham-inbox.jpg" width="210" alt="Kotak Masuk Notifikasi" /><br/>
      <sub><b>3. Kotak Masuk</b><br/>Status <code>Dibaca</code> vs <code>Baru</code> + filter</sub>
    </td>
    <td align="center" width="25%">
      <img src="docs/screenshots/09-hp-ilham-detail.jpg" width="210" alt="Detail Notifikasi" /><br/>
      <sub><b>4. Detail Notifikasi</b><br/>Payload & auto-read <code>id: 17</code></sub>
    </td>
  </tr>
</table>

---

### 3. Pengujian Multi-User APK v2 (6 Perangkat Rekan Mahasiswa)

Seluruh rekan penguji menginstal **`app-release.apk`**, login menggunakan akun masing-masing di Firebase Auth, melengkapi profil ke server MySQL, dan menerima push notification (termasuk lampiran gambar) melalui jaringan masing-masing.

| No | Nama Penguji | Email Akun | NIM | Prodi / Angkatan | Status Uji |
| :-: | :--- | :--- | :--- | :--- | :--- |
| 1 | **Muhamad Anggara** | `anggaraaa@test.com` | `1124160219` | Teknik Informatika / 2024 | Login, Profil, Detail Notif (`id: 21`), Dibaca `1/1` |
| 2 | **Deny Dermawan** | `denyyy@test.com` | `1124160250` | Teknik Informatika / 2024 | Login, Profil, Push Lockscreen, Dibaca `1/1` |
| 3 | **Rafly Kurniawan** | `raplyyy@test.com` | `1124160165` | Teknik Informatika / 2024 | Login, Profil, Detail Notif (`id: 22`), Dibaca `1/1` |
| 4 | **Ahmad Ilyas** | `elyasss@test.com` | `1125170130` | Teknik Informatika / 2025 | Login, Profil (MySQL saved), Push Notif Gambar |
| 5 | **Firlo** | `pirlooo@test.com` | `1124160119` | Teknik Software Engineering / 2026 | Login, Profil, Push Notif Tray, Dibaca `1/1` |
| 6 | **Akhmad Khilman** | `hilmannn@test.com` | `1124160075` | Bisnis Management / 2024 | Login, Profil, Push Notif Gambar, Dibaca `1/1` |

<table>
  <tr>
    <th colspan="2">1. Muhamad Anggara (<code>anggaraaa@test.com</code>)</th>
    <th colspan="2">2. Deny Dermawan (<code>denyyy@test.com</code>)</th>
  </tr>
  <tr>
    <td align="center"><img src="docs/screenshots/10-user-anggara-dashboard.jpg" width="190" alt="Dashboard Anggara" /><br/><sub>Dashboard & Profil MySQL</sub></td>
    <td align="center"><img src="docs/screenshots/11-user-anggara-notif.jpg" width="190" alt="Detail Notif Anggara" /><br/><sub>Detail Notif Bergambar (Dark)</sub></td>
    <td align="center"><img src="docs/screenshots/12-user-deny-dashboard.jpg" width="190" alt="Dashboard Deny" /><br/><sub>Dashboard & Badge Unread</sub></td>
    <td align="center"><img src="docs/screenshots/13-user-deny-notif.jpg" width="190" alt="Push Notif Deny" /><br/><sub>Push Notif Lockscreen</sub></td>
  </tr>
  <tr>
    <th colspan="2">3. Rafly Kurniawan (<code>raplyyy@test.com</code>)</th>
    <th colspan="2">4. Ahmad Ilyas (<code>elyasss@test.com</code>)</th>
  </tr>
  <tr>
    <td align="center"><img src="docs/screenshots/14-user-rafly-dashboard.jpg" width="190" alt="Dashboard Rafly" /><br/><sub>Dashboard & Profil MySQL</sub></td>
    <td align="center"><img src="docs/screenshots/15-user-rafly-notif.jpg" width="190" alt="Detail Notif Rafly" /><br/><sub>Detail Notif Bergambar (Light)</sub></td>
    <td align="center"><img src="docs/screenshots/16-user-ilyas-dashboard.jpg" width="190" alt="Dashboard Ahmad Ilyas" /><br/><sub>Snackbar Simpan MySQL Sukses</sub></td>
    <td align="center"><img src="docs/screenshots/17-user-ilyas-notif.jpg" width="190" alt="Push Notif Ahmad Ilyas" /><br/><sub>Push Notif Tray + Gambar</sub></td>
  </tr>
  <tr>
    <th colspan="2">5. Firlo (<code>pirlooo@test.com</code>)</th>
    <th colspan="2">6. Akhmad Khilman (<code>hilmannn@test.com</code>)</th>
  </tr>
  <tr>
    <td align="center"><img src="docs/screenshots/18-user-firlo-dashboard.jpg" width="190" alt="Dashboard Firlo" /><br/><sub>Dashboard & Badge Unread</sub></td>
    <td align="center"><img src="docs/screenshots/19-user-firlo-notif.jpg" width="190" alt="Push Notif Firlo" /><br/><sub>Push Notif Tray Masuk</sub></td>
    <td align="center"><img src="docs/screenshots/20-user-khilman-dashboard.jpg" width="190" alt="Dashboard Khilman" /><br/><sub>Dashboard & Profil MySQL</sub></td>
    <td align="center"><img src="docs/screenshots/21-user-khilman-notif.jpg" width="190" alt="Push Notif Khilman" /><br/><sub>Push Notif Tray + Gambar</sub></td>
  </tr>
</table>

---

## Cara Menjalankan Proyek & Build APK

### 1. Menjalankan Server Backend & Tunnel (di PC/Laptop)
1. Nyalakan service **MySQL** di **Laragon** (database `kampus_notif`).
2. Jalankan backend Flask ([`Latihan-010-Aplikasi-Mobile`](https://github.com/ilhammutakin620-pixel/Latihan-010-Aplikasi-Mobile)) pada port `5000`:
   ```powershell
   cd C:\login_firebase\notification_api
   .\venv\Scripts\python.exe app.py
   ```
3. Buka terminal baru lalu ekspos port `5000` dengan **Ngrok**:
   ```powershell
   ngrok http 5000
   ```

### 2. Menjalankan atau Mem-build Aplikasi Flutter
```powershell
flutter pub get

# Jalankan langsung dengan URL Ngrok bawaan di ApiConfig
flutter run

# Atau override URL API tanpa mengedit source code
flutter run --dart-define=API_BASE_URL=https://domain-ngrok-anda.ngrok-free.dev/api

# Build APK Release siap distribusi (v2.0.0)
flutter build apk --release
```
Hasil build tersedia di `build/app/outputs/apk/release/app-release.apk` dan dapat diunduh langsung pada halaman [**GitHub Releases v2**](https://github.com/ilhammutakin620-pixel/Latihan-008-Aplikasi-Mobile/releases/tag/v2).

---

## Riwayat Milestone Sebelumnya

- **Pertemuan 8 (v1.0.0 — Firebase Authentication):** Splash screen, halaman login modern dengan autentikasi Email & Password Firebase, dashboard profil mahasiswa, dan fitur logout.
- **Pertemuan 9 (v1.1.0 — Firebase Cloud Messaging & Bab 12):** Integrasi `firebase_messaging` dan `flutter_local_notifications` untuk 3 kondisi aplikasi (*foreground*, *background*, *terminated*), kartu salin FCM Token, ikon kategori `promo`, tombol *Subscribe/Unsubscribe* topik `kelas`, dan dukungan gambar notifikasi.
