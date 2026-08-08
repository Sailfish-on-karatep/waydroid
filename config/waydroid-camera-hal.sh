#!/bin/sh
# Stage the host's camera HAL where Waydroid's container can find it.
#
# The container has no camera HAL of its own. The device's real one belongs to
# the host and is visible inside the container only through the /vendor_extra
# mount that Waydroid sets up for HALIUM vendors -- but hw_get_module() builds
# absolute paths under /vendor/lib/hw, so the container never looks there and
# android.hardware.camera.provider@2.4-service fails every start with
#
#   CamPrvdr@2.4-legacy: Could not load camera HAL module: -2
#
# respawning every five seconds and flooding logcat badly enough to roll the
# whole ring buffer in minutes.
#
# hw_get_module only tries names derived from properties, and inside the
# container the only one that resolves is ro.board.platform, which Waydroid sets
# to "waydroid" -- so the name it searches for is camera.waydroid.so. On the host
# the same property carries the device's real platform. Copying host to
# container across that rename is all that is needed; it is device-agnostic,
# which is why this lives here rather than in any one device's droid-config.
#
# It must be a real file: a symlink out to /vendor_extra reads fine but is
# rejected, and the overlay is rebuilt by waydroid init, so this runs on every
# container start rather than shipping a static file.
set -e

OVERLAY=/var/lib/waydroid/overlay/vendor/lib/hw
OVERLAY_RW=/var/lib/waydroid/overlay_rw/vendor/lib/hw
TARGET=camera.waydroid.so

platform=$(getprop ro.board.platform 2>/dev/null || true)
[ -n "$platform" ] || platform=$(getprop ro.hardware 2>/dev/null || true)
if [ -z "$platform" ]; then
    echo "waydroid-camera-hal: no ro.board.platform/ro.hardware; nothing to do"
    exit 0
fi

# The camera HAL is 32-bit on many Halium 11 devices even where the rest is
# 64-bit, so take whichever the host actually ships and keep the bitness.
for libdir in lib lib64; do
    src="/vendor/$libdir/hw/camera.$platform.so"
    [ -f "$src" ] || continue
    dest_dir=$OVERLAY
    [ "$libdir" = lib64 ] && dest_dir=/var/lib/waydroid/overlay/vendor/lib64/hw
    rw_dir=$OVERLAY_RW
    [ "$libdir" = lib64 ] && rw_dir=/var/lib/waydroid/overlay_rw/vendor/lib64/hw

    mkdir -p "$dest_dir"
    # Clear the merged copy first: on kernels without multi-lower overlayfs the
    # lower layers are folded into overlay_rw at session start, and that merge
    # skips files that already exist there, so a stale copy would shadow this
    # one forever.
    rm -f "$rw_dir/$TARGET"
    if ! cmp -s "$src" "$dest_dir/$TARGET" 2>/dev/null; then
        cp "$src" "$dest_dir/$TARGET"
        chmod 644 "$dest_dir/$TARGET"
        echo "waydroid-camera-hal: staged $src -> $dest_dir/$TARGET"
    else
        echo "waydroid-camera-hal: $dest_dir/$TARGET already current"
    fi
    staged=1
done

[ -n "$staged" ] || echo "waydroid-camera-hal: no camera.$platform.so on this host"
exit 0
