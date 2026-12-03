#!/vendor/bin/sh
# Persistent static Mock GPS feeder for AAOS 17 (bare-metal neurawin_garmr / Cuttlefish neurawin_fenrir).
# Change location live: setprop persist.vendor.neurawin.mock_location "55.7047,13.1910"
# Pause (e.g. while sim_drive_lund.py runs): setprop persist.vendor.neurawin.mock_location off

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
    LOC=$(getprop persist.vendor.neurawin.mock_location)
    [ -z "$LOC" ] && LOC="55.6428,13.2063"
    if [ "$LOC" != "off" ]; then
        cmd location providers set-test-provider-location gps --location "$LOC" --accuracy 5 2>/dev/null || true
        cmd location providers set-test-provider-location fused --location "$LOC" --accuracy 5 2>/dev/null || true
    fi
    sleep 5
done
