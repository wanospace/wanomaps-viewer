# WanoMaps — Phase 01: Audit Teknis & Produk Lengkap

Versi yang diaudit: **0.15.1+16** (commit `2c723d1`, branch `main`, 5 commit belum di-push ke `origin/main`)
Tanggal audit: 4 Desember 2026 · Sifat: **read-only** (tidak ada kode, skema DB, konfigurasi Supabase, atau auth yang diubah)

> **Pembaruan (4 Des 2026, setelah persetujuan pemilik).** Riwayat sudah di-push (`2c723d1`). Perbaikan pertama dirilis di **0.15.2** (`11e87ad`):
> - **R3 selesai:** layer pemerintah mengecek servernya dulu; kalau gagal, label di peta berubah merah "… · tidak ada data". Diuji unit test + emulator.
> - **R15 selesai:** satu User-Agent dengan versi asli (`lib/app/app_info.dart`).
> - **R16 sebagian:** sisa 30 info, semuanya migrasi `material_ui`.
> - **Koreksi R11:** CI **sudah ada** sejak awal (`.github/workflows/ci.yml`: analyze, test, build debug APK). Run #9 untuk 0.15.1 **hijau**; run #4–#7 (0.4.0–0.10.0) dulu merah. Sekarang Flutter dikunci di 3.50.1. Yang belum ada: crash reporting.
> - **Temuan baru:** saat dicek, server SIGAP (PBPH) menjawab HTTP 500 *"Cannot get a connection, pool error"*. Dulu layer ini tampak kosong tanpa peringatan; kini tampil "tidak ada data". Versi PBPH Planologi (Okt 2026) tidak bisa membedakan HTI/HPH (semua `KEGIATAN = PHHK_HP`), jadi belum dipakai sebagai pengganti.
> - **Observasi UX:** label PIPPIB memakai warna legenda pertama (merah muda gambut). Warnanya mirip warna error.

**Cara membaca.** Setiap bagian memisahkan:
- **Fakta**: dibuktikan dari kode, test, server, atau pemeriksaan di emulator. Path file disebutkan.
- **Observasi**: penilaian saya dari fakta itu.
- **Rekomendasi**: belum dikerjakan. Menunggu persetujuan untuk Phase 02.

Yang tidak bisa saya buktikan saya tandai **UNKNOWN**.

**Bukti yang dipakai audit ini:**
- `flutter test`: **119 lulus, 4 dilewati** (test live, butuh `WANOMAPS_LIVE=1`). 0 gagal.
- `flutter analyze`: 45 temuan, semuanya *info* (mis. `avoid_print` di test). 0 error, 0 warning.
- Supabase (project `zbvnywrvxkrvkwdqfubt`) diperiksa read-only: `list_tables`, `list_migrations`, `pg_policies`, security advisor, performance advisor.
- Build release `app-arm64-v8a-release.apk` = **37,0 MB**.
- Pemeriksaan emulator (Android 15 x86_64) dari sesi pengembangan, dicatat di `docs/feature_status.md` dan `docs/phase2_changelog.md`.
- **Belum ada satu fitur pun yang saya verifikasi sendiri di HP fisik.**

---

## Report 01 — Executive Summary

### Fakta
- **Apa aplikasinya.** WanoMaps adalah aplikasi Flutter Android: viewer GIS lapangan.
  - Membuka paket `.wmp` dari WanoMaps Builder, PDF/GeoPDF, KML/KMZ/GPX/GeoJSON, dan MBTiles offline.
  - Menambahkan data lingkungan online:
    - titik api NASA FIRMS
    - hujan IMERG
    - curah hujan bulanan CHIRPS
    - tutupan lahan 10 m
    - prakiraan cuaca
    - peta tematik pemerintah (hidrogeologi, PIPPIB, PBPH, IUP tambang)
- **Ukuran kode.** 19.113 baris Dart di 98 file di `lib/`, ditambah 1.664 baris test.
- **Backend.** Supabase hanya dipakai untuk akun opsional:
  - satu tabel `public.profiles`
  - fungsi `delete_my_account()`
  - Proyek, foto, marker, dan track tetap di HP.
- **Akun.** `kAccountsEnabled = true` dan `kMemberLimits = false` (`lib/account/account.dart`). Login opsional, semua fitur terbuka.
- **Layer yang dijeda.** `plantation-permits` (izin sawit) dan `hgu-palm` (HGU/tutupan sawit) ada di kode tetapi tidak ditawarkan. Ini diatur oleh `kPausedGovLayers` di `lib/intel/connectors/gov_maps.dart`.
- **Signing.** APK release ditandatangani dengan **kunci debug**: `signingConfig = signingConfigs.getByName("debug")` di `android/app/build.gradle.kts`. Tidak ada keystore release.

### Observasi
1. **Inti offline sudah kuat dan teruji.** Pembaca WMP/GeoPackage, gaya, label, GeoPDF, overlay, ukur/gambar, GPS, tracking, dan ekspor semuanya punya unit test, dan sebagian besar sudah dicek di emulator.
2. **Risiko terbesar ada di luar kode inti:**
   1. Kunci signing debug.
   2. Commit belum di-push. Riwayat 0.11–0.15.1 hanya ada di laptop ini.
   3. Layanan pemerintah yang tidak resmi untuk aplikasi pihak ketiga dan bisa berubah tanpa pemberitahuan.
   4. Layer peta pemerintah gagal **diam-diam**: jika server menolak, peta hanya kosong. Kosong bisa dibaca "aman", padahal datanya tidak ada.
   5. Lisensi non-komersial pada Sentinel-2 EOX dan Open-Meteo.
3. **Banyak fitur belum diuji di HP sungguhan:** GPS di lapangan, kompas, kamera, cetak PDF, login Google native, dan email sign-up. Cetak di emulator gagal karena masalah EGL emulator.
4. **Belum siap multi-klien:** satu package name, branding "WanoMaps" ditulis langsung di beberapa file, tanpa flavor build. Konfigurasi Supabase sudah lewat `--dart-define-from-file`, dan itu dasar yang baik.

### Rekomendasi utama, urut prioritas
1. Push riwayat ke GitHub `wanospace`.
2. Buat keystore release sebelum APK disebar ke banyak orang.
3. Tambahkan Redirect URL di Supabase.
4. Uji baseline di HP fisik (Report 10).
5. Tampilkan status gagal/kosong untuk layer pemerintah.
6. Tinjau lisensi basemap untuk penggunaan perusahaan.
7. Rancang flavor multi-klien (WanoMaps / DinamikaMaps) sebelum fitur baru.

---

## Report 02 — Arsitektur yang Ada

### Fakta: struktur modul (`lib/`)

| Folder | Isi | Baris (≈) |
|---|---|---|
| `app/` | `app.dart`, tema, brand/logo, splash, Settings, i18n EN/ID (`i18n_id_data.dart`), What's new | 2.400 |
| `map/` | `map_screen.dart` (**2.282 baris**), `style_builder.dart`, basemaps, layer panel, HUD, tools ukur/gambar, search, routing, feature sheet | 4.300 |
| `wmp/` | arsip `.wmp` (zip + SHA-256), manifest, GeoPackage reader/geometry, style translator, simplify | 1.280 |
| `projects/` | import pipeline (isolate), library | 850 |
| `overlays/` | parser KML/KMZ/GPX/GeoJSON, store | 510 |
| `pdf/` | GeoPDF (georeferensi), reader | 500 |
| `intel/` | model dataset, katalog, cache HTTP, controller, sheet UI, pembacaan titik, 6 connector | 3.900 |
| `gps/` | lokasi, smoothing, kompas, recorder, tracking, profil elevasi | 1.020 |
| `geo/` | geodesi, UTM, elevasi (Terrarium) | 420 |
| `userdata/` | marker/anotasi, track, foto bergeotag (EXIF), ekspor GPX/KML/KMZ/GeoJSON | 1.300 |
| `print/` | rencana halaman, gaya cetak, konten legenda, PDF bergeoreferensi | 1.090 |
| `account/` | Supabase auth, layar akun, batas tamu (non-aktif) | 770 |
| `online/` | Nominatim (cari tempat), Valhalla (rute) | 230 |

**State management dan tes**
- State memakai Riverpod 3 (`flutter_riverpod ^3.5.0`), 29 provider.
- Peta memakai `maplibre_gl ^0.28.1`.
- Penyimpanan lokal memakai file JSON atomik dan `sqlite3` (GeoPackage, read-only).
- Test: `test/unit/` (20 file) dan `test/integration/` (2 file). Fixture `.wmp` dibuat oleh Builder (`test/fixtures/`).

### Diagram

```
                    ┌──────────────────────── HP Android ────────────────────────┐
  WanoMaps Builder  │  projects/import_service ─► wmp/ (zip, manifest, GPKG)     │
   (.wmp file) ─────┼─► project_library (disk)                                   │
  PDF/KML/GPX/...───┼─► overlays/, pdf/geopdf                                    │
                    │            │                                               │
                    │            ▼                                               │
                    │   map/style_builder ──► MapLibre style (urutan layer):     │
                    │   basemap → gambar PDF → [anchor-below-maps] → WMP →       │
                    │   file impor → raster data → titik api → data pengguna     │
                    │            ▲                    ▲                           │
                    │   map/map_screen (UI, 2.282 baris, pusat semua alur)       │
                    │      │        │          │           │                      │
                    │   gps/     userdata/   print/      intel/intel_controller  │
                    │                                     │  http_cache (40 MB)   │
                    └─────────────────────────────────────┼──────────────────────┘
                                                          │ internet
      ┌──────────────┬──────────────┬──────────────┬──────┴───────┬─────────────────┐
   NASA FIRMS    NASA GIBS      CHC UCSB      Esri ImageServer  Open-Meteo     Pemerintah RI
   (CSV)         (IMERG WMTS)   (CHIRPS COG)  (land cover)      (JSON)         Satu Peta BIG (ArcGIS)
                                                                               Planologi (ArcGIS)
   Basemap: OSM, EOX S2, AWS Terrain, OpenTopoMap        Online: Nominatim,    SIGAP (WMS)
   Akun: Supabase Auth + profiles (PKCE, secure storage)  Valhalla
```

### Observasi
- **`map_screen.dart` adalah "god class".** UI peta, sinkronisasi layer raster, cetak, HUD, dan alur tool semuanya di satu file 2.282 baris (12 `setState`). Ini titik regresi tertinggi.
- **Connector data sudah rapi dan seragam.** Setiap connector punya `DatasetDef` (`lib/intel/dataset.dart`) dengan provider, lisensi, cakupan, resolusi, periode, dan keterbatasan. Polanya baik untuk ditambah.
- **Tidak ada lapisan backend sendiri.** Semua penyedia data dipanggil langsung dari HP. Tidak ada proxy, tidak ada health check pusat.

---

## Report 03 — Feature Inventory

Status:
- **VW** = VERIFIED WORKING, dengan tingkat bukti di kolom bukti (unit test / emulator).
- **PW** = PARTIALLY WORKING
- **UI** = UI ONLY
- **BR** = BROKEN
- **UNK** = UNKNOWN

"HP fisik: UNK" berarti belum dicek di HP sungguhan.

| # | Fitur | Status | Bukti / file | Online/offline | Keterbatasan & risiko regresi |
|---|---|---|---|---|---|
| 1 | Buka `.wmp` (zip, manifest, SHA-256, zip-slip guard) | VW (test + emulator) | `lib/wmp/wmp_archive.dart`, `wmp_manifest.dart`, `test/unit/wmp_core_test.dart`, `test/integration/import_test.dart` | Offline | Perubahan format Builder → wajib cek fixture |
| 2 | Pembaca GeoPackage + geometri | VW (test) | `lib/wmp/gpkg_reader.dart`, `gpkg_geometry.dart` | Offline | Geometri sangat besar disederhanakan hanya untuk tampilan (`simplify.dart`) |
| 3 | Terjemahan gaya WMP → MapLibre, label rule-based | VW (test + emulator) | `lib/wmp/style_translator.dart` | Offline (glyph dari aset) | Bergantung versi gaya Builder |
| 4 | Library proyek (impor, info, hapus, thumbnail) | VW (emulator) | `lib/projects/` | Offline | Paket asli pemilik: 7/7 layer dalam 5 detik |
| 5 | Overlay KML/KMZ/GPX/GeoJSON | VW (test + emulator) | `lib/overlays/geo_parsers.dart` | Offline | Hanya WGS 84; KML GroundOverlay belum ditempatkan |
| 6 | PDF reader + GeoPDF | VW (test + emulator) | `lib/pdf/geopdf.dart`, `test/unit/geopdf_test.dart` | Offline | GeoPDF gaya LGIDict belum didukung |
| 7 | Basemap OSM / Sentinel-2 / Terrain / Topo / URL sendiri / MBTiles | VW (emulator) | `lib/map/basemaps.dart`, `offline_basemaps.dart` | Online, kecuali MBTiles | Lisensi S2 non-komersial; impor MBTiles belum dicek manual |
| 8 | Panel layer, legenda, identify + highlight | VW (emulator) | `lib/map/layer_panel.dart`, `feature_sheet.dart` | Offline | — |
| 9 | Marker (crosshair, GPS, koordinat DD/DMS/UTM), 46 simbol | VW (test + emulator) | `lib/userdata/annotation*.dart`, `test/unit/utm_test.dart` | Offline | GPS nyata: UNK |
| 10 | Foto marker + stempel koordinat/nama tempat + EXIF | VW (emulator) | `lib/userdata/marker_photos.dart`, `geophoto_core.dart` | Nama tempat butuh online | Kamera HP fisik: UNK |
| 11 | Ukur jarak/luas, gambar titik/garis/poligon | VW (test + emulator) | `lib/map/tools.dart`, `test/unit/tools_test.dart` | Offline | Gambar garis/poligon belum dicek manual terpisah |
| 12 | GPS: posisi, akurasi, arah, follow, smoothing | VW (test + emulator) | `lib/gps/` | Offline | HP fisik: UNK |
| 13 | Kompas heading-up | VW (emulator) | `lib/gps/compass.dart` | Offline | Sensor HP fisik: UNK |
| 14 | Rekam track (foreground service, layar mati), elevasi | VW (emulator) | `lib/gps/recorder.dart`, `tracking_sheet.dart`, `lib/geo/elevation.dart` | Rekam offline; profil elevasi butuh tile online/cache | Baterai/sesi panjang di HP fisik: UNK |
| 15 | Ekspor GPX/KML/KMZ/GeoJSON | PW | `lib/userdata/export.dart` | Offline | GPX dicek di emulator; KML/KMZ/GeoJSON hanya unit test |
| 16 | Cari: koordinat, marker, atribut (offline); tempat via Nominatim | VW (emulator) | `lib/map/search_sheet.dart`, `lib/online/online.dart` | Campuran | Nominatim: maks 1 req/detik |
| 17 | Rute Valhalla (jalan kaki/mobil) | VW (emulator) | `lib/map/route_panel.dart` | Online | Server demo FOSSGIS, fair use, tanpa SLA |
| 18 | Cetak PDF bergeoreferensi (A4/A3, legenda, grid DMS, watermark) | PW | `lib/print/`, `test/unit/print_test.dart` | Offline untuk data lokal | Lulus di 0.11; **di 0.14+ snapshot di emulator gagal (EGL)**. HP fisik: UNK |
| 19 | "Gambar di bawah peta saya" (urutan layer) | PW | `kBelowMapsAnchor` di `style_builder.dart`, `map_screen.dart` `_pushRasters` | — | Urutan cetak diuji unit test; urutan live dengan WMP asli belum dicek |
| 20 | Katalog data (cari, filter, favorit, detail) | VW (test + emulator) | `lib/intel/catalog.dart`, `intel_sheets.dart` | Online | — |
| 21 | Titik api FIRMS | VW (emulator, terhadap file NASA) | `lib/intel/connectors/firms.dart` | Online + salinan cache | Bukan api terkonfirmasi (sudah tertulis di aplikasi) |
| 22 | Hujan sekarang IMERG | VW (emulator) | `connectors/rain.dart` | Online | Terlambat 4–6 jam; maks zoom 6 |
| 23 | Curah hujan bulanan CHIRPS | PW | `connectors/chirps.dart`, `chirps_test.dart` | Online | Unit test + live test lulus; tampil di emulator belum dicek (server pernah 429) |
| 24 | Tutupan lahan 10 m 2017–2025 | VW (emulator) | `connectors/landcover.dart` | Online | — |
| 25 | Prakiraan cuaca (Open-Meteo) | VW (emulator) | `connectors/weather.dart` | Online, cache 30 menit | Lisensi non-komersial |
| 26 | Baca data di satu titik | VW (test + emulator) | `lib/intel/point_reading.dart`, `point_data_sheet.dart` | Online | — |
| 27 | Hidrogeologi (produktivitas, litologi) | VW (emulator) | `gov_maps.dart` `hydro-prod`/`hydro-litho` | Online | Bergantung server BIG |
| 28 | PIPPIB 2026 periode II | VW (emulator, 0.15.0) | `gov_maps.dart` `pippib` (Planologi) | Online | Identify memakai alias field |
| 29 | PBPH (HTI/HPH) | VW (emulator) | `gov_maps.dart` `pbph` (SIGAP WMS) | Online | **Data September 2024**; versi Planologi Okt 2026 tersedia tetapi belum dipakai |
| 30 | IUP tambang + nama perusahaan | VW (emulator) | `gov_maps.dart` `iup-mining` | Online | Label bisa terpotong di tepi tile |
| 31 | Izin sawit | **Dijeda** | `kPausedGovLayers` | — | Hanya sebagian kabupaten |
| 32 | HGU & tutupan sawit (PITTI) | **Dijeda** | `kPausedGovLayers` | — | Menunggu diskusi |
| 33 | Akun email + password | UNK | `lib/account/account.dart` | Online | SMTP/konfirmasi email belum diuji |
| 34 | Login Google (native, 0.15) | UNK | `_nativeGoogleSignIn()` | Online | Belum diuji. Butuh Redirect URL di Supabase dan SHA-1 kunci signing terdaftar di Google Cloud (Android client) |
| 35 | Hapus akun | VW (server) | `delete_my_account()` | Online | Panggilan tanpa login ditolak (42501) |
| 36 | Batas tamu / fitur member | UI (dimatikan) | `lib/account/limits.dart`, `kMemberLimits=false` | — | Kode ada, test ada (`member_limits_test.dart`) |
| 37 | Bahasa Indonesia | VW (test) | `i18n_id_data.dart`, `test/unit/i18n_test.dart` | — | Setiap teks baru wajib diterjemahkan |
| 38 | Buka `.wmp` dari aplikasi lain (intent) | **Tidak ada** | Manifest hanya punya intent login-callback | — | Belum dibuat |
| 39 | Splash beranimasi, What's new | VW (emulator) | `lib/app/brand.dart`, `whats_new.dart` | — | — |

---

## Report 04 — GIS & Data Provider Inventory

Jenis data: **L** = live/near-real-time · **H** = historis · **F** = prakiraan · **R** = referensi · **A** = analitis (turunan).

| Penyedia / layer | Endpoint (dari kode) | Format | Resolusi | Cakupan | Waktu | Update | Auth | Batasan | Cache | Penanganan gagal | Jenis | Status |
|---|---|---|---|---|---|---|---|---|---|---|---|---|
| NASA FIRMS | `firms.modaps.eosdis.nasa.gov/data/active_fire/...SouthEast_Asia_{24h,48h,7d}.csv` | CSV | 375 m / 1 km | SE Asia, difilter area | 24 jam–7 hari | Beberapa kali/hari, ~3 jam | Tanpa key | Atribusi | 20 menit disk | Salinan lama + umur ditampilkan (`http_cache.dart`) | L | Aktif |
| NASA GIBS IMERG | `gibs.earthdata.nasa.gov/wmts/epsg3857/best` | PNG WMTS | ~10 km | 60°N–60°S | 30 menit terbaru | 30 menit, terlambat 4–6 jam | Tanpa key | — | Cache tile MapLibre | Tile kosong | L | Aktif |
| CHIRPS v3 + CHPclim | `data.chc.ucsb.edu/products/CHIRPS/v3.0/monthly/global/cogs` | GeoTIFF COG (LZW) | 0,05° (~5,5 km) | Daratan 60°N–60°S | Bulanan, 24 bulan | Minggu ke-3 bulan berikut | Tanpa key | Rate limit (429 teramati) | Disk | Error tampil; nodata transparan | H / A (% normal) | Aktif |
| Esri/IO Land Cover | `ic.imagery1.arcgis.com/.../Sentinel2_10m_LandCover/ImageServer` | Gambar ImageServer | 10 m | Global | 2017–2025 | Tahunan | Tanpa key | CC BY 4.0 | Cache tile | Tile kosong | H | Aktif |
| Open-Meteo | `api.open-meteo.com/v1/forecast` | JSON | 2–25 km (model) | Global | Sekarang + 3 hari | Beberapa kali/hari | Tanpa key | **Non-komersial** | 30 menit | Error tampil | F | Aktif |
| Satu Peta BIG: hidrogeologi | `kspservices.big.go.id/satupeta/rest/services/PUBLIK/SUMBER_DAYA_ALAM_DAN_LINGKUNGAN/MapServer` | ArcGIS export PNG 512 | ~1:250.000 | Indonesia | Kompilasi | Jarang | Tanpa key | Batas URL ~8.000 karakter | Cache tile MapLibre | **Tidak terdeteksi**: status selalu OK | R | Aktif |
| Satu Peta BIG: IUP | `.../PERIZINAN_DAN_PERTANAHAN/MapServer` | ArcGIS `dynamicLayers` | Batas izin | Indonesia | Edisi di server | Tidak teratur | Tanpa key | Field label hilang = gambar kosong | idem | idem | R | Aktif |
| Satu Peta BIG: izin sawit | idem, 29 sublayer dalam 6 bagian | ArcGIS | Batas izin | Sebagian kabupaten | — | — | — | — | — | — | R | **Dijeda** |
| Satu Peta BIG: PITTI HGU | `.../PERENCANAAN_RUANG/MapServer` layer 98 | ArcGIS | Indikatif | Indonesia | Kepmenko 134/2022 | — | — | Tanpa nama perusahaan | — | — | R | **Dijeda** |
| Planologi: PIPPIB | `geoportal.planologi.kehutanan.go.id/.../Peta_Interaktif_2026/PIPPIB_AR_250K/MapServer` | ArcGIS export | 1:250.000 | Indonesia | 2026 periode II | 2× setahun | Tanpa key | Query dimatikan; identify OK | Cache tile | Tidak terdeteksi | R | Aktif |
| SIGAP: PBPH | `sigap.kehutanan.go.id/sigap-forge-2026/geoserver/ows` (`pbph_ar_50k_0924`) | WMS + SLD | 1:50.000 | Indonesia | Sep 2024 | Tidak teratur | Tanpa key | Nama path "sigap-forge-2026" bisa berubah | Cache tile | Tidak terdeteksi | R | Aktif (data lama) |
| OSM tiles | `tile.openstreetmap.org` | PNG XYZ | z19 | Global | Terkini | Kontinu | — | Kebijakan pemakaian OSMF (ringan) | Cache MapLibre | Badge Offline | R | Aktif |
| EOX Sentinel-2 cloudless | `tiles.maps.eox.at` | JPEG XYZ | ~10 m | Global | Mosaik 2023 | Tahunan | — | **CC BY-NC-SA, non-komersial**; tidak tajam di zoom dekat | Cache | Badge Offline | H | Aktif |
| AWS Terrain Tiles | `s3.amazonaws.com` (terrarium) | PNG DEM | ~30 m | Global | Statis | Tidak | — | Atribusi | Cache + disk (elevasi z12) | — | R / A (hillshade) | Aktif |
| OpenTopoMap | `tile.opentopomap.org` | PNG XYZ | z17 | Global | OSM | Tidak teratur | — | Server relawan, pemakaian ringan | Cache | Badge | R | Aktif |
| Nominatim | `nominatim.openstreetmap.org/search`, `/reverse` | JSON | — | Global | — | — | UA wajib | 1 req/detik, tanpa autocomplete | — | Pesan error | R | Aktif |
| Valhalla FOSSGIS | `valhalla1.openstreetmap.de/route` | JSON | — | Global | — | — | — | Demo, fair use | — | Pesan error | A | Aktif |
| Esri World Imagery / Google | — | — | — | — | — | — | Butuh key/akun | — | — | — | — | **Tidak ada** (dibatalkan, tidak ada key) |

### Observasi
- **Hampir semua sumber tanpa key, dan itu sesuai aturan** "jangan taruh key di aplikasi". FIRMS sengaja memakai CSV publik tanpa MAP_KEY (`firms.dart`).
- **Layer pemerintah (`GovConnector.fetch` di `gov_maps.dart`) selalu `FetchStatus.ok`.** Aplikasi tidak tahu kalau server down, menolak (HTTP 400), atau memberi gambar kosong. Ini bertentangan dengan prinsip "missing data ≠ aman".
- **User-Agent tidak konsisten.** `lib/online/online.dart` memakai `WanoMaps/0.11`, sedangkan `lib/intel/http_cache.dart` memakai `WanoMaps/0.15`.
- **Tile raster bergantung pada cache bawaan MapLibre.** Tidak ada pengaturan ukuran cache atau unduh offline. Offline untuk layer data: UNKNOWN di HP fisik.

---

## Report 05 — Supabase Audit & Kesiapan Multi-Klien

### Fakta (diperiksa read-only)
- **Project.** `zbvnywrvxkrvkwdqfubt` (ap-southeast-2).
- **Migrations.** `20261203125833 member_profiles` dan `20261203125906 revoke_rls_auto_enable_rpc`. File sumber: `supabase/migrations/20261203130000_member_profiles.sql`.
- **Tabel `public.profiles`.** Kolom `id` (FK `auth.users`), `display_name` (≤ 80 karakter), `created_at`, `updated_at`. RLS aktif, 1 baris.
- **Policy.** `members read own profile` (SELECT) dan `members update own profile` (UPDATE), keduanya `auth.uid() = id`, role `authenticated`. Tidak ada INSERT/DELETE untuk klien; baris dibuat oleh trigger sign-up.
- **Fungsi `delete_my_account()`.** `SECURITY DEFINER`, `search_path = ''`, menghapus `auth.users` milik pemanggil. EXECUTE hanya untuk `authenticated`.
- **Security advisor:**
  1. WARN: `delete_my_account` bisa dijalankan user login. **Ini disengaja.**
  2. WARN: *Leaked password protection* mati.
- **Performance advisor:** bersih.
- **Klien:**
  - URL dan *publishable key* masuk lewat `--dart-define-from-file=config/supabase.json`. File ini di-gitignore, tidak ada di repo.
  - Sesi disimpan di `flutter_secure_storage` (Keystore).
  - Alur PKCE.
- **Redirect.** `kAuthRedirect = 'com.wanospace.wanomaps://login-callback'` (`account.dart`). **Belum** terdaftar di Supabase Redirect URLs, sehingga Supabase jatuh ke Site URL `localhost:3000` (error yang dilaporkan pemilik).
- **Google native.** `GOOGLE_WEB_CLIENT_ID` sekarang ada di build config. Agar akun Google bisa memilih, Google Cloud juga butuh **Android OAuth client** dengan package `com.wanospace.wanomaps_viewer` dan SHA-1 kunci yang menandatangani APK. Saat ini itu kunci debug laptop. Status: UNKNOWN.

### Kesiapan multi-klien (WanoMaps / DinamikaMaps)

| Item | Ditulis langsung di | Siap? |
|---|---|---|
| Package / applicationId `com.wanospace.wanomaps_viewer` | `android/app/build.gradle.kts` (namespace + applicationId) | Tidak: satu-satunya, tanpa flavor |
| Skema deep link `com.wanospace.wanomaps` | `AndroidManifest.xml`, `account.dart` `kAuthRedirect` | Tidak |
| Nama "WanoMaps" | `AndroidManifest.xml` label, `app.dart`, `map_screen.dart` (2×), `style_builder.dart`, `print_pdf.dart`, `export.dart`, `geophoto_core.dart`, `marker_photos.dart` (album galeri), User-Agent (2×) | Tidak |
| Warna/logo brand | `lib/app/brand.dart` (`kBrandGold`, `kBrandDark`), `theme.dart` (`kBrandTeal`), `assets/brand/` | Sebagian: konstanta terpusat, tetapi satu set |
| URL/key Supabase | dart-define per build | **Ya**: cukup file config lain per klien |
| Katalog data | `lib/intel/catalog.dart` (const) | Sebagian: bisa difilter per klien, belum ada mekanismenya |
| Fitur khusus DinamikaMaps | `parked/dinamikamaps/` (proximity hotspot ke blok) | Diparkir, di luar build |

### Observasi
- **Skema Supabase minimal dan aman** untuk kebutuhan sekarang (akun opsional, tanpa data lokasi di server).
- **Multi-tenant (org, peran, berbagi proyek) belum ada sama sekali.** Itu wajar untuk fase ini.
- **Proyek Supabase terpisah per klien mudah dari sisi aplikasi** (config per flavor). Bagian yang memakan kerja adalah identitas Android: package, skema, label, ikon, kunci signing, OAuth client.

### Rekomendasi
1. Tambahkan Redirect URL (pemilik, di dashboard).
2. Nyalakan leaked password protection.
3. Siapkan Android OAuth client setelah keystore release dibuat, dengan SHA-1 release.
4. Untuk multi-klien: Android product flavors + `config/<klien>.json` + `BrandConfig` (nama, warna, logo, skema, katalog yang diizinkan). Lihat Phase C di Report 09.

---

## Report 06 — Penilaian UI/UX

Catatan: bagian ini **observasi** dari kode dan tangkapan layar emulator selama pengembangan, bukan uji pengguna. Uji dengan pengguna lapangan: UNKNOWN.

### Kekuatan (fakta dari kode)
- **Peta sebagai layar utama.** Ada tombol "sembunyikan semua tombol" untuk melihat peta penuh.
- **Kejujuran data konsisten.** Setiap dataset punya deskripsi, lisensi, dan keterbatasan (`DatasetDef.limitations`), contohnya "bukan api terkonfirmasi" dan "awan menyembunyikan api".
- **Bahasa Indonesia penuh.** `i18n_test.dart` memastikan setiap `tr()` punya terjemahan.
- **Tema terang/gelap** dengan token di `lib/app/theme.dart`.
- **Pill status layer** di peta: legenda, transparansi, waktu data.

### Masalah / observasi
1. **Layer pemerintah yang gagal tampak sama dengan "tidak ada data di sini".** Ini masalah UX dan kejujuran data (Report 04).
2. **Banyak fungsi bertumpuk di satu layar.** Katalog, layer panel, tool, HUD, dan cetak semua dari `map_screen.dart`. Penemuan fitur oleh pengguna baru: UNKNOWN (belum ada uji).
3. **Urutan layer hanya bisa diatur lewat sakelar "Gambar di bawah peta saya"** per layer data. Belum ada daftar urutan tunggal yang bisa digeser untuk WMP, PDF, data, dan impor (permintaan pemilik sebelumnya).
4. **Basemap satelit tidak tajam di zoom dekat** (EOX 10 m), keluhan pemilik. Imagery resolusi tinggi butuh penyedia berbayar atau ber-key.
5. **Teks deskripsi katalog panjang.** Di layar HP kecil keterbacaannya: UNKNOWN.
6. **Aksesibilitas** (ukuran target sentuh, TalkBack, kontras di bawah matahari): belum diaudit, UNKNOWN.

---

## Report 07 — Penilaian Performa

### Fakta
- **APK arm64 release 37,0 MB** (x86_64 38,8 MB). Split per ABI sudah dipakai.
- **Impor paket asli pemilik:** 7 layer dalam 5 detik di isolate latar (`import_service.dart`).
- **Penyederhanaan geometri untuk tampilan:** SK_Kawasan 1.546.621 → 360.977 vertex.
- **Tile pemerintah 512 px** (`kGovTileSize`): seperempat jumlah request dibanding 256 px.
- **Panjang URL `dynamicLayers` diuji < 7.800 karakter** (`gov_urls_test.dart`). Server menolak di atas ~8.000.
- **Cache HTTP data 40 MB**, LRU berdasarkan umur (`http_cache.dart`). FIRMS di-cache 20 menit, cuaca 30 menit.
- **Timeout cetak:** snapshot 120 detik, pergantian gaya 20 detik (`map_screen.dart` ±baris 1881–1883).

### UNKNOWN (perlu diukur di HP fisik)
- Waktu cold start
- Memori dengan WMP besar dan beberapa raster aktif
- FPS saat pan/zoom
- Konsumsi baterai saat tracking jam-jaman
- Waktu cetak A3
- Pemakaian data seluler per sesi

### Observasi
- **Setiap layer pemerintah aktif menambah request ke server yang lambat.** Izin sawit dulu 6 request per tile, sekarang dijeda. Beberapa layer sekaligus di sinyal lemah bisa terasa lambat.
- **`map_screen.dart` membangun ulang banyak hal lewat `setState`.** Profiling jank: UNKNOWN.

---

## Report 08 — Technical Risk Register

| # | Risiko | Tingkat | Bukti | Dampak | Mitigasi yang disarankan |
|---|---|---|---|---|---|
| R1 | APK release ditandatangani kunci debug | **Critical** | `build.gradle.kts` `signingConfigs.getByName("debug")` | Tidak bisa ke Play Store. Jika laptop/kunci hilang, pengguna harus uninstall untuk update. Kunci debug bukan identitas yang aman. SHA-1 untuk Google sign-in terikat ke kunci ini. | Keystore release disimpan aman (pemilik), `key.properties` di-gitignore |
| R2 | 5 commit (0.12.0–0.15.1) hanya ada di laptop | **High** | `git status`: ahead 5 | Kehilangan riwayat bila disk rusak | Push ke `wanospace/wanomaps-viewer` (menunggu izin) |
| R3 | Layer pemerintah gagal diam-diam — **SELESAI di 0.15.2** | ~~High~~ | `GovConnector.fetch` selalu `FetchStatus.ok` | Peta kosong dibaca "tidak ada izin/PIPPIB di sini" | Health check/probe tile + status "tidak tersedia" |
| R4 | Ketergantungan endpoint pemerintah tak resmi (path berubah, mis. `sigap-forge-2026`, `Peta_Interaktif_2026`) | **High** | `gov_maps.dart` konstanta URL | Layer hilang tanpa rilis aplikasi | Konfigurasi URL jarak jauh (Supabase/JSON) + pemantauan |
| R5 | Login belum berfungsi end-to-end | **High** | Redirect URL belum terdaftar; native Google belum diuji | Pengguna tidak bisa daftar/masuk | Langkah dashboard pemilik + uji HP |
| R6 | Cetak PDF belum terverifikasi sejak 0.14 di perangkat | **High** | Emulator: EGL no context → timeout 120 detik | Fitur utama bisa rusak di lapangan | Uji di HP fisik (Report 10) |
| R7 | Lisensi non-komersial (EOX S2 CC BY-NC-SA, Open-Meteo) dipakai untuk kerja perusahaan | **High** (hukum) | `basemaps.dart`, `weather.dart` `license` | Pelanggaran lisensi saat dipakai komersial | Tinjau penggunaan; alternatif berlisensi / langganan |
| R8 | `map_screen.dart` 2.282 baris | **Medium** | wc | Regresi saat menambah fitur | Pecah bertahap dengan test baseline |
| R9 | Banyak fitur hanya diverifikasi di emulator | **Medium** | `docs/feature_status.md` | Bug GPS/kamera/kompas/baterai di lapangan | Checklist HP fisik |
| R10 | Layanan publik gratis dengan batas (OSM tiles, Nominatim, Valhalla demo, CHC 429) | **Medium** | `online.dart`, `basemaps.dart` | Diblokir saat pengguna bertambah | Proxy/cache sendiri atau penyedia berbayar saat skala naik |
| R11 | Belum ada crash reporting (CI **sudah ada** dan hijau, koreksi) | **Medium** | `.github/workflows/ci.yml`; tidak ada SDK crash | Crash di lapangan tidak terlihat | Crash reporting yang menghormati privasi |
| R12 | Data PBPH September 2024 | **Medium** | `pbph` period | Konsesi baru tidak tampil | Pindah ke Planologi Okt 2026 setelah nilai KEGIATAN diketahui |
| R13 | Branding/package ditulis langsung | **Medium** | Report 05 | DinamikaMaps butuh fork manual | Flavor + BrandConfig |
| R14 | Leaked password protection mati | **Low** | Security advisor | Kata sandi bocor bisa dipakai | Nyalakan di dashboard |
| R15 | User-Agent tidak konsisten — **SELESAI di 0.15.2** | ~~Low~~ | `online.dart`, `http_cache.dart` | Kecil, tetapi melanggar semangat kebijakan Nominatim | Satu konstanta dari versi aplikasi |
| R16 | 45 info analyzer — **15 dibereskan di 0.15.2**, sisa 30 (`material_ui`) | **Low** | `flutter analyze` | Kebersihan kode | Bersihkan bertahap |
| R17 | Label ArcGIS terpotong di tepi tile | **Low** | changelog 0.14.0 | Estetika | Diterima / tile lebih besar |

---

## Report 09 — Roadmap (usulan, belum disetujui)

Prinsip untuk setiap perubahan:
- Jangan merusak interoperabilitas WMP.
- Data nyata saja.
- Data hilang ≠ aman.
- Tidak ada key di aplikasi.

### Phase A — Stabilisasi & baseline

| Perubahan | Alasan | Manfaat | Modul | Dependensi | Risiko regresi | Pengujian |
|---|---|---|---|---|---|---|
| Push riwayat | R2 | Cadangan | git | Izin pemilik | Tidak ada | `git log origin/main` |
| Keystore release | R1 | Siap distribusi, SHA-1 stabil | `android/app/build.gradle.kts` | Pemilik membuat/menyimpan kunci | Install di atas APK lama gagal (beda kunci): perlu uninstall sekali | Install bersih + update |
| Redirect URL + Android OAuth client | R5 | Login berfungsi | Dashboard Supabase/Google | Keystore | Tidak ada di kode | Daftar email, login Google di HP |
| Jalankan checklist Report 10 di HP | R6, R9 | Baseline nyata | — | — | — | Report 10 |
| ~~CI (analyze + test)~~ sudah ada; Flutter dikunci 3.50.1 | R11 | — | `.github/workflows/ci.yml` | — | — | Run hijau |

### Phase B — Kejujuran & ketahanan data

| Perubahan | Alasan | Manfaat | Modul | Dependensi | Risiko | Pengujian |
|---|---|---|---|---|---|---|
| Probe/health layer pemerintah + status "tidak tersedia" | R3 | Peta kosong tidak disalahartikan | `gov_maps.dart`, `intel_controller.dart`, pill UI | — | Request tambahan | Unit test status + server dimatikan (mock) |
| URL layer bisa diperbarui tanpa rilis (config jarak jauh) | R4 | Layer pulih cepat | `gov_maps.dart`, Supabase (tabel config read-only) | Phase A | Config salah = layer hilang | Fallback ke konstanta |
| PBPH ke Planologi 2026 | R12 | Data terbaru | `gov_maps.dart` | Nilai KEGIATAN diketahui | Warna/legenda berubah | Bandingkan dengan SIGAP |
| Tinjau lisensi basemap + keputusan imagery resolusi tinggi | R7, keluhan zoom | Legal + tajam | `basemaps.dart` | Keputusan & biaya pemilik | — | Uji tile + atribusi |
| Satu User-Agent | R15 | Kepatuhan | `online.dart`, `http_cache.dart` | — | Tidak ada | Unit test |

### Phase C — Arsitektur multi-klien

| Perubahan | Alasan | Manfaat | Modul | Dependensi | Risiko | Pengujian |
|---|---|---|---|---|---|---|
| Android flavors `wanomaps` / `dinamikamaps` | R13 | Dua aplikasi dari satu kode | gradle, manifest | Keystore per aplikasi | Package berubah = aplikasi baru | Build kedua flavor, install berdampingan |
| `BrandConfig` (nama, warna, logo, skema deep link, album) | R13 | Tidak ada string brand tersebar | `app/brand.dart`, file di Report 05 | Flavors | Teks/ikon salah | Golden/snapshot test per flavor |
| Config Supabase per klien | Proyek terpisah | Data klien terpisah | `config/<klien>.json` | Project Supabase baru | Salah config = login ke proyek lain | Test startup membaca URL |
| Katalog per klien | Fitur plantation ke DinamikaMaps | Pemisahan produk | `catalog.dart`, `parked/dinamikamaps` | BrandConfig | Layer hilang di klien | Unit test daftar dataset |

### Phase D — UX & struktur kode

| Perubahan | Alasan | Manfaat | Modul | Dependensi | Risiko | Pengujian |
|---|---|---|---|---|---|---|
| Pecah `map_screen.dart` (raster sync, cetak, HUD, tools) | R8 | Perubahan lebih aman | `lib/map/` | Phase A baseline | **Tinggi**: inti aplikasi | Seluruh test + checklist HP |
| Manajer urutan layer tunggal (geser) | Permintaan pemilik | Kontrol penuh WMP/PDF/data | `style_builder.dart`, layer panel, `print_style.dart` | Refactor di atas | Urutan cetak ≠ layar | Test urutan cetak + manual |
| Buka `.wmp` dari WhatsApp/File manager (intent) | Fitur hilang (#38) | Alur lapangan lebih cepat | manifest, `import_service.dart` | — | Izin file | Uji dari WhatsApp/Files |
| Audit aksesibilitas & sinar matahari | Report 06 | Keterbacaan lapangan | `theme.dart` | — | Tampilan berubah | Uji di luar ruangan |

### Phase E — Backend WanoMaps

Fitur yang direncanakan:
- Proxy penyedia data (key tetap di server, mis. FIRMS MAP_KEY bila perlu)
- Cache bersama
- Org/peran dengan RLS
- Berbagi proyek
- Notifikasi titik api

| Aspek | Isi |
|---|---|
| Modul | Supabase Edge Functions, tabel baru dengan RLS, `account/` |
| Dependensi | Phase A–C |
| Risiko regresi | Privasi lokasi; biaya |
| Pengujian | Advisor Supabase, test RLS per peran |

### Phase F — DinamikaMaps & WebGIS
- Fitur kebun/blok, format `.dmp`, dan WebGIS untuk klien.
- Dibangun di atas flavor (Phase C) dan backend (Phase E).
- Terpisah dari WanoMaps sesuai keputusan pemilik.

---

## Report 10 — Baseline & Regression Checklist

Jalankan di **HP fisik** sebelum dan sesudah setiap perubahan Phase 02. Catat ✓/✗, model HP, versi Android, dan versi aplikasi.

**Otomatis (wajib lulus)**
- [ ] `flutter analyze`: 0 error, 0 warning (baseline 0.15.2: 30 info, semua `material_ui`)
- [ ] `flutter test`: baseline 125 lulus, 4 dilewati (0.15.2)
- [ ] `WANOMAPS_LIVE=1 flutter test test/integration/chirps_live_test.dart` (butuh internet)
- [ ] Build release arm64 berhasil, ukuran ≈ 37 MB

**Data proyek (offline, mode pesawat)**
- [ ] Impor `Builder.wmp` asli: semua layer terbaca, laporan impor 0 error
- [ ] Gaya kategori SK_Kawasan sama dengan QGIS; label blok terbaca di z15+
- [ ] Ketuk fitur → atribut lengkap + highlight kuning
- [ ] Buka GeoPDF → posisi tepat di atas WMP
- [ ] Impor KML, GPX, GeoJSON → tampil, label nama, identify
- [ ] Basemap MBTiles offline tampil

**GPS & lapangan**
- [ ] Posisi GPS dan lingkaran akurasi sesuai kenyataan
- [ ] Panah arah dan kompas heading-up benar
- [ ] Rekam track 30 menit dengan layar mati → titik terus bertambah; elevasi dan profil muncul
- [ ] Marker di GPS, di crosshair, dan dari koordinat UTM
- [ ] Foto marker: stempel koordinat/nama tempat, EXIF GPS, masuk album galeri
- [ ] Ukur luas poligon: hasil masuk akal dibanding data WMP

**Data online**
- [ ] FIRMS menyala, titik sesuai situs FIRMS, umur data tertulis
- [ ] Hujan sekarang, CHIRPS (bulan terakhir), tutupan lahan 2025, cuaca
- [ ] Hidrogeologi, PIPPIB II, PBPH, IUP tambang (dengan nama perusahaan) tampil di area Kaltim
- [ ] Izin sawit dan HGU **tidak** muncul di katalog (dijeda)
- [ ] "Gambar di bawah peta saya": layer data berada di bawah WMP, di atas PDF
- [ ] Mode pesawat: layer pemerintah menyatakan "tidak ada data", bukan kosong diam-diam *(0.15.2: lulus di emulator untuk server yang gagal; mode pesawat di HP fisik belum dicek)*

**Cetak & ekspor**
- [ ] Cetak A4 lanskap dan A3 potret selesai < 2 menit; legenda tanpa nama file PDF; grid DMS; watermark tidak menimpa label
- [ ] PDF terbuka di QGIS/GDAL dengan georeferensi benar
- [ ] Ekspor GPX/KML/KMZ/GeoJSON terbuka di QGIS

**Akun**
- [ ] Login Google memakai lembar akun ponsel → kembali ke aplikasi (bukan localhost)
- [ ] Daftar email → email konfirmasi → masuk
- [ ] Ubah nama tampilan; keluar; hapus akun

**Umum**
- [ ] Bahasa Indonesia di semua layar baru
- [ ] Tema gelap terbaca
- [ ] What's new hanya menampilkan versi terbaru
- [ ] Update di atas versi sebelumnya tanpa kehilangan proyek, marker, atau track

---

*Audit selesai. **Phase 02 belum dimulai.** Tidak ada kode yang akan diubah sebelum pemilik memberi persetujuan eksplisit atas item yang dipilih.*
