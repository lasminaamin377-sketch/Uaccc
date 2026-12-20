# Soundcard USB virtual (UAC2 + dummy_hcd) untuk Galaxy M31 (SM-M315F)

Membangun dua modul kernel: `dummy_hcd.ko` dan `usb_f_uac2.ko`.
Belum pernah diuji. Build bisa gagal di tahap mana pun; kirim log-nya.

## Langkah
1. Di HP (Termux): `zcat /proc/config.gz > /sdcard/Download/stock_config`
2. Buat repo GitHub, unggah isi zip ini, lalu unggah `stock_config` ke folder `config/`.
3. Unduh kode sumber kernel SM-M315F (Android 12) dari opensource.samsung.com.
4. Di repo: Releases > buat Release dengan tag `src`, lampirkan paket Samsung itu (maks 2 GB).
5. Actions > "Build modul soundcard USB virtual" > Run workflow. Isi `asset_name` dengan nama file paket.
6. Unduh artifact `uac2-virtual-modul`, ekstrak di HP.
7. Di Termux: `su`, masuk ke folder hasil ekstrak, `sh install.sh`.
8. Uji: `sh /data/adb/uac2-virtual/start.sh`. Matikan: `sh /data/adb/uac2-virtual/stop.sh`.

Tidak ada yang otomatis berjalan saat boot. Kalau ada masalah, reboot.

Build akan sengaja gagal bila versi kernel hasil build (vermagic) tidak sama dengan `4.14.113-24824147`.
