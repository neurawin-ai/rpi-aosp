#!/usr/bin/env bash
# Install Organic Maps, AAOS Home Map Card & Dock RRO overlays, and persistent
# Mock GPS onto Cuttlefish neurawin_fenrir running on Raspberry Pi 5.
#
# Usage:
#   ./cf/install_fenrir_maps.sh [USER@HOST] [DEFAULT_LAT_LON] [APK_DIR]
set -euo pipefail

HOST="${1:-neura@192.168.1.106}"
DEFAULT_LOC="${2:-55.6428,13.2063}"
AOSP_DIR="${3:-${HOME}/neuRaWin/RPI5-images/aosp}"

for f in organicmaps.apk NeurawinCarLauncherOverlay.apk NeurawinCarSystemUIOverlay.apk; do
  if [ ! -f "${AOSP_DIR}/${f}" ]; then
    echo "ERROR: ${AOSP_DIR}/${f} not found. Pass APK_DIR as 3rd argument." >&2
    exit 1
  fi
done

CTL="/tmp/ssh-rpi5-fenrir-maps.sock"
rm -f "$CTL"
cleanup() {
  ssh -4 -S "$CTL" -O exit "$HOST" 2>/dev/null || true
  rm -f "$CTL"
}
trap cleanup EXIT

echo "=== 1. Opening SSH session to ${HOST} ==="
ssh -4 -M -S "$CTL" -fN -o ControlPersist=10m "$HOST"

echo "=== 2. Copying Organic Maps + RRO overlay APKs to ${HOST}:/tmp/fenrir-maps ==="
ssh -4 -S "$CTL" "$HOST" "mkdir -p /tmp/fenrir-maps"
scp -4 -o "ControlPath=$CTL" \
  "${AOSP_DIR}/organicmaps.apk" \
  "${AOSP_DIR}/NeurawinCarLauncherOverlay.apk" \
  "${AOSP_DIR}/NeurawinCarSystemUIOverlay.apk" \
  "${HOST}:/tmp/fenrir-maps/"

echo "=== 3. Installing Organic Maps, RRO overlays, and Mock GPS into neurawin_fenrir ==="
ssh -4 -S "$CTL" "$HOST" "DEFAULT_LOC='${DEFAULT_LOC}' bash -s" <<'REMOTE'
set -euo pipefail
ADB=/home/neura/cf-fenrir/bin/adb
SERIAL=127.0.0.1:6520

wait_for_boot() {
  echo "Waiting for Fenrir ADB + boot_completed..."
  for i in $(seq 1 60); do
    "$ADB" connect "$SERIAL" </dev/null >/dev/null 2>&1 || true
    if "$ADB" -s "$SERIAL" get-state </dev/null 2>/dev/null | grep -q "^device$"; then
      if [ "$("$ADB" -s "$SERIAL" shell -n getprop sys.boot_completed </dev/null 2>/dev/null | tr -d '\r')" = "1" ]; then
        return 0
      fi
    fi
    sleep 2
  done
  echo "ERROR: Timed out waiting for Fenrir to boot." >&2
  exit 1
}

wait_for_boot

echo "--- Enabling root & remounting /vendor ---"
"$ADB" -s "$SERIAL" root </dev/null >/dev/null 2>&1 || true
sleep 2
"$ADB" connect "$SERIAL" </dev/null >/dev/null 2>&1 || true
"$ADB" -s "$SERIAL" wait-for-device </dev/null
REMOUNT_OUT=$("$ADB" -s "$SERIAL" remount </dev/null 2>&1 || true)
echo "$REMOUNT_OUT"
if echo "$REMOUNT_OUT" | grep -qi "Now reboot your device"; then
  "$ADB" -s "$SERIAL" reboot </dev/null
  sleep 5
  wait_for_boot
  "$ADB" -s "$SERIAL" root </dev/null >/dev/null 2>&1 || true
  sleep 2
  "$ADB" connect "$SERIAL" </dev/null >/dev/null 2>&1 || true
  "$ADB" -s "$SERIAL" wait-for-device </dev/null
  "$ADB" -s "$SERIAL" remount </dev/null
fi

echo "--- Installing Organic Maps APK ---"
"$ADB" -s "$SERIAL" install -r -g /tmp/fenrir-maps/organicmaps.apk </dev/null
"$ADB" -s "$SERIAL" shell -n '
  pm install-existing --user 10 app.organicmaps 2>/dev/null || true
  pm grant --user 10 app.organicmaps android.permission.ACCESS_FINE_LOCATION 2>/dev/null || true
  pm grant --user 10 app.organicmaps android.permission.ACCESS_COARSE_LOCATION 2>/dev/null || true
' </dev/null

echo "--- Pushing AAOS Home Map Card & Dock RROs to /vendor/overlay ---"
"$ADB" -s "$SERIAL" push /tmp/fenrir-maps/NeurawinCarLauncherOverlay.apk /vendor/overlay/NeurawinCarLauncherOverlay.apk </dev/null
"$ADB" -s "$SERIAL" push /tmp/fenrir-maps/NeurawinCarSystemUIOverlay.apk /vendor/overlay/NeurawinCarSystemUIOverlay.apk </dev/null
"$ADB" -s "$SERIAL" shell -n "chmod 644 /vendor/overlay/Neurawin*.apk && chown root:root /vendor/overlay/Neurawin*.apk" </dev/null

echo "--- Installing persistent Mock GPS service (${DEFAULT_LOC}) ---"
"$ADB" -s "$SERIAL" shell "cat > /vendor/bin/mock_gps.sh" <<EOS
#!/vendor/bin/sh
sleep 5
appops set --uid 0 android:mock_location allow 2>/dev/null || true
appops set --uid 2000 android:mock_location allow 2>/dev/null || true
cmd location set-location-enabled true --user 0 2>/dev/null || true
cmd location set-location-enabled true --user 10 2>/dev/null || true
cmd location providers add-test-provider gps --supportsAltitude --supportsSpeed --supportsBearing 2>/dev/null || true
cmd location providers set-test-provider-enabled gps true 2>/dev/null || true
cmd location providers add-test-provider fused --supportsAltitude --supportsSpeed --supportsBearing 2>/dev/null || true
cmd location providers set-test-provider-enabled fused true 2>/dev/null || true

while true; do
    LOC=\$(getprop persist.vendor.neurawin.mock_location)
    [ -z "\$LOC" ] && LOC="${DEFAULT_LOC}"
    if [ "\$LOC" != "off" ]; then
        cmd location providers set-test-provider-location gps --location "\$LOC" --accuracy 5 2>/dev/null || true
        cmd location providers set-test-provider-location fused --location "\$LOC" --accuracy 5 2>/dev/null || true
    fi
    sleep 5
done
EOS

"$ADB" -s "$SERIAL" shell "cat > /vendor/etc/init/mock_gps.rc" <<'EOR'
service vendor.mock_gps /vendor/bin/sh /vendor/bin/mock_gps.sh
    class late_start
    user root
    group root
    seclabel u:r:su:s0
    disabled

on property:sys.boot_completed=1
    start vendor.mock_gps
EOR

"$ADB" -s "$SERIAL" shell -n "chmod 755 /vendor/bin/mock_gps.sh && chmod 644 /vendor/etc/init/mock_gps.rc && setprop persist.vendor.neurawin.mock_location '${DEFAULT_LOC}'" </dev/null
"$ADB" -s "$SERIAL" shell -n "pm disable-user --user 10 com.android.car.media.localmediaplayer 2>/dev/null || true" </dev/null

echo "--- Rebooting Fenrir to activate RROs & Mock GPS ---"
"$ADB" -s "$SERIAL" reboot </dev/null
sleep 5
wait_for_boot

echo "--- Verifying overlays, Organic Maps, and Mock GPS ---"
"$ADB" -s "$SERIAL" shell -n "cmd overlay list com.android.car.carlauncher; cmd overlay list com.android.systemui" </dev/null | grep -iE "Neurawin|---" || true
"$ADB" -s "$SERIAL" shell -n "pm list packages --user 10 | grep organicmaps; ps -ef | grep mock_gps | grep -v grep" </dev/null || true

rm -rf /tmp/fenrir-maps
echo "=== Done! Organic Maps is ready in the AAOS Home map card & Dock. ==="
REMOTE
