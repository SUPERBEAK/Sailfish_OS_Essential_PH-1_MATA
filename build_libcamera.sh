#!/usr/bin/env bash
set -euo pipefail

# Cross-compile libcamera (simple pipeline + SoftISP + GStreamer libcamerasrc + cam CLI)
# for Sailfish OS 5.1.0.11 (Pispala) aarch64.

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
LIBCAM_SRC="$SCRIPT_DIR/src/libcamera"
SYSROOT="/tmp/sfos-libcam-sysroot"
BUILD_DIR="/tmp/sfos-libcam-build"
STAGE_DIR="$SCRIPT_DIR/out/libcamera-stage"
REPO_BASE="https://releases.jolla.com/releases/5.1.0.11/jolla/aarch64"

echo "=== [1/4] Preparing Sailfish OS 5.1.0.11 aarch64 libcamera devel sysroot ==="
mkdir -p "$SYSROOT" /tmp/sfos-mesa-rpms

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
        echo "  (optional/skip: $pkg not found)" >&2
        return 0
    fi
    local fn="/tmp/sfos-mesa-rpms/$(basename "$href")"
    if [ ! -f "$fn" ]; then
        echo "  Downloading $(basename "$href")..."
        curl -fsSL "$REPO_BASE/$href" -o "$fn"
    fi
    (cd "$SYSROOT" && rpm2cpio "$fn" | cpio -idmu --quiet 2>/dev/null || true)
}

for pkg in \
    gstreamer1.0 gstreamer1.0-devel \
    gstreamer1.0-plugins-base gstreamer1.0-plugins-base-devel \
    glib2 glib2-devel \
    libyaml libyaml-devel \
    openssl openssl-devel \
    elfutils-libs elfutils-devel elfutils-libelf elfutils-libelf-devel \
    xz-devel bzip2-devel libzstd libzstd-devel \
    orc orc-devel \
    libdrm libdrm-devel \
    gnutls gnutls-devel \
    systemd systemd-devel systemd-libs \
    libffi libffi-devel \
    pcre2 pcre2-devel \
    zlib zlib-devel \
    libmount libcap libgcrypt xz-libs; do
    fetch_rpm "$pkg"
done

# Use Sailfish's libm.so.6 so no GLIBC_2.42+ math symbols leak in
if [ -f /tmp/sfos-mesa-sysroot/usr/lib64/libm.so ]; then
    mkdir -p "$SYSROOT/usr/lib64"
    cp -f /tmp/sfos-mesa-sysroot/usr/lib64/libm.so "$SYSROOT/usr/lib64/libm.so"
fi

# Rewrite .pc prefixes into $SYSROOT
find "$SYSROOT" -name '*.pc' 2>/dev/null | while read -r pc; do
    sed -i "s|^prefix=/usr|prefix=$SYSROOT/usr|g" "$pc"
done

echo "=== [2/4] Writing Meson cross-file for aarch64 ==="
cat > /tmp/sfos-libcam-aarch64.cross << EOF
[binaries]
c = 'aarch64-linux-gnu-gcc'
cpp = 'aarch64-linux-gnu-g++'
ar = 'aarch64-linux-gnu-ar'
strip = 'aarch64-linux-gnu-strip'
pkg-config = 'pkg-config'

[built-in options]
c_args = ['-I$SYSROOT/usr/include', '-I$SYSROOT/usr/include/glib-2.0', '-I$SYSROOT/usr/lib64/glib-2.0/include']
cpp_args = ['-I$SYSROOT/usr/include', '-I$SYSROOT/usr/include/glib-2.0', '-I$SYSROOT/usr/lib64/glib-2.0/include']
c_link_args = ['-L$SYSROOT/usr/lib64', '-L$SYSROOT/lib64', '-Wl,-rpath-link,$SYSROOT/usr/lib64:$SYSROOT/lib64', '-Wl,--allow-shlib-undefined']
cpp_link_args = ['-L$SYSROOT/usr/lib64', '-L$SYSROOT/lib64', '-Wl,-rpath-link,$SYSROOT/usr/lib64:$SYSROOT/lib64', '-Wl,--allow-shlib-undefined', '-static-libstdc++', '-static-libgcc']

[host_machine]
system = 'linux'
cpu_family = 'aarch64'
cpu = 'armv8-a'
endian = 'little'

[properties]
pkg_config_libdir = '$SYSROOT/usr/lib64/pkgconfig:$SYSROOT/usr/share/pkgconfig'
EOF

echo "=== [3/4] Configuring & building libcamera (simple + SoftISP + GStreamer) ==="
rm -rf "$BUILD_DIR" "$STAGE_DIR"
PKG_CONFIG_LIBDIR="$SYSROOT/usr/lib64/pkgconfig:$SYSROOT/usr/share/pkgconfig" \
meson setup "$BUILD_DIR" "$LIBCAM_SRC" \
    --cross-file /tmp/sfos-libcam-aarch64.cross \
    --prefix=/usr \
    --libdir=lib64 \
    --buildtype=release \
    -Dwerror=false \
    -Dpipelines=simple \
    -Dipas=softisp \
    -Dgstreamer=enabled \
    -Dv4l2=enabled \
    -Dcam=disabled \
    -Dqcam=disabled \
    -Dlc-compliance=disabled \
    -Ddocumentation=disabled \
    -Dtest=false \
    -Dpycamera=disabled \
    -Dtracing=disabled

ninja -C "$BUILD_DIR" -j"$(nproc)"

echo "=== [4/4] Staging libcamera output & checking GLIBC symbols ==="
DESTDIR="$STAGE_DIR" ninja -C "$BUILD_DIR" install >/dev/null
ls -lh "$STAGE_DIR/usr/lib64/libcamera"*.so* "$STAGE_DIR/usr/lib64/gstreamer-1.0/"
for f in "$STAGE_DIR/usr/lib64/libcamera.so" "$STAGE_DIR/usr/lib64/gstreamer-1.0/libgstlibcamera.so"; do
    echo "Checking $(basename "$f"):"
    readelf --dyn-syms -W "$f" | grep -E "GLIBC_2\.4[2-9]" || echo "  CLEAN <= GLIBC_2.41!"
done
echo "=== DONE: libcamera ready in $STAGE_DIR ==="
