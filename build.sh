#!/bin/sh
# Builds Nomo into dist/:
#
#   nomo-x86_64.onelf
#
# Nothing is compiled: upstream's DEB carries the binary, the icon and
# the license texts, and the container supplies the XCB/XKB libraries
# the binary links. The bundle updates itself from the latest release,
# accepting only updates signed with update.pub when the repository has
# one, and unsigned ones until then.
#
# Usage: build.sh
#
# Runs as root in a Void Linux (glibc) container with this directory as
# the working directory and onelf on PATH.
set -eu
cd "$(dirname "$0")"

arch=$(uname -m)
[ "$arch" = x86_64 ] || {
    echo "upstream publishes Linux builds only for x86_64, not $arch" >&2
    exit 1
}

# toml <table> <key>: the string value of <key> in [<table>] of
# package.toml.
toml() {
    awk -v table="[$1]" -v key="$2" '
        /^\[/ { in_table = ($0 == table); next }
        in_table && $1 == key && $2 == "=" { gsub(/"/, "", $3); print $3; exit }
    ' package.toml
}

# fetch <table> <file>: downloads the source of [<table>] to <file>
# unless it is there already, and checks it against its SHA-256.
fetch() {
    if [ ! -f "$2" ]; then
        mkdir -p "$(dirname "$2")"
        curl -fL --retry 3 -o "$2.part" \
            "$(toml "$1" url | sed "s/{version}/$(toml "$1" version)/g")"
        mv "$2.part" "$2"
    fi
    echo "$(toml "$1" sha256)  $2" | sha256sum -c - > /dev/null
}

version=$(toml sources.nomo version)
gl_version=$(toml gl-build version)
gl_url=$(toml gl-build url | sed "s/{version}/$gl_version/; s/{arch}/$arch/")
gl_blake3=$(toml gl-build.blake3 "$arch")
if [ -z "$gl_blake3" ]; then
    echo "the GL build for $arch is not pinned yet; fill [gl-build.blake3] from mesa v$gl_version" >&2
    exit 1
fi

# The runtime installs only a strictly newer revision, so a client is
# never rolled back: 0.8.3 release 1 is 8003001. awk reads zero-padded
# parts as decimal.
release=$(sed -n 's/^release = //p' package.toml)
revision=$(echo "$version.$release" | awk -F. '
    NF != 4 { exit 1 }
    { for (i = 2; i <= 4; i++) if ($i >= 1000) exit 1 }
    { printf "%.0f", $1 * 1e9 + $2 * 1e6 + $3 * 1e3 + $4 }
') || {
    echo "version $version release $release does not fit an update revision" >&2
    exit 1
}
if [ -f update.pub ]; then
    trust="key = \"$PWD/update.pub\""
else
    trust="unsigned = true"
fi

xbps-install -Syu xbps > /dev/null
xbps-install -Syu > /dev/null
xbps-install -y curl binutils tar zstd patchelf xkeyboard-config \
    libxcb libxkbcommon libxkbcommon-x11 wayland dejavu-fonts-ttf > /dev/null

deb=build/src/nomo-$version.deb
lvp=build/src/lvp-$arch-$(toml "sources.lvp-$arch" version).tar.zst
fetch sources.nomo "$deb"
fetch "sources.lvp-$arch" "$lvp"

work=$PWD/build/work
tree=$work/nomo
rm -rf "$work"
mkdir -p "$work/deb" "$work/lvp" "$tree/bin" "$tree/lib" "$tree/share/X11" \
    "$tree/share/vulkan-lvp" "$tree/.onelf/desktop" "$tree/.onelf/icons"

ar p "$deb" data.tar.zst | tar --zstd -xf - -C "$work/deb"
usr=$work/deb/usr
cp "$usr/bin/nomo" "$tree/bin/nomo"
cp -r "$usr/share/doc/nomo" "$tree/licenses"
cp desktop/nomo.desktop "$tree/.onelf/desktop/nomo.desktop"
cp "$usr/share/icons/hicolor/256x256/apps/nomo.png" "$tree/.onelf/icons/default.png"

# libxkbcommon compiles keymaps from X11 xkb data, which a minimal host
# may lack; the bundle carries it under both names current releases
# look up.
xkb_src=/usr/share/X11/xkb
[ -e "$xkb_src" ] || xkb_src=/usr/share/xkeyboard-config-2
cp -rL "$xkb_src" "$tree/share/X11/xkb"
cp -rL "$xkb_src" "$tree/share/xkeyboard-config-2"

# Nomo exits at startup when it finds no font at all. onelf adds
# share/fonts to the host's fonts at launch.
mkdir -p "$tree/share/fonts"
for font in DejaVuSans DejaVuSans-Bold DejaVuSansMono; do
    cp "/usr/share/fonts/TTF/$font.ttf" "$tree/share/fonts/"
done
cp /usr/share/licenses/dejavu-fonts-ttf/LICENSE "$tree/licenses/LICENSE-DejaVu"

# lavapipe's ICD manifest goes outside share/vulkan/icd.d on purpose:
# there onelf-rt would treat it as a packaged driver and reorder the
# host's ICDs, while [env] names it through VK_ADD_DRIVER_FILES, which
# the loader appends last.
tar --zstd -xf "$lvp" -C "$work/lvp"
cp -a "$work/lvp/lib/." "$tree/lib/"
cp "$work/lvp/share/vulkan/icd.d/lvp_icd.json" "$tree/share/vulkan-lvp/"
# Nomo opens the GL and Vulkan loaders by name, which the launch cannot
# see, so the driver names the Vulkan loader and the pinned GL build is
# fetched on hosts without one.
patchelf --add-needed libvulkan.so.1 "$tree/lib/libvulkan_lvp.so"

# The recipe is checked in beside this script; its placeholders expand
# from this environment when onelf loads it. The update section names
# this architecture's asset, so it is added here.
export NOMO_VERSION=$version
export GL_URL=$gl_url
export GL_BLAKE3=$gl_blake3
cp onelf.toml "$tree/onelf.toml"
cat >> "$tree/onelf.toml" <<TOML

[update]
url = "https://github.com/onelf-pkgs/nomo/releases/latest/download/nomo-$arch.onelf"
revision = $revision
$trust
TOML

mkdir -p dist
onelf build "$tree" -o "dist/nomo-$arch.onelf"

ls -l dist
