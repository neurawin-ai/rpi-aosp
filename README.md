# rpi-aosp — NeuraWin Raspberry Pi 5 AOSP 17 Automotive Bench Scripts

Scripts, vendor init configs, benchmarks, and live turn-by-turn GPS simulation tools for bringing up **Android 17 Automotive (AAOS 17)** on **Raspberry Pi 5 (16 GB)** in two boot modes on the exact same hardware:

- **Bare-Metal (`bare-metal/`)** — `neurawin_garmr` (`aosp_rpi5_car` base, microSD boot, native KMS/DRM `1920×720@60 Hz`, direct ALSA USB DAC `FastMixer`).
- **Cuttlefish Virtualized (`cf/`)** — `neurawin_fenrir` (`aosp_cf_arm64_auto` base on Raspberry Pi OS Trixie NVMe SSD, hardware Broadcom `V3D 7.1.10.2` Vulkan Gfxstream + Chromium Wayland kiosk).
- **Live Turn-by-Turn GPS Simulator (`gps-sim/`)** — works on **both** bare-metal and Cuttlefish.

For full hardware wiring, Waveshare 12.3" (`1920×720`) notes, and side-by-side GPU/CPU/AudioFlinger benchmarks, see [docs/WAVESHARE_12_3_AOSP17_RPI5_SETUP.md](docs/WAVESHARE_12_3_AOSP17_RPI5_SETUP.md) and our published engineering post at [neurawin.net/blog/aosp17-cuttlefish-vs-bare-metal-rpi5/](https://neurawin.net/blog/aosp17-cuttlefish-vs-bare-metal-rpi5/).

### Prebuilt AOSP 17 Images
Prebuilt **AOSP 17 Automotive** images for both **Cuttlefish (`neurawin_fenrir`)** and **bare-metal Raspberry Pi 5 (`neurawin_garmr`)**—along with the NeuraWin AAOS RRO overlay APKs—are **available on request**. Contact [info@neurawin.net](mailto:info@neurawin.net) to request access.

---

## Repository Layout

```text
rpi-aosp/
├── bare-metal/                         # Bare-metal AOSP 17 Automotive (neurawin_garmr)
│   ├── vendor/
│   │   ├── hdmi_resync.sh              # Smart HDMI-A-1 resync (fixes post-reboot white Organic Maps card)
│   │   ├── hdmi_resync.rc              # Android init service for hdmi_resync.sh
│   │   ├── mock_gps.sh                 # Persistent static Mock GPS feeder with bearing/speed support
│   │   └── mock_gps.rc                 # Android init service for mock_gps.sh
│   ├── install_maps_overlays.sh        # Provision Organic Maps, AAOS RROs, 130 dpi, Safe Media bypass & hdmi_resync
│   ├── install_mock_gps.sh             # Push & start vendor/mock_gps.sh + mock_gps.rc on bare-metal target
│   ├── setup_audio_media.sh            # Install VLC ARM64, push 48 kHz audio files & scan MediaStore
│   └── bench_audio_gpu.sh              # Capture GPU, CPU, RAM, ALSA USB DAC & AudioFlinger jitter telemetry
├── cf/                                 # Cuttlefish AOSP 17 Automotive on RPi 5 (neurawin_fenrir)
│   ├── start-fenrir.sh                 # Persistent Cuttlefish launcher (Broadcom V3D Vulkan + Chromium kiosk)
│   ├── save_fenrir_v3d_config.sh       # Push & validate cf/start-fenrir.sh onto Pi 5 (~/start-fenrir.sh)
│   ├── install_fenrir_cf.sh            # Deploy Jenkins neurawin_fenrir images + static 8 GB sparse userdata.img
│   ├── install_fenrir_maps.sh          # Install Organic Maps, RRO overlays & Mock GPS inside Cuttlefish
│   ├── install_fenrir_vlc.sh           # Install VLC ARM64 & disable broken AOSP 17 LocalMediaPlayer
│   └── bench_fenrir_audio_gpu.sh       # Capture host+guest CPU, V3D Vulkan GPU & AudioFlinger jitter telemetry
├── gps-sim/                            # Live 2 Hz turn-by-turn GPS simulator (bare-metal OR Cuttlefish)
│   ├── sim_drive_lund.py               # Road-snapped 8.7 km Lund driving loop with real bearing & speed
│   ├── lund_route.json                 # OSRM polyline (Ideon -> Tornavägen -> Lund C -> Norra Ringen -> Ideon)
│   ├── MockGpsInjector.java            # Android LocationManager DEX injector (adds bearing + speed)
│   ├── mock_gps_injector.jar           # Precompiled 2.3 KB DEX helper pushed to /data/local/tmp/
│   └── build_injector.sh               # Recompiles mock_gps_injector.jar via javac + Android SDK d8
└── docs/
    └── WAVESHARE_12_3_AOSP17_RPI5_SETUP.md
```

---

## 1. Bare-Metal (`bare-metal/`) — `neurawin_garmr`

All bare-metal scripts default to ADB over TCP at `192.168.1.106:5555` (override by passing `TARGET` as the first argument).

| Script | Purpose | Example |
|---|---|---|
| `bare-metal/install_maps_overlays.sh` | Installs Organic Maps + `NeurawinCarLauncherOverlay` & `NeurawinCarSystemUIOverlay` RROs, sets `1920×720` / `130 dpi`, adds `audio.safemedia.bypass=true` (unlocks USB DAC volume past Android's `6/25` EU cap), installs the fixed `hdmi_resync.sh`, and reboots. | `./bare-metal/install_maps_overlays.sh 192.168.1.106:5555 /path/to/apks` |
| `bare-metal/install_mock_gps.sh` | Installs and starts `/vendor/bin/mock_gps.sh` + `/vendor/etc/init/mock_gps.rc` so Organic Maps always has a live GPS position on boot (`persist.vendor.neurawin.mock_location`). | `./bare-metal/install_mock_gps.sh 192.168.1.106:5555 55.6428,13.2063` |
| `bare-metal/setup_audio_media.sh` | Installs VLC ARM64 (`MediaBrowserService`), disables AOSP 17's broken stock `LocalMediaPlayer`, pushes `.flac`/`.mp3`/`.ogg`/`.wav` tracks into user 10 `Music/`, fixes ownership/SELinux, and scans them into MediaStore. | `./bare-metal/setup_audio_media.sh 192.168.1.106:5555 /path/to/48khz-music /path/to/vlc-arm64.apk` |
| `bare-metal/bench_audio_gpu.sh` | Dumps kernel, native `V3D 7.1.10.2` renderer, display refresh/DPI, CPU/RAM load, ALSA sound cards, `AudioFlinger` HAL write jitter / FastMixer latency, and Safe Media Volume state. | `./bare-metal/bench_audio_gpu.sh 192.168.1.106:5555` |
| `bare-metal/vendor/hdmi_resync.sh` + `.rc` | On-device init script that locks Waveshare `1920×720` during `bootanim` and **skips** re-toggling HDMI at `sys.boot_completed=1` if `HDMI-A-1` is already `connected` + `enabled` (fixing the post-reboot blank white Organic Maps `TaskView` bug). | Pushed automatically by `install_maps_overlays.sh` (or baked into `device/neurawin/garmr`). |
| `bare-metal/vendor/mock_gps.sh` + `.rc` | On-device persistent Mock GPS daemon with `appops` + `--supportsAltitude --supportsSpeed --supportsBearing`. | Pushed automatically by `install_mock_gps.sh` (or baked into `device/neurawin/garmr`). |

---

## 2. Cuttlefish (`cf/`) — `neurawin_fenrir`

All Cuttlefish scripts default to SSH target `neura@192.168.1.106` (override by passing `USER@HOST` as the first argument).

| Script | Purpose | Example |
|---|---|---|
| `cf/start-fenrir.sh` | Runs **on the Raspberry Pi 5 host** (`~/start-fenrir.sh`). Pins `VK_ICD_FILENAMES` & `VK_DRIVER_FILES` to `/usr/share/vulkan/icd.d/broadcom_icd.json` with `--gpu_mode=gfxstream_guest_angle --gpu_vhost_user_mode=off` (hardware `V3D 7.1.10.2` Vulkan 1.3), resumes persistently (`cvd stop && cvd start --resume=true --data_policy=use_existing` — never `cvd reset -y`), unmutes PipeWire to 75%, and launches Chromium Wayland kiosk with `--autoplay-policy=no-user-gesture-required`. | `ssh neura@192.168.1.106 '~/start-fenrir.sh'` |
| `cf/save_fenrir_v3d_config.sh` | Copies `cf/start-fenrir.sh` onto `neura@<pi-ip>:~/start-fenrir.sh` (backing up the previous script to `.bak`) and checks syntax with `bash -n`. | `./cf/save_fenrir_v3d_config.sh neura@192.168.1.106` |
| `cf/install_fenrir_cf.sh` | Deploys custom Jenkins `neurawin_fenrir` images to `/home/neura/cf-fenrir`, creates a static 8 GB sparse base `userdata.img` (preventing `assemble_cvd` from wiping `overlay.img` on resume), installs `cf/start-fenrir.sh`, and boots Cuttlefish. | `./cf/install_fenrir_cf.sh neura@192.168.1.106 /path/to/neurawin_fenrir-img` |
| `cf/install_fenrir_maps.sh` | Installs Organic Maps, `NeurawinCarLauncherOverlay` & `NeurawinCarSystemUIOverlay` RROs, and persistent Mock GPS inside the Cuttlefish guest (`127.0.0.1:6520`). | `./cf/install_fenrir_maps.sh neura@192.168.1.106 55.6428,13.2063 /path/to/apks` |
| `cf/install_fenrir_vlc.sh` | Installs VLC ARM64 into AAOS user 10 inside Cuttlefish and disables broken stock `LocalMediaPlayer`. | `./cf/install_fenrir_vlc.sh neura@192.168.1.106 /path/to/vlc-arm64.apk` |
| `cf/bench_fenrir_audio_gpu.sh` | Captures Pi 5 host CPU/RAM load (`crosvm`, `webRTC`, `chromium`), guest `SurfaceFlinger` V3D renderer, `AudioFlinger` jitter/underruns, and recent `VRTIO_SND` / GPU `launcher.log` entries. | `./cf/bench_fenrir_audio_gpu.sh neura@192.168.1.106` |

---

## 3. Live Turn-by-Turn GPS Driving Simulator (`gps-sim/`)

Android's built-in `cmd location providers set-test-provider-location` omits `bearing` and `speed`, which leaves Organic Maps stuck on a static 2D blue dot. `gps-sim/sim_drive_lund.py` solves this by pushing a 2.3 KB DEX helper (`mock_gps_injector.jar`) to `/data/local/tmp/` and streaming real **latitude, longitude, heading (bearing°), and speed (m/s)** at 2 Hz into Android's `gps` and `fused` providers—unlocking Organic Maps' **3D directional navigation arrow, live speedometer, speed-limit indicator, and turn-by-turn maneuver banners**.

| File | Purpose |
|---|---|
| `gps-sim/sim_drive_lund.py` | Main runner. Pauses static `persist.vendor.neurawin.mock_location=off`, streams 2 Hz road-interpolated fixes in an endless loop along Lund streets, and cleanly restores static Mock GPS (`55.6428,13.2063`) on `Ctrl-C`. |
| `gps-sim/lund_route.json` | 8,696 m OSRM road-snapped loop through Lund, Sweden (484 vertices: **Ideon → Tornavägen → Lund C → Norra Ringen → Ideon**). |
| `gps-sim/MockGpsInjector.java` | Java source for the reflection-based `ILocationManager.setTestProviderLocation` CLI helper run via `app_process`. |
| `gps-sim/mock_gps_injector.jar` | Precompiled DEX jar (works on Android 14–17). |
| `gps-sim/build_injector.sh` | Recompiles `mock_gps_injector.jar` from `MockGpsInjector.java` using `javac` + Android SDK `d8`. |

### Quick Start
```bash
# Bare-metal neurawin_garmr (default 192.168.1.106:5555 @ 50 km/h)
./gps-sim/sim_drive_lund.py

# Stay below 40 km/h city limits
./gps-sim/sim_drive_lund.py --speed-kmh 38

# Run against Cuttlefish neurawin_fenrir (after `ssh -L 6520:127.0.0.1:6520 neura@192.168.1.106`)
./gps-sim/sim_drive_lund.py --target 127.0.0.1:6520
```

---

## Prerequisites
- **Host:** macOS or Linux with `adb` (`platform-tools`), `ssh`/`scp`, and Python 3.9+.
- **Target APKs** (not committed to Git; pass via `APK_DIR`): `organicmaps.apk`, `vlc-arm64.apk`, `NeurawinCarLauncherOverlay.apk`, `NeurawinCarSystemUIOverlay.apk`.
- **Optional (to rebuild `mock_gps_injector.jar`):** JDK 11+ and Android SDK (`build-tools` `d8` + `android.jar`).

---

## License

Licensed under the [Apache License, Version 2.0](LICENSE) — matching the AOSP, Cuttlefish, and COVESA/Kuksa ecosystem. Third-party applications referenced by the provisioning scripts (such as Organic Maps and VLC) remain subject to their respective licenses.
