#!/usr/bin/env bash
# Membuat laporan diagnostik dari log build. Aman dijalankan walau build gagal.
# Pemakaian: bash src/diagnose.sh [build.log] [diagnostics.txt]
LOG="${1:-build.log}"
OUTF="${2:-diagnostics.txt}"
EXPECT="${EXPECT_RELEASE:-4.14.113-24824147}"
W=work
STOCK=config/stock_config

hint() { # hint "regex" "saran"
  if [ -f "$LOG" ] && grep -qE "$1" "$LOG"; then echo "- $2"; HINTS=$((HINTS+1)); fi
}

{
echo "=== LAPORAN DIAGNOSTIK BUILD ==="
echo "Waktu      : $(date -u '+%F %T') UTC"
echo "Target     : $EXPECT"
echo "Kompiler   : ${COMPILER:-gcc}"
echo "Hasil tahap: unduh=${OUTCOME_DOWNLOAD:-?}  build=${OUTCOME_BUILD:-?}"
echo

echo "=== 1. RINGKASAN ==="
if [ ! -f "$LOG" ]; then
  echo "build.log tidak ada: gagal SEBELUM tahap build (cek tahap unduh/pasang alat)."
else
  echo "Tahap terakhir yang dimulai : $(grep -E '^== [0-9]+\.' "$LOG" | tail -n1)"
  echo "Jumlah baris 'error'        : $(grep -ciE 'error' "$LOG")"
  echo "Jumlah baris 'warning'      : $(grep -ciE 'warning' "$LOG")"
  echo "Status: $(grep -qE '^Selesai\.' "$LOG" && echo 'BERHASIL' || echo 'GAGAL / TIDAK SELESAI')"
fi
echo

echo "=== 2. KEMUNGKINAN PENYEBAB ==="
HINTS=0
hint 'Format paket tidak dikenali' "Paket sumber bukan .zip/.tar.gz yang valid. Periksa file yang diunggah ke Release (mungkin terpotong)."
hint 'f_uac2.c tidak ditemukan' "Paket yang diunggah bukan paket Kernel SM-M315F (tidak ada drivers/usb/gadget/function/f_uac2.c)."
hint 'dummy_hcd.c tidak ada' "Sumber kernel tidak memuat dummy_hcd.c; paket tidak lengkap."
hint 'CONFIG_USB bukan =y' "Config HP tidak punya sisi host USB, dummy_hcd tidak bisa dibuat."
hint 'kernelrelease .*tidak sama' "Versi hasil build tidak sama dengan uname -r. Cek CONFIG_LOCALVERSION di bagian 5 dan pastikan sumbernya sama dengan firmware HP."
hint 'vermagic .*tidak diawali' "vermagic modul berbeda dari kernel HP; modul tidak akan mau dimuat. Cek bagian 7."
hint 'multiple definition of .yylloc|yylloc' "Masalah alat build lama vs baru (dtc). Coba jalankan ulang dengan compiler=clang."
hint 'fatal error: .*\.h: No such file' "Header kernel tidak ditemukan. Biasanya versi sumber berbeda dari yang dibayangkan skrip (mis. u_audio.h tidak ada di kernel ini); kirim bagian 6 laporan ke Claude."
hint 'toolchain/.*(clang|gcc).*No such file' "Makefile Samsung menunjuk kompiler bawaan di folder toolchain/ yang tidak ada di paket. build.sh versi baru sudah menimpa CC dari baris perintah; pastikan build.sh terbaru yang dipakai."
hint 'Cannot use CONFIG_CC_STACKPROTECTOR' "Kompiler tidak berfungsi (opsi stack protector ditolak). Biasanya CC salah atau tidak ditemukan."
hint 'No rule to make target' "Ada berkas sumber/header yang hilang atau salah jalur. Lihat error pertama di bagian 3."
hint 'undefined reference|Unknown symbol|undefined!' "Ada simbol kernel yang tidak ditemukan. Biasanya config tidak cocok dengan sumber."
hint 'unknown argument|unsupported option|unknown warning option' "Versi kompiler terlalu baru/lama untuk opsi kernel ini. Coba ganti compiler (gcc <-> clang)."
hint 'CFI|cfi' "Config memakai CFI (khusus clang). Jalankan dengan compiler=clang."
hint 'No space left on device' "Disk runner penuh. Paket sumber terlalu besar; hapus berkas yang tidak perlu."
hint 'HTTP 404|release not found|asset .*not found|Resource not accessible' "Unduhan gagal: tag Release atau nama file salah. Cek input release_tag dan asset_name."
hint 'curl: \([0-9]+\)' "Unduhan lewat URL gagal. Cek kernel_url."
hint 'stock_config belum ada' "Berkas config/stock_config belum diunggah ke repo."
hint 'Permission denied' "Masalah izin berkas. Pastikan skrip bisa dieksekusi (chmod +x)."
[ "$HINTS" -gt 0 ] || echo "(tidak ada pola yang dikenali; lihat bagian 3 dan 4 secara langsung)"
echo

echo "=== 3. ERROR PERTAMA (dengan konteks) ==="
if [ -f "$LOG" ]; then
  N="$(grep -nE 'error:|fatal error|\*\*\* |::error::|Error [0-9]+$|undefined reference|No such file or directory' "$LOG" | head -n1 | cut -d: -f1)"
  if [ -n "$N" ]; then
    S=$((N>8 ? N-8 : 1))
    sed -n "${S},$((N+12))p" "$LOG"
  else
    echo "(tidak ada baris error yang cocok pola)"
  fi
fi
echo

echo "=== 4. 60 BARIS TERAKHIR LOG ==="
[ -f "$LOG" ] && tail -n 60 "$LOG"
echo

echo "=== 5. LINGKUNGAN DAN CONFIG ==="
echo "gcc       : $(gcc --version 2>/dev/null | head -n1)"
echo "aarch64   : $(aarch64-linux-gnu-gcc --version 2>/dev/null | head -n1)"
echo "clang     : $(clang --version 2>/dev/null | head -n1)"
echo "make      : $(make --version 2>/dev/null | head -n1)"
echo "Disk      : $(df -h / 2>/dev/null | tail -n1)"
KEYS='^(# )?CONFIG_(LOCALVERSION|LOCALVERSION_AUTO|MODVERSIONS|MODULE_SIG|MODULE_FORCE_LOAD|CFI_CLANG|USB|USB_GADGET|USB_CONFIGFS|SND_USB_AUDIO|PREEMPT)[= ]'
for c in "$STOCK" "$W/out/.config"; do
  if [ -f "$c" ]; then echo "--- $c"; grep -E "$KEYS" "$c"; fi
done
echo

echo "--- Perbedaan config stock vs hasil build (maks 80 baris, '<' = stock, '>' = hasil):"
if [ -f "$LOG" ]; then sed -n '/^== 2b/,/^== 3/p' "$LOG" | sed '1d;$d' | head -n 80; fi
echo

echo "=== 6. SUMBER YANG DIPAKAI ==="
if [ -d "$W/pkg" ]; then
  for f in f_uac2.c u_audio.c u_uac2.c dummy_hcd.c; do
    echo "$f : $(find "$W/pkg" -type f -name "$f" | head -n1)"
  done
  M="$(find "$W/pkg" -type f -path '*/drivers/usb/gadget/function/Makefile' | head -n1)"
  [ -n "$M" ] && { echo "--- Makefile function (uac2/u_audio):"; grep -nE 'uac2|u_audio' "$M"; }
else
  echo "(folder work/pkg belum ada: paket sumber belum sempat dibuka)"
fi
for k in "$W/uac2/Kbuild" "$W/dummy/Kbuild"; do
  [ -f "$k" ] && { echo "--- $k"; cat "$k"; }
done
echo

echo "=== 7. HASIL MODUL (.ko) ==="
FOUND=0
for k in dist/*.ko "$W"/uac2/*.ko "$W"/dummy/*.ko; do
  [ -f "$k" ] || continue
  FOUND=1
  echo "$k : $(modinfo -F vermagic "$k" 2>/dev/null || echo 'vermagic tidak terbaca')"
done
[ "$FOUND" = 1 ] || echo "(belum ada modul yang jadi)"
echo
echo "=== SELESAI ==="
} > "$OUTF" 2>&1

echo "Laporan ditulis ke $OUTF"
