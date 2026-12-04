# WanoMaps — Phase 02: Rencana Implementasi

Status: **USULAN, menunggu persetujuan pemilik.** Belum ada kode Phase 02 yang diubah.
Basis: versi 0.15.3 (`8788f8c`), 130 test lulus. CI hijau untuk 0.15.2 (#10, #11); run untuk 0.15.3 (#12) masih berjalan saat dokumen ini ditulis.
Tanggal: 4 Desember 2026.

> **Catatan nama.** `docs/phase2_changelog.md` yang sudah ada adalah log pengembangan lama (fase "Phase 2 — core GIS", v0.3–0.15). Log Phase 02 yang baru akan ditulis di `docs/phase2/phase2_changelog.md`. File lama dibiarkan, dengan satu baris rujukan ke file baru.

## 0. Sudah dikerjakan sebelum Phase 02 (atas persetujuan sebelumnya)

| Versi | Isi | Bukti |
|---|---|---|
| 0.15.1 | Layer izin sawit & HGU dijeda (bukan dihapus: `kPausedGovLayers`) | `gov_urls_test.dart` |
| 0.15.2 | Layer pemerintah yang gagal tampil merah "tidak ada data"; satu User-Agent; CI dikunci ke Flutter 3.50.1 | Unit test + emulator (SIGAP down → label merah) |
| 0.15.3 | `.wmp` dengan uid berbahaya ditolak (dulu bisa menghapus data pengguna); track yang tidak di-Stop dipulihkan; FIRMS dengan satelit gagal ≠ "tidak ada api" | 3 test baru; 2 di antaranya terbukti gagal tanpa perbaikan |

## 1. Temuan peninjauan yang menentukan prioritas

- **Klaim palsu di UI.** `kAppSummary` (`lib/app/whats_new.dart`, Settings → About) menyebut "shapefiles", padahal:
  - Tidak ada pembaca shapefile di `lib/`.
  - `kOpenableExtensions` (`projects_screen.dart:30`) tidak menerima `.shp` atau `.zip`.
- **Cetak PDF di emulator berhenti di timeout.** `takeSnapshot` habis 120 detik dengan error `libEGL: no current context`. Padahal cetak **berhasil di emulator yang sama pada 0.11.0**. Jadi kemungkinan ini regresi di kode kita (penukaran style untuk cetak, raster multi-bagian), bukan semata masalah emulator. Belum terbukti.
- **Login Google masih bisa ditekan.** Tombol "Continue with Google" di `account_screen.dart:152` membuka alur yang belum selesai (Redirect URL dan Android OAuth client belum diatur).
- **Sisa audit kode yang belum dikerjakan:**
  - #4: impor gagal tetap masuk Library.
  - #5: cek online tiap 30 detik tetap jalan saat layar mati.
  - #6: halaman error dengan HTTP 200 menimpa cache.
- **Kamera.** Stempel koordinat, EXIF GPS, orientasi, dan nama tempat sudah ada (`geophoto_core.dart`, `marker_photos.dart`). Gambar di-encode dua kali (kamera 95% → stempel → 90%). Waktu proses dan ukuran file belum pernah diukur. Elevasi hanya ditulis di EXIF, tidak di stempel.

## 2. Daftar tugas (dikerjakan satu per satu, dilaporkan setelah masing-masing)

Kolom "Verifikasi": **U** = unit/integration test · **E** = emulator · **HP** = butuh HP fisik (dilaporkan sebagai belum terverifikasi sampai ada bukti dari pemilik).

| # | Tugas | Masalah sekarang | File | Perbaikan terkecil | Risiko regresi | Verifikasi |
|---|---|---|---|---|---|---|
| T1 | **Sembunyikan login Google** | Alur belum selesai bisa dimasuki | `lib/account/account.dart`, `account_screen.dart` | Saklar `kGoogleSignInEnabled = false`: tombol dan teks "Google" disembunyikan, `signInWithGoogle` menolak bila dimatikan. Supabase, tabel, RLS, dan kode tetap utuh (bisa dinyalakan lagi). | Rendah. Layar akun berubah sedikit; email tetap ada. | U (i18n), E |
| T2 | **Cetak PDF: cari penyebab timeout** | Snapshot habis 120 detik di emulator; terakhir berhasil di 0.11.0 | `lib/map/map_screen.dart` (alur cetak), `lib/print/print_style.dart` | Bandingkan dulu: cetak tanpa layer data → dengan raster → dengan raster multi-bagian. Perbaiki hanya penyebab yang terbukti. Kalau ternyata murni EGL emulator, catat dan serahkan ke uji HP. | Sedang. Alur cetak adalah fitur utama; setiap perubahan diuji dengan `print_test.dart` + emulator. | U, E, HP |
| T3 | **Shapefile** | Diklaim tetapi tidak ada | baru: `lib/overlays/shapefile.dart`; `geo_parsers.dart`, `projects_screen.dart`, `whats_new.dart` | Pembaca `.zip` berisi `.shp` + `.dbf` (+ `.prj`) dalam Dart murni, tanpa dependensi baru. Titik, garis, dan poligon. CRS: **WGS 84 dan UTM WGS 84** (inverse UTM sudah ada di `lib/geo/utm.dart`). CRS lain **ditolak dengan pesan jelas**, tanpa menebak. **Alternatif kalau tidak disetujui:** hapus kata "shapefiles" dari About (1 baris). | Sedang. Fitur baru, tetapi terisolasi di jalur impor overlay. | U (fixture shapefile buatan QGIS/GDAL), E |
| T4 | **Impor gagal tidak masuk Library** (audit #4) | Proyek setengah rusak muncul di daftar | `lib/projects/import_service.dart` | Kalau `success` false: hapus folder sementara dan jangan pindahkan | Rendah | U |
| T5 | **Hemat baterai: hentikan cek online di latar** (audit #5) | ±960 HEAD per 8 jam saat merekam track | `lib/map/map_screen.dart` | `AppLifecycleListener` untuk menghentikan dan memulai lagi timer (pola yang sama sudah ada di `intel_controller.dart`) | Rendah | E (log permintaan), HP (baterai) |
| T6 | **Cache tidak ditimpa oleh halaman error** (audit #6) | Jawaban HTML dengan status 200 menghapus salinan offline | `lib/intel/http_cache.dart`, `firms.dart` | Parameter `accept` opsional di `get()`: FIRMS mewajibkan header CSV sebelum menimpa | Rendah | U |
| T7 | **Kamera lapangan: ukur, lalu perbaiki yang terbukti perlu** | Waktu dan ukuran belum diukur; elevasi tidak di stempel | `lib/userdata/geophoto*.dart`, `marker_photos.dart`, `settings.dart` | 1) Ukur waktu stempel dan ukuran JPEG di emulator. 2) Baris elevasi opsional di stempel (pengaturan, default mati, karena ketinggian GPS tidak akurat). 3) Nama file foto dengan tanggal dan nama marker agar rapi di galeri. Encoding dua kali hanya diubah kalau pengukuran menunjukkan masalah. | Rendah–sedang. Format stempel berubah hanya bila pengaturan dinyalakan. | U (EXIF dibaca ulang), E, HP (kamera) |
| T8 | **Cetak: kebenaran isi** | Perlu dicek terhadap daftar brief | `lib/print/*` | Cek dengan test: CRS tertulis, skala benar terhadap lebar halaman, label grid, atribusi hanya layer yang tampil, margin A4/A3. Perbaikan hanya untuk kesalahan yang ditemukan; desain tidak diganti. | Rendah | U, GDAL (georeferensi) |
| T9 | **Status Map Intelligence** | Perlu dicek ulang terhadap kode dan server asli | `lib/intel/connectors/*` | Uji langsung tiap konektor (probe seperti pada R3) + tabel status: sumber, kesegaran, resolusi, cache, penanganan gagal, offline. Termasuk layer yang dijeda (dicek tetapi tetap dijeda). Tidak ada perubahan kode kecuali bug yang ditemukan. | — | Uji live (script), U |
| T10 | **Performa** | Belum pernah diukur | — | Ukur di emulator: cold start (`am start -W`), memori (`dumpsys meminfo`) dengan WMP besar dan raster aktif, jumlah permintaan jaringan per 10 menit. Perbaiki hanya yang terukur buruk. | — | E; HP untuk baterai |
| T11 | **Perluas test** | Celah: cetak PDF (struktur), kegagalan dataset, cache | `test/unit/*` | Test tambahan untuk T1–T8. Peta (MapLibre platform view) tidak bisa di-unit-test; diuji di emulator. | — | U |
| T12 | **Dokumen Phase 02** | — | `docs/phase2/*` | `core_gis_status`, `field_tools_status`, `map_intelligence_status`, `performance_report`, `testing_report`, `phase2_changelog`, `phase3_recommendations` (termasuk rekomendasi UI/UX untuk Phase 04 dan kecerdasan perkebunan) | — | — |

**Urutan usulan:** T1 → T4 → T5 → T6 (kecil, risiko rendah) → T2 (cetak, prioritas tinggi) → T7 → T8 → T3 → T9 → T10 → T11 berjalan di setiap tugas → T12 di akhir.
Setiap tugas menghasilkan rilis kecil (0.16.x), APK dikirim, commit dan push, lalu laporan singkat sebelum lanjut ke tugas berikutnya.

## 3. Butuh persetujuan khusus

1. **T3 Shapefile:** implementasikan (Dart murni, WGS 84 + UTM saja), atau cukup hapus klaimnya?
2. **Layer sawit dan HGU** tetap dijeda selama Phase 02, sesuai keputusan sebelumnya. Keduanya tidak dihapus dan akan ikut dicek di T9.
3. **Urutan layer:** saat ini hanya ada saklar "Gambar di bawah peta saya". Manajer urutan penuh (geser semua layer) menyentuh `style_builder`, layer panel, dan cetak, jadi termasuk perubahan arsitektur. Usulan: **tidak** di Phase 02; dirancang di Phase 04 (UI/UX).

## 4. Kecerdasan perkebunan (F): yang bisa dibangun andal dengan sumber sekarang

| Kemampuan | Data yang ada | Andal? | Usulan |
|---|---|---|---|
| Curah hujan bulanan & akumulasi N bulan di satu titik/blok | CHIRPS v3 (0,05°, bulanan) | Ya, untuk tren regional (bukan per blok: 1 piksel ≈ 5,5 km) | Prioritas 1 untuk Phase 03: akumulasi 3/6/12 bulan + perbandingan dengan normal di titik peta |
| Prakiraan cuaca | Open-Meteo | Ya, tetapi lisensi non-komersial | Tetap seperti sekarang; masalah lisensi dibawa ke Phase 03 |
| Pemantauan titik api | FIRMS | Ya (deteksi, bukan api terkonfirmasi) | Peringatan titik api dekat blok: diparkir untuk DinamikaMaps |
| Kerawanan banjir | Tidak ada sumber andal (layanan sebelumnya dihapus di 0.14) | **Tidak** | Jangan dibangun sampai ada sumber resmi yang stabil |
| Perubahan tutupan lahan | Land cover 10 m 2017–2025 | Ya, per tahun | Prioritas 2: bandingkan dua tahun di satu titik |
| Vegetasi (NDVI) | Belum ada sumber tanpa key | **Tidak** untuk sekarang | Butuh layanan berkey/berbayar atau proxy (Phase 03+) |
| Gambut | PIPPIB (kategori gambut) | Sebagian (indikatif 1:250.000) | Sudah tampil; jangan dijadikan peta gambut resmi |
| Lereng / terrain | DEM Terrarium (sudah dipakai untuk elevasi) | Ya, kasar (~30 m, atas kanopi) | Prioritas 3: lereng di titik/track dari DEM yang sama, tanpa sumber baru |

## 5. Di luar cakupan (sesuai brief)

Login Google/OAuth, signing rilis/Play Store, redesain UI penuh, multi-klien, DinamikaMaps, WebGIS, multi-tenant, AI, migrasi backend besar.
