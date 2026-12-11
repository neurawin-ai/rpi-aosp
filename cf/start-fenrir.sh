#!/usr/bin/env bash
# Persistent Cuttlefish AOSP 17 Automotive (neurawin_fenrir) launcher for Raspberry Pi 5.
# Runs on the Raspberry Pi OS host (installed at ~/start-fenrir.sh).
#
# Frontend modes (FENRIR_FRONTEND):
#   webrtc (default) — 1280x480@15 Hz via Cuttlefish WebRTC + Chromium kiosk
#   native           — 1920x720@30 Hz direct Wayland (crosvm --wayland-sock= -> labwc)
#                      + cf-input-bridge physical multitouch (zero Chromium, zero VP8 encode)
#
# Key fixes baked in:
#   1. Pins Vulkan ICD to Broadcom V3D 7.1.10.2 (broadcom_icd.json) so Gfxstream never falls back to CPU llvmpipe.
#   2. Uses --gpu_vhost_user_mode=off (V3DV lacks VK_EXT_external_memory_host).
#   3. Never runs `cvd reset -y`; resumes cleanly via `cvd stop && cvd start --resume=true --data_policy=use_existing`
#      so installed apps, RRO overlays, offline maps, and music survive reboots and abrupt power loss.
set -e

export VK_ICD_FILENAMES=/usr/share/vulkan/icd.d/broadcom_icd.json
export VK_DRIVER_FILES=/usr/share/vulkan/icd.d/broadcom_icd.json
export XDG_RUNTIME_DIR="${XDG_RUNTIME_DIR:-/run/user/$(id -u)}"

FRONTEND="${FENRIR_FRONTEND:-webrtc}"
DISPLAY_TARGET_FILE="${CF_DISPLAY_TARGET_FILE:-$XDG_RUNTIME_DIR/cf-display.target}"
WAYLAND_SOCK="${WAYLAND_DISPLAY:-wayland-0}"
[[ "$WAYLAND_SOCK" != /* ]] && WAYLAND_SOCK="$XDG_RUNTIME_DIR/$WAYLAND_SOCK"

# Ensure PipeWire default audio sink is unmuted at 75%
wpctl set-mute @DEFAULT_AUDIO_SINK@ 0 2>/dev/null || true
wpctl set-volume @DEFAULT_AUDIO_SINK@ 0.75 2>/dev/null || true

pkill chromium 2>/dev/null || true

if [ "$FRONTEND" = "native" ]; then
  if [ ! -S "$WAYLAND_SOCK" ]; then
    echo "ERROR: Native Wayland socket not found at $WAYLAND_SOCK" >&2
    exit 1
  fi
  echo "wayland:${WAYLAND_SOCK}" > "$DISPLAY_TARGET_FILE"
  DISPLAY_FLAGS=(
    --display0=width=1920,height=720,dpi=160,refresh_rate_hz="${FENRIR_NATIVE_HZ:-30}"
    --display1=
  )
  # Ensure cf-input-bridge is running before cvd start so cf_vhost_user_input attaches
  if ! pgrep -x cf-input-bridge >/dev/null 2>&1; then
    if [ -x /home/neura/cf-input-bridge/build/cf-input-bridge ]; then
      echo "Starting cf-input-bridge (evdev:auto -> cf-stream:index=0)..."
      nohup /home/neura/cf-input-bridge/build/cf-input-bridge \
        --source evdev:auto --sink cf-stream:index=0 \
        >/tmp/cf-input-bridge.log 2>&1 </dev/null &
      sleep 1
    else
      echo "WARNING: cf-input-bridge binary not found; touch input will not be bridged." >&2
    fi
  fi
else
  rm -f "$DISPLAY_TARGET_FILE"
  DISPLAY_FLAGS=(
    --display0=width=1280,height=480,dpi=112,refresh_rate_hz=15
    --display1=
  )
fi

FLAGS=(
  --daemon
  --cpus=4
  --memory_mb=6144
  --extra_kernel_cmdline="androidboot.selinux=permissive"
  "${DISPLAY_FLAGS[@]}"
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

if [ "$FRONTEND" = "native" ]; then
  # Work around gfxstream CompositorVk failing to allocate SurfaceView overlay memory on Broadcom V3D 7.1
  # (which otherwise renders SurfaceView layers such as Organic Maps as solid #FF0000 red).
  /home/neura/cf-fenrir/bin/adb connect 127.0.0.1:6520 >/dev/null 2>&1 || true
  /home/neura/cf-fenrir/bin/adb -s 127.0.0.1:6520 shell 'su 0 service call SurfaceFlinger 1008 i32 1' >/dev/null 2>&1 || true
  echo "Neurawin Fenrir launched in NATIVE WAYLAND mode (1920x720@${FENRIR_NATIVE_HZ:-30}Hz, zero Chromium)!"
  exit 0
fi

URL=$(cvd fleet | grep -oE 'https://[^"]+client\.html' | head -n 1 || true)
[ -z "$URL" ] && URL="https://localhost:1443/devices/cvd_1-1-1/files/client.html"
echo "Opening Waveshare kiosk to: $URL"

CHROMIUM_AUDIO_FLAGS=(--autoplay-policy=no-user-gesture-required)
if [ -S /tmp/cf-audio-reroute.sock ]; then
  # cf-audio-reroute owns host PipeWire playback; prevent Chromium from opening a
  # competing 512-frame WebRTC audio stream on the USB DAC.
  CHROMIUM_AUDIO_FLAGS=(--mute-audio --disable-audio-output)
fi

WAYLAND_DISPLAY=wayland-0 \
  nohup chromium --ozone-platform=wayland --kiosk --ignore-certificate-errors \
  "${CHROMIUM_AUDIO_FLAGS[@]}" \
  "$URL" >/tmp/fenrir-kiosk.log 2>&1 </dev/null &

echo "Neurawin Fenrir launched with Broadcom V3D hardware GPU! Check the Waveshare 12.3\" display."
