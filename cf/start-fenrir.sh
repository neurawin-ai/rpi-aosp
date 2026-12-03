#!/usr/bin/env bash
# Persistent Cuttlefish AOSP 17 Automotive (neurawin_fenrir) launcher for Raspberry Pi 5.
# Runs on the Raspberry Pi OS host (installed at ~/start-fenrir.sh via save_fenrir_v3d_config.sh).
#
# Key fixes baked in:
#   1. Pins Vulkan ICD to Broadcom V3D 7.1.10.2 (broadcom_icd.json) so Gfxstream never falls back to CPU llvmpipe.
#   2. Uses --gpu_vhost_user_mode=off (V3DV lacks VK_EXT_external_memory_host).
#   3. Never runs `cvd reset -y`; resumes cleanly via `cvd stop && cvd start --resume=true --data_policy=use_existing`
#      so installed apps, RRO overlays, offline maps, and music survive reboots and abrupt power loss.
#   4. Launches Chromium Wayland kiosk with --autoplay-policy=no-user-gesture-required for WebRTC audio.
set -e

export VK_ICD_FILENAMES=/usr/share/vulkan/icd.d/broadcom_icd.json
export VK_DRIVER_FILES=/usr/share/vulkan/icd.d/broadcom_icd.json

# Ensure PipeWire default audio sink is unmuted at 75%
XDG_RUNTIME_DIR=/run/user/1000 wpctl set-mute @DEFAULT_AUDIO_SINK@ 0 2>/dev/null || true
XDG_RUNTIME_DIR=/run/user/1000 wpctl set-volume @DEFAULT_AUDIO_SINK@ 0.75 2>/dev/null || true

pkill chromium 2>/dev/null || true

FLAGS=(
  --daemon
  --cpus=4
  --memory_mb=6144
  --extra_kernel_cmdline="androidboot.selinux=permissive"
  --display0=width=1920,height=720,dpi=160,refresh_rate_hz=30
  --gpu_mode=gfxstream_guest_angle
  --gpu_vhost_user_mode=off
)

FLEET=$(cvd fleet 2>/dev/null || true)
if echo "$FLEET" | grep -q '"status" : "Running"'; then
  echo "Fenrir already running; reusing existing instance."
elif echo "$FLEET" | grep -q '"group_name"'; then
  echo "Resuming existing Fenrir instance (preserving apps, overlays, maps, music)..."
  cvd stop 2>/dev/null || true
  cvd start --resume=true --data_policy=use_existing "${FLAGS[@]}"
else
  echo "Creating fresh Fenrir instance..."
  cd /home/neura/cf-fenrir
  HOME=/home/neura/cf-fenrir /home/neura/cf-fenrir/bin/launch_cvd \
    --data_policy=create_if_missing \
    --blank_data_image_mb=6144 \
    --userdata_format=f2fs \
    "${FLAGS[@]}"
fi

URL=$(cvd fleet | grep -oE 'https://[^"]+client\.html' | head -n 1 || true)
[ -z "$URL" ] && URL="https://localhost:1443/devices/cvd_1-1-1/files/client.html"
echo "Opening Waveshare kiosk to: $URL"

XDG_RUNTIME_DIR=/run/user/1000 WAYLAND_DISPLAY=wayland-0 \
  nohup chromium --ozone-platform=wayland --kiosk --ignore-certificate-errors \
  --autoplay-policy=no-user-gesture-required \
  "$URL" >/tmp/fenrir-kiosk.log 2>&1 </dev/null &

echo "Neurawin Fenrir launched with Broadcom V3D hardware GPU! Check the Waveshare 12.3\" display."
