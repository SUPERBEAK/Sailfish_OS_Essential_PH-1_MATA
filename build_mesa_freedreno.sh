#!/usr/bin/env bash
set -euo pipefail

# Cross-compile Mesa 24.1.3 with Adreno 540 (freedreno) + softpipe for Sailfish OS 5.1.0.11 aarch64
# Matches Sailfish 5.1.0.11's exact mesa-llvmpipe-24.1.3 ABI (non-glvnd, lib64, wayland+drm/gbm).

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
MESA_SRC="$SCRIPT_DIR/src/mesa/mesa-24.1.3"
SYSROOT="/tmp/sfos-mesa-sysroot"
BUILD_DIR="/tmp/sfos-mesa-build"
STAGE_DIR="$SCRIPT_DIR/out/mesa-freedreno-stage"
REPO_BASE="https://releases.jolla.com/releases/5.1.0.11/jolla/aarch64"

echo "=== [1/4] Preparing Sailfish OS 5.1.0.11 aarch64 devel sysroot ==="
mkdir -p "$SYSROOT" /tmp/sfos-mesa-rpms

# Fetch repodata primary.xml.gz once to resolve exact RPM paths
if [ ! -f /tmp/sfos-mesa-rpms/primary.xml ]; then
    REPOMD=$(curl -fsSL "$REPO_BASE/repodata/repomd.xml")
    PRIMARY_HREF=$(echo "$REPOMD" | grep -oE 'href="repodata/[^"]*primary\.xml\.gz"' | head -n 1 | cut -d'"' -f2)
    curl -fsSL "$REPO_BASE/$PRIMARY_HREF" | gunzip -c > /tmp/sfos-mesa-rpms/primary.xml
fi

fetch_rpm() {
    local pkg="$1"
    local href
    href=$(python3 -c "
import xml.etree.ElementTree as ET, sys
ns = {'c': 'http://linux.duke.edu/metadata/common'}
root = ET.parse('/tmp/sfos-mesa-rpms/primary.xml').getroot()
for p in root.findall('c:package', ns):
    if p.find('c:name', ns).text == sys.argv[1]:
        print(p.find('c:location', ns).attrib['href'])
        break
" "$pkg")
    if [ -z "$href" ]; then
        echo "WARN: package $pkg not found in primary.xml" >&2
        return 1
    fi
    local fn="/tmp/sfos-mesa-rpms/$(basename "$href")"
    if [ ! -f "$fn" ]; then
        echo "  Downloading $(basename "$href")..."
        curl -fsSL "$REPO_BASE/$href" -o "$fn"
    fi
    (cd "$SYSROOT" && rpm2cpio "$fn" | cpio -idmu --quiet 2>/dev/null || true)
}

for pkg in \
    libdrm libdrm-devel \
    wayland wayland-devel wayland-egl wayland-egl-devel \
    expat expat-devel \
    zlib zlib-devel \
    libzstd libzstd-devel \
    libffi libffi-devel; do
    fetch_rpm "$pkg"
done

# Fix absolute paths in .pc files to point into $SYSROOT, but keep wayland-scanner native x86_64
find "$SYSROOT" -name '*.pc' 2>/dev/null | while read -r pc; do
    sed -i "s|^prefix=/usr|prefix=$SYSROOT/usr|g" "$pc"
done
if [ -f "$SYSROOT/usr/lib64/pkgconfig/wayland-scanner.pc" ]; then
    sed -i "s|^wayland_scanner=.*|wayland_scanner=/usr/bin/wayland-scanner|g" \
        "$SYSROOT/usr/lib64/pkgconfig/wayland-scanner.pc"
fi

echo "=== [2/4] Writing Meson cross-file for aarch64 ==="
cat > /tmp/sfos-aarch64.cross << EOF
[binaries]
c = 'aarch64-linux-gnu-gcc'
cpp = 'aarch64-linux-gnu-g++'
ar = 'aarch64-linux-gnu-ar'
strip = 'aarch64-linux-gnu-strip'
pkg-config = 'pkg-config'
wayland-scanner = '/usr/bin/wayland-scanner'

[built-in options]
c_args = ['-I$SYSROOT/usr/include', '-I$SYSROOT/usr/include/libdrm']
cpp_args = ['-I$SYSROOT/usr/include', '-I$SYSROOT/usr/include/libdrm']
c_link_args = ['-L$SYSROOT/usr/lib64', '-Wl,-rpath-link,$SYSROOT/usr/lib64']
cpp_link_args = ['-L$SYSROOT/usr/lib64', '-Wl,-rpath-link,$SYSROOT/usr/lib64', '-static-libstdc++', '-static-libgcc']

[host_machine]
system = 'linux'
cpu_family = 'aarch64'
cpu = 'armv8-a'
endian = 'little'

[properties]
pkg_config_libdir = '$SYSROOT/usr/lib64/pkgconfig:$SYSROOT/usr/share/pkgconfig:/usr/share/pkgconfig'
EOF

echo "=== [3/4] Configuring & building Mesa 24.1.3 (freedreno + softpipe) ==="
rm -rf "$BUILD_DIR" "$STAGE_DIR"
PKG_CONFIG_LIBDIR="$SYSROOT/usr/lib64/pkgconfig:$SYSROOT/usr/share/pkgconfig:/usr/share/pkgconfig" \
meson setup "$BUILD_DIR" "$MESA_SRC" \
    --cross-file /tmp/sfos-aarch64.cross \
    --prefix=/usr \
    --libdir=lib64 \
    --buildtype=release \
    -Dc_std=gnu11 \
    -Dplatforms=wayland \
    -Dgallium-drivers=freedreno,swrast \
    -Dfreedreno-kmds=msm \
    -Dvulkan-drivers= \
    -Dglx=disabled \
    -Dopengl=false \
    -Dgles1=disabled \
    -Dgles2=enabled \
    -Degl=enabled \
    -Dgbm=enabled \
    -Dglvnd=false \
    -Dllvm=disabled \
    -Dshared-glapi=enabled \
    -Dgallium-vdpau=disabled \
    -Dgallium-va=disabled \
    -Dgallium-xa=disabled \
    -Dgallium-nine=false \
    -Dgallium-opencl=disabled \
    -Dvideo-codecs= \
    -Dlibunwind=disabled \
    -Dlmsensors=disabled \
    -Dzstd=enabled \
    -Dvalgrind=disabled \
    -Dbuild-tests=false

ninja -C "$BUILD_DIR" -j"$(nproc)"

echo "=== [4/4] Staging Mesa freedreno output ==="
DESTDIR="$STAGE_DIR" ninja -C "$BUILD_DIR" install >/dev/null
ls -lh "$STAGE_DIR/usr/lib64/" "$STAGE_DIR/usr/lib64/dri/"
echo "=== DONE: Mesa 24.1.3 freedreno ready in $STAGE_DIR ==="
