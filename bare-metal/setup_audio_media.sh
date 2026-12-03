#!/usr/bin/env bash
# Install VLC for Android ARM64 (AAOS MediaBrowserService), disable broken stock
# AOSP 17 LocalMediaPlayer, push 48 kHz audio files (.flac/.mp3/.ogg/.wav) into
# AAOS user 10 Music/, scan them into MediaStore, and unlock full USB DAC volume.
#
# Usage:
#   ./bare-metal/setup_audio_media.sh [TARGET_ADB] [MUSIC_DIR] [VLC_APK]
#   Example:
#     ./bare-metal/setup_audio_media.sh 192.168.1.106:5555 ~/neuRaWin/RoyaltyFree-Music/48khz ~/neuRaWin/RPI5-images/aosp/vlc-arm64.apk
set -euo pipefail

ADB="${ADB:-$(command -v adb || echo "${HOME}/Library/Android/sdk/platform-tools/adb")}"
TARGET="${1:-192.168.1.106:5555}"
MUSIC_DIR="${2:-${HOME}/neuRaWin/RoyaltyFree-Music/48khz}"
VLC_APK="${3:-${HOME}/neuRaWin/RPI5-images/aosp/vlc-arm64.apk}"
SUBFOLDER="$(basename "$MUSIC_DIR")"

echo "=== 1. Connecting to bare-metal neurawin_garmr (${TARGET}) ==="
"$ADB" connect "$TARGET" >/dev/null 2>&1 || true
"$ADB" -s "$TARGET" root >/dev/null 2>&1 || true
sleep 2
"$ADB" connect "$TARGET" >/dev/null 2>&1 || true
"$ADB" -s "$TARGET" wait-for-device

"$ADB" -s "$TARGET" shell "getprop ro.product.name; getprop ro.product.model; getprop ro.build.version.release"

if [ -f "$VLC_APK" ]; then
  echo "=== 2. Installing VLC ARM64 & disabling broken AOSP 17 LocalMediaPlayer ==="
  "$ADB" -s "$TARGET" install -r -g "$VLC_APK"
  "$ADB" -s "$TARGET" shell '
    pm install-existing --user 10 org.videolan.vlc 2>/dev/null || true
    pm grant --user 10 org.videolan.vlc android.permission.READ_MEDIA_AUDIO 2>/dev/null || true
    pm grant --user 10 org.videolan.vlc android.permission.READ_EXTERNAL_STORAGE 2>/dev/null || true
    pm grant --user 10 org.videolan.vlc android.permission.POST_NOTIFICATIONS 2>/dev/null || true
    appops set --user 10 org.videolan.vlc READ_MEDIA_AUDIO allow 2>/dev/null || true
    appops set --user 10 org.videolan.vlc READ_EXTERNAL_STORAGE allow 2>/dev/null || true
    appops set --user 10 org.videolan.vlc MANAGE_EXTERNAL_STORAGE allow 2>/dev/null || true
    pm disable-user --user 10 com.android.car.media.localmediaplayer 2>/dev/null || true
    am force-stop --user 10 com.android.car.media.localmediaplayer 2>/dev/null || true
  '
else
  echo "=== 2. Skipping VLC install (${VLC_APK} not found) ==="
fi

if [ -d "$MUSIC_DIR" ]; then
  echo "=== 3. Pushing audio tracks from ${MUSIC_DIR} -> /data/media/10/Music/${SUBFOLDER} ==="
  "$ADB" -s "$TARGET" shell "mkdir -p '/data/media/10/Music/${SUBFOLDER}'"
  shopt -s nullglob
  for f in "$MUSIC_DIR"/*.flac "$MUSIC_DIR"/*.mp3 "$MUSIC_DIR"/*.ogg "$MUSIC_DIR"/*.wav; do
    base="$(basename "$f")"
    echo "  Pushing ${base}..."
    "$ADB" -s "$TARGET" push "$f" "/data/media/10/Music/${SUBFOLDER}/${base}" >/dev/null
  done

  echo "=== 4. Fixing ownership/SELinux & scanning into user 10 MediaStore ==="
  "$ADB" -s "$TARGET" shell "
    DIR='/data/media/10/Music/${SUBFOLDER}'
    OWNER=\$(stat -c '%u:%g' /data/media/10/Music 2>/dev/null || echo 'media_rw:media_rw')
    chown -R \"\$OWNER\" \"\$DIR\"
    chmod 775 \"\$DIR\"
    chmod 664 \"\$DIR\"/* 2>/dev/null || true
    restorecon -R \"\$DIR\" 2>/dev/null || true
    for f in \"\$DIR\"/*; do
      [ -f \"\$f\" ] || continue
      base=\$(basename \"\$f\")
      content call --user 10 --uri content://media --method scan_file --arg \"/storage/emulated/10/Music/${SUBFOLDER}/\$base\" >/dev/null 2>&1 || true
    done
    ls -lh \"\$DIR\"
  "
fi

echo "=== 5. Opening VLC in AAOS Media Center ==="
"$ADB" -s "$TARGET" shell "am start --user 10 -a android.car.intent.action.MEDIA_TEMPLATE --es android.car.intent.extra.MEDIA_COMPONENT 'org.videolan.vlc/org.videolan.vlc.PlaybackService'"
echo "=== Done! ==="
