#!/usr/bin/env bash
# Install official VLC for Android (ARM64) with AAOS MediaBrowserService support
# onto Cuttlefish neurawin_fenrir (user 10) and disable broken stock LocalMediaPlayer.
#
# Usage:
#   ./cf/install_fenrir_vlc.sh [USER@HOST] [VLC_APK]
set -euo pipefail

HOST="${1:-neura@192.168.1.106}"
APK="${2:-${HOME}/neuRaWin/RPI5-images/aosp/vlc-arm64.apk}"

if [ ! -f "$APK" ]; then
  echo "ERROR: ${APK} not found. Pass VLC_APK as 2nd argument." >&2
  exit 1
fi

CTL="/tmp/ssh-rpi5-vlc.sock"
rm -f "$CTL"
cleanup() {
  ssh -4 -S "$CTL" -O exit "$HOST" 2>/dev/null || true
  rm -f "$CTL"
}
trap cleanup EXIT

echo "=== 1. Opening SSH session to ${HOST} ==="
ssh -4 -M -S "$CTL" -fN -o ControlPersist=10m "$HOST"

echo "=== 2. Copying VLC ARM64 APK to ${HOST}:/tmp/vlc-arm64.apk ==="
scp -4 -o "ControlPath=$CTL" "$APK" "${HOST}:/tmp/vlc-arm64.apk"

echo "=== 3. Installing VLC for AAOS user 10 & disabling broken LocalMediaPlayer ==="
ssh -4 -S "$CTL" "$HOST" 'bash -s' <<'REMOTE'
set -euo pipefail
ADB=/home/neura/cf-fenrir/bin/adb
S=127.0.0.1:6520

"$ADB" connect "$S" </dev/null >/dev/null 2>&1 || true
"$ADB" -s "$S" root </dev/null >/dev/null 2>&1 || true
sleep 1
"$ADB" connect "$S" </dev/null >/dev/null 2>&1 || true
"$ADB" -s "$S" wait-for-device </dev/null

"$ADB" -s "$S" install -r -g /tmp/vlc-arm64.apk </dev/null
"$ADB" -s "$S" shell -n '
  pm install-existing --user 10 org.videolan.vlc 2>/dev/null || true
  pm grant --user 10 org.videolan.vlc android.permission.READ_MEDIA_AUDIO 2>/dev/null || true
  pm grant --user 10 org.videolan.vlc android.permission.READ_EXTERNAL_STORAGE 2>/dev/null || true
  pm grant --user 10 org.videolan.vlc android.permission.POST_NOTIFICATIONS 2>/dev/null || true
  appops set --user 10 org.videolan.vlc READ_MEDIA_AUDIO allow 2>/dev/null || true
  appops set --user 10 org.videolan.vlc READ_EXTERNAL_STORAGE allow 2>/dev/null || true
  appops set --user 10 org.videolan.vlc MANAGE_EXTERNAL_STORAGE allow 2>/dev/null || true
  pm disable-user --user 10 com.android.car.media.localmediaplayer 2>/dev/null || true
  am force-stop --user 10 com.android.car.media.localmediaplayer 2>/dev/null || true
  cmd car_service set-group-volume 0 0 80 2>/dev/null || true
' </dev/null

"$ADB" -s "$S" shell -n "am start --user 10 -a android.car.intent.action.MEDIA_TEMPLATE --es android.car.intent.extra.MEDIA_COMPONENT 'org.videolan.vlc/org.videolan.vlc.PlaybackService'" </dev/null || true
rm -f /tmp/vlc-arm64.apk
echo "=== Done! VLC is now installed in AAOS Media Center. ==="
REMOTE
