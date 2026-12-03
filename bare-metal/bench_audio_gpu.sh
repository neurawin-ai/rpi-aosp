#!/usr/bin/env bash
# Capture apples-to-apples GPU, CPU, RAM, ALSA/USB DAC, and AudioFlinger jitter/latency
# telemetry on bare-metal neurawin_garmr (AOSP 17 Automotive on Raspberry Pi 5).
#
# Usage:
#   ./bare-metal/bench_audio_gpu.sh [TARGET_ADB]
set -euo pipefail

ADB="${ADB:-$(command -v adb || echo "${HOME}/Library/Android/sdk/platform-tools/adb")}"
TARGET="${1:-192.168.1.106:5555}"

"$ADB" connect "$TARGET" >/dev/null 2>&1 || true
"$ADB" -s "$TARGET" wait-for-device

echo "=== 1. DEVICE & KERNEL ==="
"$ADB" -s "$TARGET" shell "getprop ro.product.name; getprop ro.product.model; getprop ro.build.version.release; uname -r"

echo "=== 2. NATIVE GPU RENDERER & DISPLAY ==="
"$ADB" -s "$TARGET" shell "dumpsys SurfaceFlinger | grep -E 'GLES:|Display 0|refresh' | head -n 8; wm size; wm density"

echo "=== 3. CPU & MEMORY UTILIZATION ==="
"$ADB" -s "$TARGET" shell "top -bn1 -m 10 | head -n 16; free -h"

echo "=== 4. ALSA SOUND CARDS (HDMI / USB DAC) ==="
"$ADB" -s "$TARGET" shell "cat /proc/asound/cards; echo ---; lsusb 2>/dev/null || true"

echo "=== 5. AUDIOFLINGER ACTIVE OUTPUTS, JITTER, LATENCY & UNDERRUNS ==="
"$ADB" -s "$TARGET" shell "dumpsys media.audio_flinger | grep -iE 'Output thread|Standby:|Sample rate:|HAL frame|Output devices:|Timestamp stats:|Hal write jitter|Threadloop write latency|underrun|Active tracks|Tracks of which|Master volume|writeErrors' | head -n 45"

echo "=== 6. CAR AUDIO SERVICE & SAFE MEDIA VOLUME STATE ==="
"$ADB" -s "$TARGET" shell "dumpsys audio | grep -iE 'mSafeMediaVolumeState|STREAM_MUSIC' -A 2 | head -n 12; dumpsys car_service --services CarAudioService | grep -iE 'Master muted|CarVolumeGroup\(0\)|Is Muted|Gain index|Address:' | head -n 15"
