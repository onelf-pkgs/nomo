#!/bin/sh
# Tests the Nomo package build.sh wrote. Runs in the same container,
# right after it.
#
# Usage: test.sh
set -eu
cd "$(dirname "$0")"

arch=$(uname -m)

xbps-install -Syu xbps > /dev/null
xbps-install -Syu > /dev/null
xbps-install -y file xorg-server-xvfb xwininfo > /dev/null

packed=dist/nomo-$arch.onelf
onelf verify "$packed"

paths=$(onelf list "$packed" | awk '{print $NF}')
for path in bin/nomo lib/libxcb.so.1 lib/libxkbcommon-x11.so.0 \
    lib/libwayland-client.so.0 lib/libvulkan_lvp.so \
    share/vulkan-lvp/lvp_icd.json share/X11/xkb/rules/evdev \
    share/fonts/DejaVuSans.ttf licenses/copyright \
    .onelf/desktop/nomo.desktop .onelf/icons/default.png; do
    echo "$paths" | grep -qxF "$path" || {
        echo "the package is missing $path" >&2
        exit 1
    }
done

extract=$(mktemp -d)
trap 'rm -rf "$extract"' EXIT

onelf desktop "$packed" | grep -q '^Exec=nomo %F$'
onelf icon "$packed" -o "$extract/icon.png"
file "$extract/icon.png" | grep -q 'PNG image data'

# The launch fetches the GL build on a host without a Vulkan loader
# only when a packaged library names it.
onelf extract "$packed" -o "$extract" --file lib/libvulkan_lvp.so
patchelf --print-needed "$extract/lib/libvulkan_lvp.so" | grep -qx libvulkan.so.1 || {
    echo "libvulkan_lvp.so does not name the Vulkan loader" >&2
    exit 1
}

# Nomo opens a document and is still running a few seconds later.
export HOME="$extract/home" DISPLAY=:9 NOMO_DATA_DIR="$extract/data"
mkdir -p "$HOME"
echo '# Test' > "$extract/test.md"
Xvfb :9 -screen 0 1280x1024x24 > /dev/null 2>&1 &
xvfb=$!
sleep 2
"$packed" "$extract/test.md" > "$extract/log" 2>&1 &
nomo=$!
trap 'kill $nomo $xvfb 2> /dev/null || true; rm -rf "$extract"' EXIT
tries=0
until xwininfo -root -tree | grep -q com.nomo.desktop; do
    tries=$((tries + 1))
    if [ "$tries" -ge 60 ] || ! kill -0 "$nomo" 2> /dev/null; then
        cat "$extract/log" >&2
        exit 1
    fi
    sleep 1
done
sleep 5
kill -0 "$nomo" || {
    cat "$extract/log" >&2
    exit 1
}

echo "nomo-$arch: verify, contents, desktop entry and window ok"
