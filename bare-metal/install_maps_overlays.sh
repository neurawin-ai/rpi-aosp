#!/usr/bin/env bash
# Provision bare-metal AOSP 17 Automotive (neurawin_garmr on Raspberry Pi 5):
#   - Installs NeurawinCarLauncherOverlay & NeurawinCarSystemUIOverlay RROs
#   - Installs Organic Maps APK (if present in APK_DIR)
#   - Configures Waveshare 12.3" 1920x720 + 130 dpi + audio.safemedia.bypass=true
#   - Installs the fixed vendor/hdmi_resync.sh (prevents post-reboot blank white map card)
#
# Usage:
#   ./bare-metal/install_maps_overlays.sh [TARGET_ADB] [APK_DIR]
#   Example: ./bare-metal/install_maps_overlays.sh 192.168.1.106:5555 ~/neuRaWin/RPI5-images/aosp
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ADB="${ADB:-$(command -v adb || echo "${HOME}/Library/Android/sdk/platform-tools/adb")}"
TARGET="${1:-192.168.1.106:5555}"
APK_DIR="${2:-${HOME}/neuRaWin/RPI5-images/aosp}"

for f in NeurawinCarLauncherOverlay.apk NeurawinCarSystemUIOverlay.apk; do
  if [ ! -f "${APK_DIR}/${f}" ]; then
    echo "ERROR: ${APK_DIR}/${f} not found. Pass APK_DIR as 2nd argument." >&2
    exit 1
  fi
done

echo "=== 1. Connecting to bare-metal neurawin_garmr (${TARGET}) ==="
"$ADB" connect "$TARGET" >/dev/null 2>&1 || true
"$ADB" -s "$TARGET" root >/dev/null 2>&1 || true
sleep 2
"$ADB" connect "$TARGET" >/dev/null 2>&1 || true
"$ADB" -s "$TARGET" wait-for-device
"$ADB" -s "$TARGET" remount

if [ -f "${APK_DIR}/organicmaps.apk" ]; then
  echo "=== 2. Installing Organic Maps for AAOS user 10 ==="
  "$ADB" -s "$TARGET" install -r -g "${APK_DIR}/organicmaps.apk"
  "$ADB" -s "$TARGET" shell '
    pm install-existing --user 10 app.organicmaps 2>/dev/null || true
    pm grant --user 10 app.organicmaps android.permission.ACCESS_FINE_LOCATION 2>/dev/null || true
    pm grant --user 10 app.organicmaps android.permission.ACCESS_COARSE_LOCATION 2>/dev/null || true
  '
fi

echo "=== 3. Installing RRO overlays & smart hdmi_resync into /vendor ==="
"$ADB" -s "$TARGET" shell "mkdir -p /vendor/overlay"
"$ADB" -s "$TARGET" push "${APK_DIR}/NeurawinCarLauncherOverlay.apk" /vendor/overlay/NeurawinCarLauncherOverlay.apk
"$ADB" -s "$TARGET" push "${APK_DIR}/NeurawinCarSystemUIOverlay.apk" /vendor/overlay/NeurawinCarSystemUIOverlay.apk
"$ADB" -s "$TARGET" push "${SCRIPT_DIR}/vendor/hdmi_resync.sh" /vendor/bin/hdmi_resync.sh
"$ADB" -s "$TARGET" push "${SCRIPT_DIR}/vendor/hdmi_resync.rc" /vendor/etc/init/hdmi_resync.rc

"$ADB" -s "$TARGET" shell '
  chmod 644 /vendor/overlay/Neurawin*.apk /vendor/etc/init/hdmi_resync.rc
  chown root:root /vendor/overlay/Neurawin*.apk /vendor/etc/init/hdmi_resync.rc
  chmod 755 /vendor/bin/hdmi_resync.sh

  # Native 1920x720 Waveshare mode + 130 dpi scaling
  sed -i "s/vendor.hwc.drm.force_mode=1920x1080/vendor.hwc.drm.force_mode=1920x720/" /vendor/build.prop
  grep -q "^ro.sf.lcd_density=" /vendor/build.prop \
    && sed -i "s/^ro.sf.lcd_density=.*/ro.sf.lcd_density=130/" /vendor/build.prop \
    || echo "ro.sf.lcd_density=130" >> /vendor/build.prop

  # Bypass EU Safe Media Volume 6/25 clamp on USB DACs (e.g. Bowers & Wilkins MM-1)
  grep -q "^audio.safemedia.bypass=" /vendor/build.prop \
    && sed -i "s/^audio.safemedia.bypass=.*/audio.safemedia.bypass=true/" /vendor/build.prop \
    || echo "audio.safemedia.bypass=true" >> /vendor/build.prop

  wm density 130
  sync
  ls -lh /vendor/overlay/Neurawin*.apk /vendor/bin/hdmi_resync.sh
  grep -E "force_mode|lcd_density|safemedia" /vendor/build.prop
'

echo "=== 4. Rebooting ${TARGET} to load RRO overlays & vendor properties ==="
"$ADB" -s "$TARGET" reboot
echo "Done! After reboot (~35s), Organic Maps should render directly in the AAOS Home map card."
