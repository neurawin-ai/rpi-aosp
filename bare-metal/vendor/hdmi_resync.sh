#!/vendor/bin/sh
# Smart HDMI hotplug resync for Waveshare 12.3" (1920x720) on bare-metal AOSP 17 (RPi 5).
#
# Runs on init.svc.bootanim=running to ensure EDID/DRM locks 1920x720@60 Hz.
# On sys.boot_completed=1, it verifies whether HDMI-A-1 is ALREADY connected+enabled
# and exits immediately if so—preventing a 1920x720 -> 1024x768 -> 1920x720 display
# flap while CarLauncher starts its embedded Organic Maps TaskView (which otherwise
# hides the TaskView mid-splash and leaves the Home Map Card blank white).

BOOT_DONE=$(getprop sys.boot_completed)
if [ "$BOOT_DONE" = "1" ]; then
    NEED_RESYNC=0
    for p in /sys/class/drm/card*-HDMI-A-1/status; do
        [ -e "$p" ] || continue
        dir=$(dirname "$p")
        st=$(cat "$p" 2>/dev/null)
        en=$(cat "$dir/enabled" 2>/dev/null)
        if [ "$st" != "connected" ] || [ "$en" != "enabled" ]; then
            NEED_RESYNC=1
        fi
    done
    [ "$NEED_RESYNC" = "0" ] && exit 0
fi

sleep 1
for p in /sys/class/drm/card*-HDMI-A-1/status; do
    [ -e "$p" ] || continue
    echo off > "$p"
    sleep 2
    echo detect > "$p"
done
