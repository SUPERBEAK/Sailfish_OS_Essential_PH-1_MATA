#!/usr/bin/env bash
set -euo pipefail

# Cross-compile mata-camera (native Sailfish OS Silica camera app with
# separate-process Adreno 540 GPU SoftISP libcamera pipeline) for aarch64.

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SRC="$SCRIPT_DIR/mata-camera"
SYS="/tmp/sfos-cam-sysroot"
CACHE="/tmp/sfos-cam-rpms"
BUILD="/tmp/sfos-cam-build"
OUT="$SCRIPT_DIR/out/mata-camera"
REPO_BASE="https://releases.jolla.com/releases/5.1.0.11/jolla/aarch64"

mkdir -p "$SYS" "$CACHE" "$BUILD" "$OUT"

if [ ! -f "$CACHE/primary.xml" ]; then
    echo "=== [1/4] Fetching Jolla 5.1.0.11 aarch64 repodata ==="
    REPOMD=$(curl -fsSL "$REPO_BASE/repodata/repomd.xml")
    PRIMARY_HREF=$(echo "$REPOMD" | python3 -c "
import xml.etree.ElementTree as ET, sys
ns = {'r': 'http://linux.duke.edu/metadata/repo'}
root = ET.fromstring(sys.stdin.read())
for d in root.findall('r:data', ns):
    if d.attrib.get('type') == 'primary':
        print(d.find('r:location', ns).attrib['href']); break
")
    curl -fsSL "$REPO_BASE/$PRIMARY_HREF" | gunzip > "$CACHE/primary.xml"
fi

echo "=== [2/4] Populating Sailfish 5.1.0.11 Qt5 + SailfishApp sysroot ==="
for pkg in \
    libsailfishapp libsailfishapp-devel \
    qt5-qtcore qt5-qtcore-devel \
    qt5-qtgui qt5-qtgui-devel \
    qt5-qtnetwork qt5-qtnetwork-devel \
    qt5-qtdeclarative qt5-qtdeclarative-devel \
    qt5-qtdeclarative-qtquick qt5-qtdeclarative-qtquick-devel \
    qt5-qmake qt5-tools \
    glibc libstdc++ libgcc zlib glib2 pcre2 libffi libicu \
    mesa-llvmpipe-libGLESv2-devel; do
    href=$(python3 -c "
import xml.etree.ElementTree as ET, sys
ns = {'c': 'http://linux.duke.edu/metadata/common'}
root = ET.parse('$CACHE/primary.xml').getroot()
for p in root.findall('c:package', ns):
    if p.find('c:arch', ns).text == 'src': continue
    if p.find('c:name', ns).text == sys.argv[1]:
        print(p.find('c:location', ns).attrib['href']); break
" "$pkg")
    [ -z "$href" ] && continue
    fn="$CACHE/$(basename "$href")"
    [ -f "$fn" ] || curl -fsSL "$REPO_BASE/$href" -o "$fn"
    (cd "$SYS" && rpm2cpio "$fn" | cpio -idmu --quiet 2>/dev/null || true)
done

echo "=== [3/4] Running Sailfish Qt 5.6.3 moc ==="
MOC=$(find "$SYS" -path '*/qt5/bin/moc' 2>/dev/null | head -n 1)
if [ -z "$MOC" ]; then
    echo "ERROR: moc not found in $SYS" >&2
    exit 1
fi

# Run aarch64 moc using qemu-aarch64 with our Sailfish sysroot as -L
if command -v qemu-aarch64 >/dev/null 2>&1; then
    QEMU_LD_PREFIX="$SYS" qemu-aarch64 "$MOC" \
        -I"$SYS/usr/include/qt5" -I"$SYS/usr/include/qt5/QtCore" -I"$SYS/usr/include/qt5/QtGui" \
        -I"$SYS/usr/include/qt5/QtQuick" -I"$SYS/usr/include/qt5/QtQml" \
        "$SRC/viewfinder.h" -o "$BUILD/moc_viewfinder.cpp"
else
    "$MOC" \
        -I"$SYS/usr/include/qt5" -I"$SYS/usr/include/qt5/QtCore" -I"$SYS/usr/include/qt5/QtGui" \
        -I"$SYS/usr/include/qt5/QtQuick" -I"$SYS/usr/include/qt5/QtQml" \
        "$SRC/viewfinder.h" -o "$BUILD/moc_viewfinder.cpp"
fi

echo "=== [4/4] Cross-compiling mata-camera ==="
aarch64-linux-gnu-g++ -std=gnu++11 -O2 -fPIC -pthread \
    -I"$SRC" \
    -I"$SYS/usr/include" \
    -I"$SYS/usr/include/sailfishapp" \
    -I"$SYS/usr/include/qt5" \
    -I"$SYS/usr/include/qt5/QtCore" \
    -I"$SYS/usr/include/qt5/QtGui" \
    -I"$SYS/usr/include/qt5/QtQml" \
    -I"$SYS/usr/include/qt5/QtQuick" \
    -I"$SYS/usr/include/qt5/QtNetwork" \
    "$SRC/main.cpp" "$SRC/viewfinder.cpp" "$BUILD/moc_viewfinder.cpp" \
    -L"$SYS/usr/lib64" -L"$SYS/lib64" \
    -Wl,-rpath-link,"$SYS/usr/lib64:$SYS/lib64" \
    -Wl,--allow-shlib-undefined \
    -lsailfishapp -lQt5Quick -lQt5Qml -lQt5Gui -lQt5Network -lQt5Core \
    -o "$OUT/mata-camera"

aarch64-linux-gnu-strip "$OUT/mata-camera"
ls -lh "$OUT/mata-camera"
readelf --dyn-syms -W "$OUT/mata-camera" | grep -E "GLIBC_2\.4[2-9]|GLIBCXX_3\.4\.3[3-9]" || echo "CLEAN <= GLIBC_2.41!"
