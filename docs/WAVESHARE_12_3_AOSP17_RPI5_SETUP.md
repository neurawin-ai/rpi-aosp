# Raspberry Pi 5 + Waveshare 12.3" (1920×720) — AOSP 17 Setup & Notes

**Updated:** 2026-11-30  
**Device:** `robbie2` — Raspberry Pi 5 (16 GB RAM, BCM2712), Raspberry Pi M.2 HAT+ (512 GB NVMe SSD)  
**Display:** Waveshare 12.3" 1920×720 Capacitive In-Cell Touch LCD (`WSD WSD123`, 10-point USB HID touch)  
**Assets in this folder:**
- `NeurawinGarmrAOSP17-20261127-build2.img.xz` — Custom Jenkins-built bare-metal **Android 17 Automotive (`neurawin_garmr`)** for RPi 5
- `organicmaps.apk` — Official F-Droid open-source OpenStreetMap navigation APK (`app.organicmaps`, no GMS)
- `AOSP17-20261030-KonstaKANG-rpi5.img` / `.zip` — KonstaKANG bare-metal AOSP 17 (Tablet UI smoke-test image)
- `neurawin-wallpaper-1920x720.png` — Centered NeuraWin logo wallpaper (`1920×720`, `#000000`, installed directly via `set_wallpaper.sh` to bypass AOSP's portrait wallpaper-picker crop bug)
- `bootanimation.zip` — Centered NeuraWin boot animation (`460×460` @ 30 fps on `#000000`, 1s fade-in + 2s pulse, uncompressed `0%` ZIP)
- `install_rpi5_setup.sh` / `set_wallpaper.sh` — Helper ADB install scripts

---

## 1. Hardware Wiring & Dual-Boot Layout

### Waveshare 12.3" Wiring (Pi 5)
1. **5V Power:** External 5V (2A–3A) adapter into the display's 5V Power port (do not power solely from Pi USB).
2. **Video (HDMI):** Micro-HDMI → HDMI from **HDMI0** (the micro-HDMI port closest to Pi 5's USB-C power jack = `HDMI-A-1`). KonstaKANG AOSP outputs only to HDMI0 by default.
3. **Touch (USB):** USB-A on Pi 5 → USB-C **Touch** port on the Waveshare display (driver-free `hid-multitouch` in both Pi OS and AOSP 17).

### Verified EDID Modes (`WSD WSD123`)
Captured via `wlr-randr` / `/sys/class/drm/card*-HDMI-A-1/modes`:
- `1920x720 @ 60.008999 Hz` (preferred, pixel clock `98900 kHz`, `1920 2040 2072 2180 / 720 736 746 756`)
- `1920x720 @ 59.303001 Hz`
- **No** `1920x1080` or `1280x720` modes are advertised in EDID.

### Dual-Boot EEPROM Configuration
- **Bootloader order:** `BOOT_ORDER=0xf461` (read right-to-left: `1` = microSD first, `6` = NVMe SSD second, `4` = USB third).
  - **microSD inserted:** Boots bare-metal **AOSP 17** (`192.168.1.106` on Ethernet, ADB on port `5555`).
  - **microSD removed:** Boots **Raspberry Pi OS (Debian 13 Trixie)** off the NVMe SSD (`robbie2.local`, PCIe Gen 3 enabled via `dtparam=pciex1_gen=3` → ~871 MB/s read, ~794 MB/s write) with **Cuttlefish AAOS 17**.

---

## 2. Bare-Metal AOSP 17 Configuration (microSD `/boot`)

Flashed from `AOSP17-20261030-KonstaKANG-rpi5.img` using Raspberry Pi Imager (*Use custom*, no OS customisation).

### `/boot/cmdline.txt`
Single line (note: **no `M` flag** so KMS uses the panel's native `60.009 Hz` EDID timing rather than a synthetic CVT mode, while **`D`** forces digital HDMI-A-1 active):
```text
console=ttyAMA10,115200 androidboot.hardware=rpi5 androidboot.selinux=permissive video=HDMI-A-1:1920x720@60D
```

### `/boot/resolution.txt`
KonstaKANG ships with `1920x1080`, which the `WSD123` panel rejects. Pin to:
```text
1920x720@60
```

### `/boot/config_user.txt`
```text
disable_fw_kms_setup=1
```

---

## 3. Waveshare `WSD123` Post-Boot Black Screen & Fix

### Symptom & Root Cause
- Android 17 boots completely in ~14 seconds (`sys.boot_completed=1`, `SurfaceFlinger` + `V3D` + `drm_hwcomposer` active at `1920x720@60`, `0` commit failures, `0` HVS underruns, `screencap` renders normally).
- However, the `WSD123` HDMI controller loses sync right after the kernel→`drm_hwcomposer` modeset handoff, leaving the panel lit black until an HDMI hotplug/redetect occurs.

### Verified Software Fix (1-second DRM hotplug toggle)
```bash
echo off > /sys/class/drm/card1-HDMI-A-1/status
sleep 1
echo detect > /sys/class/drm/card1-HDMI-A-1/status
```
Via ADB from macOS:
```bash
~/Library/Android/sdk/platform-tools/adb connect 192.168.1.106:5555
~/Library/Android/sdk/platform-tools/adb -s 192.168.1.106:5555 shell \
  "su 0 sh -c 'echo off > /sys/class/drm/card1-HDMI-A-1/status ; sleep 1 ; echo detect > /sys/class/drm/card1-HDMI-A-1/status'"
```

### Automating in Custom AOSP / `aosp_rpi5_car` (`init.rpi5.rc`)
Add a oneshot vendor service triggered right as `bootanim` starts (`init.svc.bootanim=running`) so the screen resyncs in time to show the **NeuraWin boot animation** and stays locked straight into the launcher (e.g. `/vendor/etc/init/hdmi_resync.rc` + `/vendor/bin/hdmi_resync.sh`):
```rc
service vendor.hdmi_resync /vendor/bin/sh /vendor/bin/hdmi_resync.sh
    class late_start
    user root
    group root
    seclabel u:r:su:s0
    oneshot
    disabled

on property:init.svc.bootanim=running
    start vendor.hdmi_resync
```
Where `/vendor/bin/hdmi_resync.sh` (`chmod 755`) is:
```sh
#!/vendor/bin/sh
sleep 1
for p in /sys/class/drm/card*-HDMI-A-1/status; do
    [ -e "$p" ] || continue
    echo off > "$p"
    sleep 1
    echo detect > "$p"
done
```

---

## 4. UI Navigation & NeuraWin Branding via ADB

```bash
ADB=~/Library/Android/sdk/platform-tools/adb
TARGET=192.168.1.106:5555

# Connect
$ADB connect $TARGET

# Switch from gesture nav to classic 3-button navigation
$ADB -s $TARGET shell "cmd overlay disable com.android.internal.systemui.navbar.gestural ; cmd overlay enable com.android.internal.systemui.navbar.threebutton"

# Push 1920x720 NeuraWin wallpaper & trigger MediaScanner
$ADB -s $TARGET push ~/neuRaWin/RPI5-images/neurawin-wallpaper-1920x720.png /sdcard/Pictures/
$ADB -s $TARGET shell "am broadcast -a android.intent.action.MEDIA_SCANNER_SCAN_FILE -d file:///sdcard/Pictures/neurawin-wallpaper-1920x720.png"

# Install NeuraWin bootanimation.zip to /product/media/bootanimation.zip
$ADB -s $TARGET push ~/neuRaWin/RPI5-images/bootanimation.zip /sdcard/Download/
$ADB -s $TARGET shell "su 0 sh -c 'mount -o rw,remount / ; mkdir -p /product/media ; cp /sdcard/Download/bootanimation.zip /product/media/bootanimation.zip ; chmod 644 /product/media/bootanimation.zip'"

# Live 5-second preview of bootanimation.zip without rebooting
$ADB -s $TARGET shell "su 0 setprop ctl.start bootanim ; sleep 5 ; su 0 setprop ctl.stop bootanim"
```

---

## 5. Building Bare-Metal Android 17 Automotive (`neurawin_garmr`) & Cuttlefish (`neurawin_fenrir`)

### Gerrit & Jenkins CI Pipeline (`neurawin.lan`)
All AOSP 17 builds mirror the A15 `sleipnir` convention without touching A15 (`main`):

- **Gerrit `neurawin/manifest` (`main`):**
  - `aosp/android-17.0.0_r1.xml` — upstream AOSP 17 (`https://android.googlesource.com/`)
  - `aosp/rpi5-android-17.0.xml` + `aosp/rpi5-remove-projects.xml` — `raspberry-vanilla` `android-17.0`
  - `vendor/extensions-a17.xml` — pulls `vendor/neurawin/extensions` (`refs/heads/android-17`), `external/eclipse-kuksa`, `external/remotivelabs`, `external/covesa-vss-release`
  - `targets/fenrir.xml` — ARM64 Cuttlefish Android 17 Automotive
  - `targets/garmr.xml` — Bare-metal RPi 5 Android 17 Automotive
- **Gerrit `vendor/neurawin/extensions` (`android-17` branch — zero A15 files):**
  - `device/neurawin/common/neurawin_a17_common.mk` + `device/neurawin/common/assets/bootanimation.zip`
  - `device/neurawin/fenrir/` → `lunch neurawin_fenrir-trunk_staging-userdebug` (`aosp_cf_arm64_auto` base)
  - `device/neurawin/garmr/` → `lunch neurawin_garmr-cp2a-userdebug` (`aosp_rpi5_car` base, `PLATFORM_VERSION=17` `REL`, rootless `mkimg_garmr.sh`)
- **Build server storage (`/mnt/ssd`, 4 TB SSD) & Artifacts (`nw-aosp-artifacts` on Google Drive):**
  - Local reference mirror: `/mnt/ssd/aosp17-mirror` (`.mirror_ready` marker; cuts clean `repo sync` to ~5 min)
  - Shared `ccache`: `/mnt/ssd/jenkins/ccache-a17` (`150G`)
  - Jenkins jobs (both lock `aosp-shared-workspace`, upload via `rclone` → `gdrive-aosp:${JOB_NAME}/build-${BUILD_NUMBER}-${BUILD_ID}/`, no local `.img` archiving on `/`):
    - **`aosp17-fenrir-nightly`** → `neurawin_fenrir-img-*.zip`, `cvd-host_package.tar.gz`, `SHA256SUMS`
    - **`aosp17-garmr-nightly`** → `NeurawinGarmrAOSP17-<DATE>-build<N>.img.xz` (~750 MB), `SHA256SUMS`

---

## 6. Verified `neurawin_garmr` Configuration for Waveshare 12.3" (`WSD123`)

Findings verified live on `robbie2` with `NeurawinGarmrAOSP17-20261127-build2.img.xz`:

1. **Force native `1920x720` in `drm_hwcomposer` (CRITICAL):**
   - Upstream `device/brcm/rpi5/vendor.prop` sets `vendor.hwc.drm.force_mode=1920x1080`, which `WSD123` rejects — causing `drm_hwcomposer` to fall back to `1024x768` (black / no-signal screen).
   - Required override in `neurawin_garmr.mk` (and `/vendor/build.prop`):
     ```makefile
     PRODUCT_VENDOR_PROPERTIES += \
         vendor.hwc.drm.force_mode=1920x720
     ```
2. **Display density (`160 dpi` for `1920×720` AAOS):**
   - Default `240 dpi` makes AAOS permission dialogs taller than `720 px`, clipping Allow/Deny buttons off the bottom edge.
   - Verified fix: **`160 dpi`** (`wm density 160` live; `ro.sf.lcd_density=160` in `neurawin_garmr.mk`).
3. **Waveshare HDMI resync (`hdmi_resync.rc` + `hdmi_resync.sh`):**
   - Use `sleep 2` between `echo off` and `echo detect` so the `WSD123` sink cleanly re-locks.
   - Trigger on **both** `on property:init.svc.bootanim=running` (shows NeuraWin boot animation) and `on property:sys.boot_completed=1` (keeps display locked into AAOS CarLauncher without power-cycling the screen).
4. **Rootless RPi 5 image builder (`device/neurawin/garmr/mkimg_garmr.sh`):**
   - Builds the exact MBR layout (`p1` 128M FAT32 boot, `p2` extended, `p3` userdata, `p5` 3G system, `p6` 384M vendor, `p7` 16M metadata) using `sfdisk`, `mke2fs`, `mtools` (`mcopy`/`mtype`), and `dd` with zero `sudo` or `kpartx`.
   - Automatically patches `boot/cmdline.txt` (`video=HDMI-A-1:1920x720@60D`) and `boot/config.txt` (`disable_fw_kms_setup=1`).
5. **Disable stock AAOS `LocalMediaPlayer` bug:**
   - Stock `com.android.car.media.localmediaplayer` gets stuck in `PLAYING(3)` at `position=0`.
   - Disable on AAOS driver user 10:
     ```text
     pm disable-user --user 10 com.android.car.media.localmediaplayer
     am force-stop --user 10 com.android.car.media.localmediaplayer
     ```
6. **Open-source OpenStreetMap navigation (`Organic Maps`, no GMS) + AAOS Home Card RRO + Mock GPS:**
   - Official F-Droid FOSS APK (`app.organicmaps`, saved at `~/neuRaWin/RPI5-images/organicmaps.apk`).
   - Runs natively on Pi 5 V3D GPU with offline Southern Sweden/Europe vector maps.
   - **AAOS Home screen map card & bottom Dock RRO overlays** (installed via `install_maps_overlays.sh` into `/vendor/overlay/`, and staged as Soong `runtime_resource_overlay` modules in `vendor/neurawin/extensions/overlay/`):
     - `NeurawinCarLauncherOverlay` (`com.android.car.carlauncher`): sets `config_homeCardPreferredMapActivities`, `config_smallCanvasOptimizedMapIntent`, and `config_taskViewPackages` to `app.organicmaps/app.organicmaps.DownloadResourcesActivity` (renders live inside the `1488×548` Home screen map card).
     - `NeurawinCarSystemUIOverlay` (`com.android.systemui`): pins `app.organicmaps/app.organicmaps.DownloadResourcesActivity` first in `config_defaultDockApps`.
   - **Live Mock GPS position (`install_mock_gps.sh` → `/vendor/bin/mock_gps.sh` + `/vendor/etc/init/mock_gps.rc`):**
     - Requires `appops set --uid 0 android:mock_location allow`, `appops set --uid 2000 android:mock_location allow`, `cmd location set-location-enabled true --user 0` AND `--user 10`, and pushing fixes to **`fused`** (which Organic Maps subscribes to) + `gps`.
     - Change position anytime: `setprop persist.vendor.neurawin.mock_location "55.6428,13.2063"` (or `off`).
   - Useful AAOS driver user-10 commands:
     ```text
     pm grant --user 10 app.organicmaps android.permission.ACCESS_FINE_LOCATION
     pm grant --user 10 app.organicmaps android.permission.ACCESS_COARSE_LOCATION
     am start --user 10 -n app.organicmaps/app.organicmaps.DownloadResourcesActivity
     ```
7. **Raspberry Pi Debug Probe UART Console (`ttyAMA10`, `115200`):**
   - Plug the 3-pin JST-SH cable into **`U`** on the Debug Probe and **straight down vertically** into the 3-pin UART socket between `HDMI0` and `HDMI1` on Pi 5.
   - Open on macOS: `screen /dev/cu.usbmodem* 115200` (exit: `Ctrl+A`, `K`, `Y`).
   - Mute kernel/servicemanager console spam cleanly: `echo 0 0 0 0 > /proc/sys/kernel/printk`.
   - Enable ADB over TCP on `robbie2`: `setprop service.adb.tcp.port 5555 ; stop adbd ; start adbd`.

---

## 7. Reference: Cuttlefish AAOS 17 on NVMe (`neurawin_fenrir`)

When booted without the microSD card (`robbie2.lan`, Ethernet `192.168.1.106`), Cuttlefish host packages (`cuttlefish-base` / `cuttlefish-user` `1.57.15 arm64`) run on Raspberry Pi OS Trixie:
- **Google prebuilt reference:** `/home/neura/cf` (`16968706/aosp_cf_arm64_auto-userdebug`), started via `~/start-cf.sh`.
- **Custom Jenkins-built `neurawin_fenrir`:** deployed via `~/neuRaWin/RPI5-images/install_fenrir_cf.sh` into `/home/neura/cf-fenrir` (reusing ARM64 `bin/`, `etc/`, `lib64/`, `usr/`, and `bootloader` from `/home/neura/cf`, plus `neurawin_fenrir-img-*.zip`).
  - **Important first-boot & persistence fix (`FBE setup failed` + `overlay.img` retention):**
    - Replace the zip's prebuilt sparse `userdata.img` with a clean 8 GB blank sparse base file at `/home/neura/cf-fenrir/userdata.img` (and remove any macOS `._*` AppleDouble files). Keeping a static `/home/neura/cf-fenrir/userdata.img` (`artifacts/0/userdata.img`) prevents `assemble_cvd` from recreating `instances/cvd-1/userdata.img` and marking `overlay.img` out-of-date on restart.
    - Verified across an abrupt power loss: `~/start-fenrir.sh` **never runs `cvd reset -y`** — if `cvd_1` is already `Running` it just reopens Chromium kiosk; if `Stopped` or `Unreachable` (after a Pi reboot) it runs `cvd stop` → `cvd start --resume=true --data_policy=use_existing`, preserving all installed apps (Organic Maps, VLC), `/vendor/overlay` RROs, Mock GPS, offline maps, and music. Run `cvd stop` before shutting down the Pi 5; **`cvd reset -y` wipes `overlay.img` and `userdata.img`**.
  - **Hardware VideoCore VII GPU Acceleration (`V3D 7.1.10.2` Vulkan 1.3 via Cuttlefish Gfxstream — BREAKTHROUGH):**
    - On Raspberry Pi OS Trixie (`Mesa 26.2.7` / `V3DV Mesa` Vulkan `1.3.354`, `/dev/dri/renderD128`), Cuttlefish `1.57.15` fails out of the box with `--gpu_mode=gfxstream_guest_angle` for two subtle reasons:
      1. Default `--gpu_vhost_user_mode=auto` enables out-of-process `vhost-user-gpu`, which requires `VK_EXT_external_memory_host` (absent on `V3DV`) → fix with **`--gpu_vhost_user_mode=off`** (in-process `crosvm` virtio-gpu).
      2. Even with `--gpu_vhost_user_mode=off`, the Vulkan loader ranks CPU `llvmpipe` (Vulkan 1.4.354) ahead of hardware `V3D 7.1.10.2` (Vulkan 1.3.354), pegging `crosvm` at `329%` CPU → fix by pinning:
         ```bash
         export VK_ICD_FILENAMES=/usr/share/vulkan/icd.d/broadcom_icd.json
         export VK_DRIVER_FILES=/usr/share/vulkan/icd.d/broadcom_icd.json
         ```
    - Verified live inside Android guest (`dumpsys SurfaceFlinger`):
      ```text
      GLES: Google Inc. (Broadcom), ANGLE (Broadcom, Vulkan 1.3.354 (Virtio-GPU GFXStream (V3D 7.1.10.2) (0x55701C33)), Broadcom-26.0.99)
      ```
    - **Measured Pi 5 Performance & Audio Jitter Comparison (`neurawin_fenrir`, dual displays `1920×720` + `400×600`):**

      | Configuration | Guest Renderer | `crosvm` CPU | `webRTC` CPU | `AudioOut_D` HAL Write Jitter (min / max) | Notes |
      |---|---|---:|---:|---:|---|
      | `guest_swiftshader`, 4 vCPUs, 30 Hz | CPU SwiftShader | ~195% | ~88% | `-53 ms / +57 ms` | Software rendering |
      | `gfxstream_guest_angle` (unpinned ICD) | CPU `llvmpipe` | ~329% | — | — | Host CPU saturated |
      | **`V3D 7.1.10.2` (`broadcom_icd.json`), 4 vCPUs, 30 Hz** | **Hardware V3D Vulkan 1.3** | ~157% | ~116% | `-79 ms / +75 ms` | **Smoothest UI & Organic Maps; saved in `~/start-fenrir.sh`** |
      | `V3D 7.1.10.2` (`broadcom_icd.json`), 3 vCPUs, 20 Hz | Hardware V3D Vulkan 1.3 | ~191–233% | ~94–97% | `-30..85 ms / +29..105 ms` | 20 Hz feels sluggish; under sustained playback `max write latency` still hits `210 ms` |

  - Verified live on `robbie2`: `ro.product.name=neurawin_fenrir`, `ro.product.model=Neurawin Fenrir (Cuttlefish ARM64 Auto)`, `sys.boot_completed=1`.
  - **Touch fix:** If `WSD123` (`0712:000a`) disappears from `lsusb` or stops responding, reseat/switch its Pi 5 USB port (or power-cycle the Waveshare 5V supply) and ensure Chromium kiosk runs with `--ozone-platform=wayland` (not `x11`).
  - **Audio Output & Quality Analysis (Waveshare 3.5 mm & Bowers & Wilkins MM-1 USB DAC `19b5:0004`):**
    - Add `--autoplay-policy=no-user-gesture-required` to Chromium kiosk in `~/start-fenrir.sh` (otherwise Chromium blocks WebRTC `<audio>` autoplay).
    - Ensure Pi OS PipeWire default sink (`vc4-hdmi-0` or USB `MM-1 Analog Stereo`) is unmuted at `0.75` (`XDG_RUNTIME_DIR=/run/user/1000 wpctl set-mute @DEFAULT_AUDIO_SINK@ 0 && wpctl set-volume @DEFAULT_AUDIO_SINK@ 0.75`).
    - Boost AAOS `CarAudioService` volume groups above their nearly-silent `-45.5 dB` default (`cmd car_service set-group-volume 0 <0..3> 80`). Note: AAOS on-screen volume sliders did not scale `BUS00_MEDIA` loudness (`CarAudioService` reports `useCoreAudioVolume: true`, `current gain: -1`), so adjust output level via PipeWire (`wpctl`) or speaker hardware controls.
    - Verified live on both HDMI0 → Waveshare 3.5 mm and direct USB **Bowers & Wilkins MM-1 (`19b5:0004`, `card 2: MM1`, UAC)** DAC: host `pw-play` is crystal clear, while Cuttlefish guest audio (`AudioOut_D` `-13 dBFS` → `virtio-snd` → `webRTC` → Chromium → PipeWire → MM-1) plays audibly from `tinyplay`, AAOS Settings → Sound, and **VLC 3.7.1 (ARM64)** (`ABBA` MP3s).
    - **Root Cause of Cuttlefish Audio Jitter & Dropouts on Pi 5 (Key Blog/Report Finding):**
      - Even with hardware **Broadcom V3D 7.1.10.2** GPU enabled, `crosvm` (`157–233%`) + `webRTC` (`97–116%`, software-encoding two displays `1920×720` + `400×600`) + `chromium` (`45–78%`) consume **`~350–380%` of Pi 5's 400% CPU budget**.
      - Under CPU contention, `AudioOut_D` `Threadloop write latency` spikes up to **`210 ms`** (vs 85 ms period), triggering repeated ALSA/HAL XRun restarts (`VRTIO_SND_R_PCM_STOP → RELEASE → PREPARE → START` every 5–20 s in `launcher.log`), compounded by Cuttlefish WebRTC's voice-oriented Opus compression — clearly audible on reference B&W MM-1 monitors.
      - Hot-plugging a USB DAC (`MM-1`) while Chromium is already streaming can also wedge the active WebRTC audio stream until a clean `cvd stop && ~/start-fenrir.sh`.
      - **Architectural takeaway:** Cuttlefish on Pi 5 with V3D Vulkan is great for functional AAOS IVI/navigation/app development; for **uncompressed hi-fi 48 kHz PCM / sub-5 ms, 0-XRun automotive audio**, run **bare-metal `neurawin_garmr`** (zero `crosvm`/`webRTC`/`chromium` overhead, direct V3D + `snd-usb-audio` to B&W MM-1 or Focusrite Scarlett) or a multi-core Arm workstation (SOAFEE) / direct USB audio passthrough.
  - **Local Music Playback (VLC for Android ARM64, replacing broken stock `LocalMediaPlayer`):**
    - Stock AOSP 17 `com.android.car.media.localmediaplayer` has `targetSdk=10000` without `READ_MEDIA_AUDIO` (blind to external `Music/` on Android 13+) and stalls at `0:00` with zero audio — keep it disabled on user 10.
    - Official **VLC 3.7.1 ARM64** (`aosp/vlc-arm64.apk`, installed via `install_fenrir_vlc.sh`) registers native AAOS `MediaBrowserService` (`org.videolan.vlc/org.videolan.vlc.PlaybackService`), integrates with AAOS Media Center & Home Media Card, and plays 48 kHz / 192 kbps MP3s pushed to `/data/media/10/Music/ABBA/` (`push_abba_to_fenrir.sh`, indexed via per-file `content call --user 10 --uri content://media --method scan_file --arg /storage/emulated/10/Music/ABBA/<file>`).
  - **Dual-Display Note (`1920×720` Center Stack + `400×600` Instrument Cluster):**
    - Display 0 (`1920×720`) runs `CarLauncher` with Organic Maps embedded in the Home card; Display 1 (`400×600`) runs `android.car.cluster/.MainClusterActivity`. Because `app.organicmaps/.MwmActivity` is single-instance and doesn't declare an AAOS Cluster Navigation activity, simultaneous dual-screen maps require either a second lightweight OSM/MapLibre cluster app on Display 1 (sharing the same Mock GPS) or hiding Display 1 for single-screen center-stack demos.
  - **WebRTC reconnect note:** Unplugging/replugging `eth0` can drop the Chromium WebRTC ICE session (`ICE connection state: Disconnected`). Simply re-run `~/start-fenrir.sh` to reload the kiosk without restarting Fenrir.
  - **Organic Maps + RROs + Mock GPS (`install_fenrir_maps.sh`):** Installed `app.organicmaps` (user 10), `NeurawinCarLauncherOverlay.apk` & `NeurawinCarSystemUIOverlay.apk` into `/vendor/overlay/` via `adb root` + `adb remount` (`overlayfs`), `/vendor/bin/mock_gps.sh` (`55.6428,13.2063`), and Southern Sweden offline maps (`World.mwm`, `WorldCoasts.mwm`, `Sweden_Sodra Gotaland.mwm`, backed up in `~/organicmaps-backup/261110/`).
  - **Wi-Fi / NVMe RF interference note:** `dtparam=pciex1_gen=3` on the M.2 HAT+ causes ~50% packet loss on Pi 5 onboard Wi-Fi under Cuttlefish NVMe I/O (both 5 GHz and 2.4 GHz). Use Ethernet (`192.168.1.106`) for large transfers or drop to `dtparam=pciex1_gen=2` in `/boot/firmware/config.txt`.
  - **Helper Scripts Inventory (`~/neuRaWin/RPI5-images/`):**
    - `install_fenrir_cf.sh` — Deploy Jenkins `neurawin_fenrir-img-*.zip` onto `robbie2:/home/neura/cf-fenrir`
    - `save_fenrir_v3d_config.sh` — Write verified hardware V3D GPU + 4 vCPU + 30 Hz + PipeWire `0.75` persistent `~/start-fenrir.sh` on `robbie2`
    - `install_fenrir_maps.sh` — Install Organic Maps, Home/Dock RROs, Mock GPS, and backed-up `.mwm` offline maps
    - `push_abba_to_fenrir.sh` / `fix_abba_media.sh` — Push tagged 48 kHz MP3s to user 10 `Music/` and index into MediaStore
    - `install_fenrir_vlc.sh` — Install official VLC 3.7.1 ARM64 AAOS MediaBrowserService & disable broken stock `LocalMediaPlayer`
    - `check_fenrir_gpu.sh` / `test_fenrir_gpu.sh` / `check_v3d_audio.sh` — Cuttlefish GPU & audio telemetry/benchmarking helpers
    - `setup_garmr_music.sh` / `bench_garmr_audio_gpu.sh` — Bare-metal `neurawin_garmr` VLC + ABBA installer and apples-to-apples GPU/CPU/AudioFlinger benchmark

---

## 8. Architecture Proposals & Report #1 Plan (NeuraWin Blog Series)

### A. Proposed Cuttlefish Audio Optimization: Virtual ALSA (`snd-aloop`) / PipeWire Bridge
- **Current bottleneck:** Cuttlefish's `crosvm` (`--sound=/tmp/cf_avd_1000/cvd-1/internal/audio_server.sock`) feeds raw uncompressed 48 kHz PCM frames (tagged per AAOS bus `stream_id=1..6`) into the host `webRTC` process, which mixes all 6 buses into a single voice-tuned **WebRTC Opus** RTP `MediaStreamTrack` → localhost SRTP → Chromium NetEQ jitter buffer → PipeWire.
- **Proposed decoupled architecture:** Keep WebRTC strictly for display + touch, and replace/intercept the `audio_server.sock` consumer with a lightweight host bridge daemon (or native `crosvm` ALSA backend) that routes each `stream_id` (`BUS00_MEDIA`, `BUS01_NAV_GUIDANCE`, `BUS02_NOTIFICATION`, etc.) directly to:
  1. **Virtual ALSA loopback devices** (`modprobe snd-aloop` → `hw:Loopback,0,0..5`), or
  2. **Per-bus host PipeWire nodes** routed directly to physical outputs (e.g. `BUS00_MEDIA` → B&W MM-1 USB DAC, `BUS01_NAV` → secondary speaker) or tapped into host DSP / AEC / Voice Agent pipelines.
- **Expected benefits:** Eliminates WebRTC Opus compression and Chromium NetEQ jitter completely, and preserves all 6 AAOS automotive audio buses independently on the host.

### B. Report #1 Plan: Virtualized (`neurawin_fenrir`) vs Bare-Metal (`neurawin_garmr`) AOSP 17 on Raspberry Pi 5
- **Series roadmap:**
  - **Report #1 (Next):** Apples-to-apples comparison of Cuttlefish (`neurawin_fenrir`, NVMe + V3D Vulkan Gfxstream) vs Bare-Metal (`neurawin_garmr`, microSD + native Mesa V3D + direct ALSA/USB) on identical hardware (**Raspberry Pi 5 16 GB + Waveshare 12.3" `1920×720` touch + Bowers & Wilkins MM-1 USB DAC**) running the identical AOSP 17 workload (**Organic Maps + Southern Sweden + Mock GPS + VLC 3.7.1 + 19 ABBA 48 kHz MP3s**).
  - **Follow-on reports:** Tying PiCar + AOSP 17 together via **RemotiveLabs (`rl`) topology** (VHAL / Kuksa / VSS), plus host-side Cuttlefish virtual ALSA / PipeWire multi-bus audio decoupling.
- **Measured Apples-to-Apples Results (Same Pi 5 16 GB + Waveshare 12.3" `1920×720` + B&W MM-1 USB DAC + VLC 3.7.1 + ABBA 48 kHz MP3s + Organic Maps):**

  | Metric | Cuttlefish `neurawin_fenrir` (SwiftShader) | Cuttlefish `neurawin_fenrir` (V3D Vulkan Gfxstream) | **Bare-Metal `neurawin_garmr` (Native RPi 5)** |
  |---|---:|---:|---:|
  | **Android / Kernel** | AOSP 17 (`virtio`) | AOSP 17 (`virtio`) | **AOSP 17 (`6.18.62-v8-16k` native)** |
  | **GPU Renderer** | CPU SwiftShader | Broadcom `V3D 7.1.10.2` (Vulkan 1.3 via Gfxstream) | **Native Broadcom `V3D 7.1.10.2` (GLES 3.1 Mesa 26.3.1)** |
  | **Display Refresh & Density** | `30 Hz` (`160 dpi`, WebRTC) | `30 Hz` (`160 dpi`, WebRTC) | **`60.01 Hz` native KMS/DRM** (`130 dpi` override) |
  | **Total Pi 5 CPU (ABBA playing)** | `~320% / 400%` | `~350–380% / 400%` (`crosvm` + `webRTC` + `chromium`) | **`~8% / 400%`** (VLC `3.8%` + `audioserver` `3.8%` — ~98% idle!) |
  | **Free RAM (16 GB total)** | `~8.5 GB` | `~8.5 GB` | **`12.3 GB` free** (`3.86 GB` used) |
  | **Audio Pipeline** | `virtio-snd` → `webRTC` (Opus) → Chromium → PipeWire → MM-1 | Same WebRTC Opus path | **Direct `AudioFlinger` (`FastMixer`, 240-frame = 5 ms) → ALSA USB (`AUDIO_DEVICE_OUT_USB_HEADSET`) → B&W MM-1 (uncompressed 48 kHz PCM)** |
  | **HAL Write Jitter (`std`)** | `13.15 ms` | `9.43–10.30 ms` | **`0.007 ms` (`7 µs` — ~1,350× lower!)** |
  | **FastMixer Timestamp Jitter (`std`)** | N/A | N/A | **`0.004 ms` (`4 µs`)** |
  | **Threadloop Latency (`std` / max)** | `13.25 ms` / `139 ms` | `8.53–9.64 ms` / `210 ms` | **`0.31 ms` / `107 ms`** (30× tighter `std`) |
  | **Audio Stream Stability** | Repeated `VRTIO_SND` STOP/START resets | Repeated `VRTIO_SND` STOP/START resets | **`writeErrors=0`, `Normal mixer` underruns `0`, clean uncompressed PCM** |

- **Bare-Metal AOSP 17 Finding (`CarSettings` Sound Menu Crash):**
  - Tapping **Settings → Sound** on `neurawin_garmr` throws `java.lang.IllegalStateException: Non legacy routing is required` in `com.android.car.settings.sound.audiorouting.AudioRouteController.getActiveDeviceName` (`CarAudioManager.getOutputDeviceForUsage`).
  - **Root cause:** `aosp_rpi5_car` runs `CarAudioService` in legacy routing mode (`audioUseDynamicRouting=false`, which allows standard Android `AudioPolicyManager` to auto-route straight to the B&W MM-1 USB DAC as `AUDIO_DEVICE_OUT_USB_HEADSET`), whereas AOSP 17's `CarSettings` `AudioRouteController` assumes dynamic car audio routing is enabled.
  - **Planned Gerrit fix (`device/neurawin/garmr/`):** Either configure `audioUseDynamicRouting=true` with a `car_audio_configuration.xml` covering HDMI + USB audio, or overlay-hide `AudioRouteController` in `CarSettings` when running legacy routing.


---

## 9. Live Turn-by-Turn GPS Driving Loop Simulator (`sim_drive_lund.py`)

For bench demos and photos, `~/neuRaWin/RPI5-images/sim_drive_lund.py` drives a continuous 8.7 km real road-snapped loop through Lund, Sweden (**Ideon → Tornavägen → Lund C → Norra Ringen → Ideon**) at 2 Hz with real **bearing (heading)** and **speed**, so Organic Maps displays the 3D directional navigation arrow, live speedometer, speed-limit sign, and turn-by-turn maneuver banners.

### Companion files (all in `~/neuRaWin/RPI5-images/`)
- `sim_drive_lund.py` — executable Python runner (pauses `persist.vendor.neurawin.mock_location=off` while running and restores `55.6428,13.2063` on `Ctrl-C`).
- `lund_route.json` — OSRM road-snapped 8,696 m Lund driving loop (484 vertices).
- `mock_gps_injector.jar` (source: `MockGpsInjector.java`) — 2.3 KB DEX helper pushed to `/data/local/tmp/` and executed via `app_process` so `Location` fixes include `bearing` and `speed` (which `cmd location providers set-test-provider-location` omits).

### Usage
```bash
# Bare-metal neurawin_garmr (default 192.168.1.106:5555 @ 50 km/h)
~/neuRaWin/RPI5-images/sim_drive_lund.py

# Custom speed (e.g. 38 km/h to stay under 40 km/h city limits)
~/neuRaWin/RPI5-images/sim_drive_lund.py --speed-kmh 38

# Target Cuttlefish neurawin_fenrir instead (via ADB port forward)
~/neuRaWin/RPI5-images/sim_drive_lund.py --target 127.0.0.1:6520
```


---

## 10. Post-Reboot White Map Card Fix (`hdmi_resync.sh` Boot Flap)

### Root Cause
On bare-metal `neurawin_garmr`, `/vendor/etc/init/hdmi_resync.rc` triggered `/vendor/bin/hdmi_resync.sh` **twice**:
1. On `init.svc.bootanim=running` (which properly locked `HDMI-A-1` to `1920×720@60 Hz`).
2. Again on `sys.boot_completed=1`, unconditionally writing `off` → `sleep 2` → `detect` to `/sys/class/drm/card*-HDMI-A-1/status`.

That second toggle yanked HDMI offline right as `CarLauncher` started, triggering a `1920×720 → 1024×768 → 1920×720` `DisplayChange` while Organic Maps' `DownloadResourcesActivity` splash was opening inside `ControlledRemoteCarTaskView`. `WindowManager` forced `Task{app.organicmaps}` to `hidden=true, TO_BACK` mid-splash and froze it—leaving the map card blank white after every reboot.

### Fix Applied (and to Upstream to `vendor/neurawin/extensions` in Gerrit)
- Updated `/vendor/bin/hdmi_resync.sh` so when `sys.boot_completed=1`, it checks `/sys/class/drm/card*-HDMI-A-1/status` and `enabled` first and **exits 0 without toggling** whenever HDMI is already `connected` + `enabled` (preserving fallback recovery only if HDMI powered on late).
- Also added `appops set --uid 0 android:mock_location allow` and `--supportsAltitude --supportsSpeed --supportsBearing` to `/vendor/bin/mock_gps.sh`.
- **Verified across live `adb reboot`:** Zero `1024×768` display flaps, `app.organicmaps/.MwmActivity` comes up `visible=true` automatically inside the Home Map Card with full Lund map rendered.
