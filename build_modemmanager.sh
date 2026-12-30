#!/usr/bin/env bash
set -euo pipefail

# Cross-compile libqrtr-glib 1.2.2 + libqmi 1.36.0 + ModemManager 1.24.0 + libmata-qmi-uim-fix.so
# for Sailfish OS 5.1.0.11 (Pispala) aarch64.

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PH1_DIR="$(dirname "$SCRIPT_DIR")"
SRC="$SCRIPT_DIR/src"
SYSROOT="/tmp/sfos-mm-sysroot"
STAGE="/tmp/sfos-mm-stage"
CACHE="/tmp/sfos-mesa-rpms"
REPO_BASE="https://releases.jolla.com/releases/5.1.0.11/jolla/aarch64"

echo "=== [1/5] Preparing Sailfish OS 5.1.0.11 ModemManager sysroot ==="
rm -rf "$SYSROOT" "$STAGE"
mkdir -p "$SYSROOT" "$STAGE"

fetch_rpm() {
    local pkg="$1"
    local href
    href=$(python3 -c "
import xml.etree.ElementTree as ET, sys
ns = {'c': 'http://linux.duke.edu/metadata/common'}
root = ET.parse('/tmp/sfos-mesa-rpms/primary.xml').getroot()
for p in root.findall('c:package', ns):
    if p.find('c:arch', ns).text == 'src': continue
    if p.find('c:name', ns).text == sys.argv[1]:
        print(p.find('c:location', ns).attrib['href'])
        break
" "$pkg")
    if [ -z "$href" ]; then
        echo "  (skip: $pkg not found)" >&2
        return 0
    fi
    local fn="$CACHE/$(basename "$href")"
    [ -f "$fn" ] || curl -fsSL "$REPO_BASE/$href" -o "$fn"
    (cd "$SYSROOT" && rpm2cpio "$fn" | cpio -idmu --quiet 2>/dev/null || true)
}

for pkg in \
    glib2 glib2-devel \
    libgudev libgudev-devel \
    systemd systemd-libs systemd-devel \
    libffi libffi-devel \
    pcre2 pcre2-devel \
    zlib zlib-devel \
    libselinux libselinux-devel libsepol libsepol-devel \
    libmount libmount-devel libblkid-devel libcap libgcrypt xz-libs; do
    fetch_rpm "$pkg"
done

# Use Sailfish's libm.so.6 so no GLIBC_2.42+ math symbols leak in
if [ -f /tmp/sfos-mesa-sysroot/usr/lib64/libm.so ]; then
    cp -f /tmp/sfos-mesa-sysroot/usr/lib64/libm.so "$SYSROOT/usr/lib64/libm.so"
fi

fix_pcs() {
    find "$SYSROOT" -name '*.pc' 2>/dev/null | while read -r pc; do
        sed -i "s|^prefix=/usr|prefix=$SYSROOT/usr|g" "$pc"
        sed -i "s|^glib_mkenums=.*|glib_mkenums=/usr/bin/glib-mkenums|g" "$pc"
        sed -i "s|^glib_genmarshal=.*|glib_genmarshal=/usr/bin/glib-genmarshal|g" "$pc"
        sed -i "s|^gdbus_codegen=.*|gdbus_codegen=/usr/bin/gdbus-codegen|g" "$pc"
        sed -i "s|^glib_compile_schemas=.*|glib_compile_schemas=/usr/bin/glib-compile-schemas|g" "$pc"
        sed -i "s|^glib_compile_resources=.*|glib_compile_resources=/usr/bin/glib-compile-resources|g" "$pc"
    done
}
fix_pcs

cat > /tmp/sfos-mm-aarch64.cross << EOF
[binaries]
c = 'aarch64-linux-gnu-gcc'
cpp = 'aarch64-linux-gnu-g++'
ar = 'aarch64-linux-gnu-ar'
strip = 'aarch64-linux-gnu-strip'
pkg-config = 'pkg-config'
glib-mkenums = '/usr/bin/glib-mkenums'
glib-genmarshal = '/usr/bin/glib-genmarshal'
gdbus-codegen = '/usr/bin/gdbus-codegen'

[built-in options]
c_args = ['-std=gnu11', '-I$SYSROOT/usr/include', '-I$SYSROOT/usr/include/glib-2.0', '-I$SYSROOT/usr/lib64/glib-2.0/include']
c_link_args = ['-L$SYSROOT/usr/lib64', '-L$SYSROOT/lib64', '-Wl,-rpath-link,$SYSROOT/usr/lib64:$SYSROOT/lib64', '-Wl,--allow-shlib-undefined']

[host_machine]
system = 'linux'
cpu_family = 'aarch64'
cpu = 'armv8-a'
endian = 'little'

[properties]
pkg_config_libdir = '$SYSROOT/usr/lib64/pkgconfig:$SYSROOT/usr/share/pkgconfig'
EOF

export PKG_CONFIG_LIBDIR="$SYSROOT/usr/lib64/pkgconfig:$SYSROOT/usr/share/pkgconfig"

echo "=== [2/5] Building libqrtr-glib 1.2.2 ==="
rm -rf /tmp/sfos-b-qrtr
meson setup /tmp/sfos-b-qrtr "$SRC/libqrtr-glib" \
    --cross-file /tmp/sfos-mm-aarch64.cross \
    --prefix=/usr --libdir=lib64 --buildtype=release \
    -Dintrospection=false -Dgtk_doc=false
ninja -C /tmp/sfos-b-qrtr -j"$(nproc)"
DESTDIR="$SYSROOT" ninja -C /tmp/sfos-b-qrtr install >/dev/null
DESTDIR="$STAGE" ninja -C /tmp/sfos-b-qrtr install >/dev/null
fix_pcs

echo "=== [3/5] Building libqmi 1.36.0 ==="
rm -rf /tmp/sfos-b-qmi
meson setup /tmp/sfos-b-qmi "$SRC/libqmi" \
    --cross-file /tmp/sfos-mm-aarch64.cross \
    --prefix=/usr --libdir=lib64 --buildtype=release \
    -Dqrtr=true -Dmbim_qmux=false -Drmnet=true \
    -Dintrospection=false -Dgtk_doc=false -Dman=false \
    -Dbash_completion=false -Dfirmware_update=false -Dudev=false -Dcollection=full
ninja -C /tmp/sfos-b-qmi -j"$(nproc)"
DESTDIR="$SYSROOT" ninja -C /tmp/sfos-b-qmi install >/dev/null
DESTDIR="$STAGE" ninja -C /tmp/sfos-b-qmi install >/dev/null
fix_pcs

echo "=== [4/5] Building ModemManager 1.24.0 (qcom_soc + generic + qmi + qrtr) ==="
rm -rf /tmp/sfos-b-mm
meson setup /tmp/sfos-b-mm "$SRC/ModemManager" \
    --cross-file /tmp/sfos-mm-aarch64.cross \
    --prefix=/usr --libdir=lib64 --sysconfdir=/etc --buildtype=release \
    -Dqrtr=true -Dqmi=true -Dmbim=false -Dpolkit=no \
    -Dintrospection=false -Dgtk_doc=false -Dman=false \
    -Dbash_completion=false -Dvapi=false -Dtests=false -Dat_command_via_dbus=true \
    -Dsystemd_suspend_resume=true -Dsystemd_journal=true \
    -Dsystemdsystemunitdir=/usr/lib/systemd/system \
    -Dudevdir=/usr/lib/udev \
    -Dplugin_qcom_soc=enabled -Dplugin_generic=enabled \
    -Dplugin_altair_lte=disabled -Dplugin_anydata=disabled -Dplugin_broadmobi=disabled \
    -Dplugin_cellient=disabled -Dplugin_cinterion=disabled -Dplugin_dell=disabled \
    -Dplugin_dlink=disabled -Dplugin_fibocom=disabled -Dplugin_foxconn=disabled \
    -Dplugin_gosuncn=disabled -Dplugin_haier=disabled -Dplugin_huawei=disabled \
    -Dplugin_intel=disabled -Dplugin_iridium=disabled -Dplugin_linktop=disabled \
    -Dplugin_longcheer=disabled -Dplugin_mbm=disabled -Dplugin_motorola=disabled \
    -Dplugin_mtk=disabled -Dplugin_mtk_legacy=disabled -Dplugin_netgear=disabled \
    -Dplugin_nokia=disabled -Dplugin_nokia_icera=disabled -Dplugin_novatel=disabled \
    -Dplugin_novatel_lte=disabled -Dplugin_option=disabled -Dplugin_option_hso=disabled \
    -Dplugin_pantech=disabled -Dplugin_quectel=disabled -Dplugin_rolling=disabled \
    -Dplugin_samsung=disabled -Dplugin_sierra=disabled -Dplugin_sierra_legacy=disabled \
    -Dplugin_simtech=disabled -Dplugin_telit=disabled -Dplugin_thuraya=disabled \
    -Dplugin_tplink=disabled -Dplugin_ublox=disabled -Dplugin_via=disabled \
    -Dplugin_wavecom=disabled -Dplugin_x22x=disabled -Dplugin_zte=disabled
ninja -C /tmp/sfos-b-mm -j"$(nproc)"
DESTDIR="$STAGE" ninja -C /tmp/sfos-b-mm install >/dev/null

echo "=== [5/5] Building libmata-qmi-uim-fix.so ==="
aarch64-linux-gnu-gcc -std=gnu11 -O2 -shared -fPIC \
    "$PH1_DIR/mata-qmi-uim-fix/mata-qmi-uim-fix.c" \
    -ldl -o "$STAGE/usr/lib64/libmata-qmi-uim-fix.so"

echo "=== Checking GLIBC <= 2.41 ==="
for f in \
    "$STAGE/usr/lib64/libqrtr-glib.so.0" \
    "$STAGE/usr/lib64/libqmi-glib.so.5" \
    "$STAGE/usr/lib64/libmm-glib.so.0" \
    "$STAGE/usr/sbin/ModemManager" \
    "$STAGE/usr/bin/mmcli" \
    "$STAGE/usr/lib64/libmata-qmi-uim-fix.so"; do
    echo "$(basename "$f"):"
    readelf --dyn-syms -W "$f" | grep -E "GLIBC_2\.4[2-9]" || echo "  CLEAN <= GLIBC_2.41!"
done
echo "=== DONE: ModemManager stack staged in $STAGE ==="
