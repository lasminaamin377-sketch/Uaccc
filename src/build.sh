#!/usr/bin/env bash
# Membangun dummy_hcd.ko dan usb_f_uac2.ko dari sumber kernel Samsung,
# memakai config asli HP (config/stock_config).
set -euo pipefail

ARCHIVE="$1"
EXPECT="${EXPECT_RELEASE:-4.14.113-24824147}"
CHOICE="${COMPILER:-clang}"
ROOT="$(pwd)"
WORK="$ROOT/work"
OUT="$WORK/out"
DIST="$ROOT/dist"
STOCK="$ROOT/config/stock_config"
mkdir -p "$WORK/pkg" "$OUT" "$DIST"

echo "== 1. Membuka paket sumber"
case "$(file -b "$ARCHIVE")" in
  Zip*) unzip -q "$ARCHIVE" -d "$WORK/pkg" ;;
  *gzip*|*tar*) tar -xf "$ARCHIVE" -C "$WORK/pkg" ;;
  *) echo "::error::Format paket tidak dikenali (harus .zip atau .tar.gz)"; exit 1 ;;
esac
rm -f "$ARCHIVE"
# Paket Samsung biasanya berisi Kernel.tar.gz di dalamnya
find "$WORK/pkg" -maxdepth 3 -type f -iname 'Kernel*.tar.gz' | while read -r f; do
  echo "membuka $f"
  tar -xzf "$f" -C "$WORK/pkg"
  rm -f "$f"
done

F="$(find "$WORK/pkg" -type f -path '*/drivers/usb/gadget/function/f_uac2.c' | head -n1)"
if [ -z "$F" ]; then
  echo "::error::f_uac2.c tidak ditemukan. Periksa apakah itu paket Kernel yang benar untuk SM-M315F."
  exit 1
fi
KDIR="${F%/drivers/usb/gadget/function/f_uac2.c}"
echo "Sumber kernel: $KDIR"
[ -f "$KDIR/drivers/usb/gadget/udc/dummy_hcd.c" ] || { echo "::error::dummy_hcd.c tidak ada di sumber"; exit 1; }
bash "$ROOT/patch_hcd.sh" "$KDIR"

grep -q '^CONFIG_USB=y' "$STOCK" || { echo "::error::CONFIG_USB bukan =y di config; dummy_hcd butuh sisi host USB"; exit 1; }
grep -E '^CONFIG_(MODULE_SIG|MODVERSIONS|CFI_CLANG|LOCALVERSION)' "$STOCK" || true

# Makefile Samsung menunjuk kompiler bawaan di folder toolchain/ yang TIDAK ikut
# paket sumber, jadi semua alat ditimpa lewat baris perintah.
X=aarch64-linux-gnu-
MK=(make -C "$KDIR" O="$OUT" ARCH=arm64 CROSS_COMPILE=$X
    LD=${X}ld AR=${X}ar NM=${X}nm OBJCOPY=${X}objcopy OBJDUMP=${X}objdump
    STRIP=${X}strip READELF=${X}readelf
    HOST_EXTRACFLAGS="-fcommon -Wno-error" KCFLAGS="-Wno-error" KBUILD_MODPOST_WARN=1)
if [ "$CHOICE" = "clang" ]; then
  MK+=(CC=clang CLANG_TRIPLE=$X)
else
  MK+=(CC=${X}gcc)
fi
echo "Perintah make: ${MK[*]}"

# Perbaikan umum agar kernel lama bisa dibuild dengan alat baru
sed -i -E 's/^YYLTYPE yylloc;/extern YYLTYPE yylloc;/' "$KDIR"/scripts/dtc/dtc-lexer.lex.c_shipped 2>/dev/null || true

# SELinux tidak ikut dibutuhkan untuk modul luar; programnya (genheaders) gagal
# dikompilasi dengan header host baru, jadi dilewati saja.
sed -i '/CONFIG_SECURITY_SELINUX).*selinux/d' "$KDIR/scripts/Makefile" || true
grep -n 'selinux' "$KDIR/scripts/Makefile" || echo "scripts/Makefile: selinux sudah tidak dibangun"

AMV="$(sed -n 's/^CONFIG_ANDROID_MAJOR_VERSION="\(.*\)"/\1/p' "$STOCK" | head -n1)"
export ANDROID_MAJOR_VERSION="${AMV:-s}"
echo "ANDROID_MAJOR_VERSION=$ANDROID_MAJOR_VERSION"
echo "== 2. Menyiapkan config"
cp "$STOCK" "$OUT/.config"
"${MK[@]}" olddefconfig
BASEVER="$("${MK[@]}" -s kernelversion | tail -n1)"
REL="$("${MK[@]}" -s kernelrelease | tail -n1)"
echo "kernelrelease sekarang: $REL (target: $EXPECT)"
if [ "$REL" != "$EXPECT" ]; then
  SUF="${EXPECT#"$BASEVER"}"
  "$KDIR/scripts/config" --file "$OUT/.config" --set-str LOCALVERSION "$SUF" --disable LOCALVERSION_AUTO
  "${MK[@]}" olddefconfig
  REL="$("${MK[@]}" -s kernelrelease | tail -n1)"
  echo "setelah penyesuaian: $REL"
fi
if [ "$REL" != "$EXPECT" ]; then
  echo "::error::kernelrelease ($REL) tidak sama dengan $EXPECT. Modul tidak akan mau dimuat."
  exit 1
fi

echo "== 2b. Perbedaan config (stock vs hasil olddefconfig)"
diff <(grep -E '^(# )?CONFIG_' "$STOCK" | sort) <(grep -E '^(# )?CONFIG_' "$OUT/.config" | sort) | head -n 80 || true

echo "== 3. modules_prepare"
touch "$OUT/Module.symvers"
"${MK[@]}" -j"$(nproc)" modules_prepare

echo "== 4. Menyusun modul usb_f_uac2"
FUNC="$KDIR/drivers/usb/gadget/function"
mkdir -p "$WORK/uac2"
cp "$FUNC"/*.c "$FUNC"/*.h "$WORK/uac2/"
LINE="$(grep -E '^usb_f_uac2-y' "$FUNC/Makefile" || true)"
[ -n "$LINE" ] || LINE="usb_f_uac2-y := f_uac2.o"
{
  echo 'obj-m += usb_f_uac2.o'
  echo "$LINE"
  if grep -qE 'u_audio\.o' "$FUNC/Makefile" && ! echo "$LINE" | grep -q 'u_audio'; then
    echo 'obj-m += u_audio.o'
  fi
  echo 'ccflags-y += -I$(srctree)/drivers/usb/gadget -I$(srctree)/drivers/usb/gadget/function'
} > "$WORK/uac2/Kbuild"
echo "--- Kbuild uac2:"; cat "$WORK/uac2/Kbuild"

echo "== 5. Menyusun modul dummy_hcd"
mkdir -p "$WORK/dummy"
cp "$KDIR/drivers/usb/gadget/udc/dummy_hcd.c" "$WORK/dummy/"

# Kernel Samsung memanggil hcd->driver->usb_l2_check() di hub_probe() tanpa
# memeriksa kosong atau tidak. dummy_hcd biasa tidak mengisinya -> HP crash
# (alamat 0x0). Isi dengan fungsi yang mengembalikan 0 (perilaku normal).
HCDH="$KDIR/include/linux/usb/hcd.h"
mkdir -p "$DIST"
grep -n 'usb_l2_check' "$HCDH" | tee "$DIST/hcd_info.txt" || true
if grep -q 'usb_l2_check' "$HCDH"; then
  echo "Menambal dummy_hcd.c: usb_l2_check"
  DH="$WORK/dummy/dummy_hcd.c"
  # di sumber Samsung barisnya "static struct hc_driver dummy_hcd = {" (tanpa const)
  sed -i -E '/^static (const )?struct hc_driver dummy_hcd/i static int dummy_usb_l2_check(struct usb_hcd *hcd)\n{\n\treturn 0;\n}\n' "$DH"
  sed -i -E '/^[[:space:]]*\.product_desc[[:space:]]*=/i \\t.usb_l2_check =\t\tdummy_usb_l2_check,' "$DH"
  N="$(grep -c 'dummy_usb_l2_check' "$DH" || true)"
  if [ "$N" != "2" ]; then
    echo "::error::penambalan usb_l2_check gagal (muncul $N kali, seharusnya 2)"
    grep -n 'hc_driver\|product_desc' "$DH" || true
    exit 1
  fi
  grep -n -B1 -A1 'dummy_usb_l2_check' "$DH"
fi
# Simpan struktur hc_driver Samsung untuk diperiksa bila masih ada crash
sed -n '/^struct hc_driver {/,/^};/p' "$HCDH" >> "$DIST/hcd_info.txt" || true
{
  echo 'obj-m += dummy_hcd.o'
  echo 'ccflags-y += -I$(srctree)/drivers/usb/core'
} > "$WORK/dummy/Kbuild"

echo "== 6. Kompilasi"
for d in uac2 dummy; do
  "${MK[@]}" -j"$(nproc)" M="$WORK/$d" modules
done

echo "== 7. Pemeriksaan vermagic"
COUNT=0
for k in "$WORK"/uac2/*.ko "$WORK"/dummy/*.ko; do
  [ -f "$k" ] || continue
  VM="$(modinfo -F vermagic "$k")"
  echo "$(basename "$k"): $VM"
  case "$VM" in
    "$EXPECT "*) ;;
    *) echo "::error::vermagic $(basename "$k") tidak diawali $EXPECT"; exit 1 ;;
  esac
  cp "$k" "$DIST/"
  COUNT=$((COUNT+1))
done
[ "$COUNT" -ge 2 ] || { echo "::error::Modul yang jadi kurang dari 2"; exit 1; }

cp "$ROOT"/device/*.sh "$DIST/"
echo "Selesai. Isi dist:"; ls -l "$DIST"
