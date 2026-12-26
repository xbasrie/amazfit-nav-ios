# Amazfit Nav iOS Companion

Versi iOS dari Android Companion [just-era/amazfit-balance2-nav](https://github.com/just-era/amazfit-balance2-nav) (MIT),
supaya navigasi turn-by-turn + peta full-screen di jam Amazfit Zepp OS (termasuk Bip 6)
bisa jalan dari iPhone, tanpa App Store — install IPA unsigned lewat LiveContainer.

## Cara kerja

Aplikasi jam (`watch-zepp`) dan Side Service di aplikasi Zepp **tidak diubah sama sekali**.
Companion iOS ini meniru protokol Android Companion persis:

- Server HTTP lokal `127.0.0.1:8765`
  - `GET /nav?zoom=16` → JSON telemetri (maneuver, jarak belokan, ETA, kecepatan, dll)
  - `GET /map.png?v=N` → PNG peta 390×450 heading-up
  - `GET /tile/{z}/{x}/{y}.png` → tile OSM
- Pencarian tujuan: Photon (komoot)
- Routing: Valhalla (motor otomatis bebas tol) — bahasa instruksi id-ID
- Peta: tile OpenStreetMap/CARTO, render manual heading-up, garis rute cyan
- Panduan suara Bahasa Indonesia (AVSpeechSynthesizer id-ID) di 150 m / 45 m / tiba

## Build

Push ke `main` → GitHub Actions (macOS) build IPA unsigned:

- Artifact: `AmazfitNavIOS-unsigned-ipa`
- Link langsung: branch `builds`, file `dist/AmazfitNavIOS-unsigned.ipa`

## Install & pakai

1. Install aplikasi jam Bip 6 versi **panah arah** (ditulis dari nol di repo ini,
   `watch-zepp/`) — scan QR ini lewat Developer Mode di aplikasi Zepp
   (Profil → Pengaturan → Tentang → ketuk logo Zepp 7×, lalu
   Profil → Perangkat Anda → Developer Mode → Scan):

   ![QR install Amazfit Nav Arrow Bip 6](assets/qr-bip-6-arrow.png)

   File `.zpk`-nya: [amazfit-nav-arrow-bip-6.zpk](https://raw.githubusercontent.com/xbasrie/amazfit-nav-ios/watch-builds/dist/amazfit-nav-arrow-bip-6.zpk)
   Tampilan jam: panah belokan besar, jarak, nama jalan, ETA, kecepatan, rambu
   batas kecepatan — tanpa peta gambar.
2. Impor `AmazfitNavIOS-unsigned.ipa` ke LiveContainer, jalankan.
3. Izinkan lokasi. Cari tujuan, pilih kendaraan, tap hasil pencarian.
4. Buka aplikasi Amazfit Nav di jam — indikator "Jam terhubung" menyala saat
   Side Service Zepp berhasil polling server lokal.

## Catatan / batasan MVP

- Di LiveContainer iOS bisa men-suspend aplikasi saat layar mati/pindah app —
  server lokal & GPS bisa berhenti. Selama navigasi, biarkan companion (atau
  LiveContainer) di depan; layar dijaga tetap menyala saat navigasi aktif.
- Belum ada: favorit/rumah/kantor, peta offline, speed limit manual, rute alternatif.
- Batas kecepatan default per kendaraan (motor/bus 60, mobil 80 km/j).
