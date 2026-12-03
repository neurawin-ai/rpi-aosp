#!/usr/bin/env bash
# Deploy custom Jenkins-built neurawin_fenrir (ARM64 Cuttlefish AOSP 17 Automotive)
# images onto the Raspberry Pi 5 NVMe SSD (/home/neura/cf-fenrir), create a static
# 8 GB sparse userdata.img (so overlay.img persists across reboots/power cuts),
# install cf/start-fenrir.sh, and boot Cuttlefish with Broadcom V3D Vulkan GPU.
#
# Usage:
#   ./cf/install_fenrir_cf.sh [USER@HOST] [IMG_DIR]
#   Example: ./cf/install_fenrir_cf.sh neura@192.168.1.106 ~/neuRaWin/RPI5-images/neurawin_fenrir-img-3
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
HOST="${1:-neura@192.168.1.106}"
SRC_DIR="${2:-${HOME}/neuRaWin/RPI5-images/neurawin_fenrir-img-3}"

if [ ! -f "${SRC_DIR}/super.img" ]; then
  echo "ERROR: ${SRC_DIR}/super.img not found. Pass IMG_DIR as 2nd argument." >&2
  exit 1
fi

CTL="/tmp/ssh-rpi5-fenrir.sock"
rm -f "$CTL"
cleanup() {
  ssh -4 -S "$CTL" -O exit "$HOST" 2>/dev/null || true
  rm -f "$CTL"
}
trap cleanup EXIT

echo "=== 1. Opening SSH session to ${HOST} ==="
ssh -4 -M -S "$CTL" -fN -o ControlPersist=10m "$HOST"

echo "=== 2. Preparing /home/neura/cf-fenrir on NVMe SSD ==="
ssh -4 -S "$CTL" "$HOST" 'bash -s' <<'REMOTE'
set -euo pipefail
pkill chromium 2>/dev/null || true
cvd stop 2>/dev/null || true

rm -rf /home/neura/cf-fenrir
mkdir -p /home/neura/cf-fenrir

for item in bin etc lib lib64 usr share bootloader; do
  if [ -e "/home/neura/cf/${item}" ]; then
    cp -a "/home/neura/cf/${item}" /home/neura/cf-fenrir/
    echo "  Copied ARM64 host item: ${item}"
  fi
done
REMOTE

echo "=== 3. Copying Jenkins image archive from ${SRC_DIR} ==="
COPYFILE_DISABLE=1 tar -C "${SRC_DIR}" --exclude='._*' -cf - . \
  | ssh -4 -S "$CTL" "$HOST" "tar -C /home/neura/cf-fenrir -xf - && rm -f /home/neura/cf-fenrir/._*"

echo "=== 4. Creating static 8 GB sparse base userdata.img (prevents overlay wipe on resume) ==="
ssh -4 -S "$CTL" "$HOST" 'bash -s' <<'REMOTE'
set -euo pipefail
rm -f /home/neura/cf-fenrir/userdata.img
truncate -s 8G /home/neura/cf-fenrir/userdata.img
/sbin/mkfs.f2fs -f /home/neura/cf-fenrir/userdata.img >/dev/null 2>&1 || /sbin/mkfs.ext4 -F /home/neura/cf-fenrir/userdata.img >/dev/null
ls -lh /home/neura/cf-fenrir/userdata.img
REMOTE

echo "=== 5. Installing cf/start-fenrir.sh and launching neurawin_fenrir ==="
scp -4 -o "ControlPath=$CTL" "${SCRIPT_DIR}/start-fenrir.sh" "${HOST}:~/start-fenrir.sh"
ssh -4 -S "$CTL" "$HOST" 'chmod +x ~/start-fenrir.sh && bash ~/start-fenrir.sh'

echo "=== 6. Verifying Fenrir identity via Cuttlefish ADB ==="
ssh -4 -S "$CTL" "$HOST" 'bash -s' <<'REMOTE'
for i in $(seq 1 40); do
  if /home/neura/cf-fenrir/bin/adb devices 2>/dev/null | grep -q "device$"; then
    /home/neura/cf-fenrir/bin/adb shell -n "getprop ro.product.name; getprop ro.product.model; getprop ro.build.version.release; getprop sys.boot_completed" </dev/null || true
    break
  fi
  sleep 2
done
REMOTE
