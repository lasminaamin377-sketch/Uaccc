#!/system/bin/sh
# Mematikan soundcard USB virtual.
D=/data/adb/uac2-virtual
G=/config/usb_gadget/vsound
if [ -d $G ]; then
  echo "" > $G/UDC
  rm $G/configs/c.1/uac2.0
  rmdir $G/configs/c.1/strings/0x409 $G/configs/c.1 $G/functions/uac2.0 $G/strings/0x409 $G
fi
rmmod usb_f_uac2
[ -f $D/u_audio.ko ] && rmmod u_audio
rmmod dummy_hcd
echo "Dimatikan."
