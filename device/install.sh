#!/system/bin/sh
# Jalankan sebagai root di folder tempat semua berkas hasil build diekstrak.
D=/data/adb/uac2-virtual
mkdir -p $D || exit 1
cp ./*.ko ./start.sh ./stop.sh $D/ || exit 1
chmod 755 $D/*.sh
chmod 644 $D/*.ko
echo "Terpasang di $D"
echo "Nyalakan : sh $D/start.sh"
echo "Matikan  : sh $D/stop.sh"
