#!/system/bin/sh
# Menyalakan soundcard USB virtual (UAC2 + dummy_hcd). Jalankan sebagai root.
# Tidak ada yang permanen: reboot mengembalikan semuanya.
D=/data/adb/uac2-virtual
CG=/config/usb_gadget
G=$CG/vsound

[ -d $CG ] || mount -t configfs none /config 2>/dev/null
[ -d $CG ] || { echo "configfs usb_gadget tidak ada"; exit 1; }

if [ -f $D/u_audio.ko ]; then
  grep -q '^u_audio ' /proc/modules || insmod $D/u_audio.ko || { echo "gagal memuat u_audio"; dmesg | tail -n 15; exit 1; }
fi
grep -q '^dummy_hcd ' /proc/modules || insmod $D/dummy_hcd.ko || { echo "gagal memuat dummy_hcd"; dmesg | tail -n 15; exit 1; }
grep -q '^usb_f_uac2 ' /proc/modules || insmod $D/usb_f_uac2.ko || { echo "gagal memuat usb_f_uac2"; dmesg | tail -n 15; exit 1; }

UDC=$(ls /sys/class/udc | grep dummy | head -n1)
[ -n "$UDC" ] || { echo "dummy_udc tidak muncul"; dmesg | tail -n 15; exit 1; }

if [ ! -d $G ]; then
  mkdir $G || exit 1
  echo 0x1d6b > $G/idVendor
  echo 0x0104 > $G/idProduct
  mkdir $G/strings/0x409
  echo "Virtual" > $G/strings/0x409/manufacturer
  echo "Virtual USB Soundcard" > $G/strings/0x409/product
  echo "0001" > $G/strings/0x409/serialnumber
  mkdir $G/configs/c.1
  mkdir $G/configs/c.1/strings/0x409
  echo "UAC2" > $G/configs/c.1/strings/0x409/configuration
  mkdir $G/functions/uac2.0 || { echo "fungsi uac2 tidak terdaftar"; exit 1; }
  F=$G/functions/uac2.0
  for kv in "c_chmask 3" "p_chmask 3" "c_srate 48000" "p_srate 48000" "c_ssize 2" "p_ssize 2"; do
    set -- $kv
    echo $2 > $F/$1 2>/dev/null
  done
  ln -s $F $G/configs/c.1/uac2.0
fi

echo $UDC > $G/UDC || { echo "gagal mengikat ke $UDC"; dmesg | tail -n 20; exit 1; }
sleep 2
echo "== kartu suara:"
cat /proc/asound/cards
echo "== dmesg:"
dmesg | tail -n 15
