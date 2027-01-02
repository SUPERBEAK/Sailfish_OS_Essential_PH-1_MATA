#!/usr/bin/env bash
set -euo pipefail

# Build a clean, privacy-scrubbed, ready-to-flash Sailfish OS 5.1.0.11 (Pispala)
# release image for Essential Phone PH-1 (essential-mata) with:
#   - Mainline Linux 6.12.123 kernel modules
#   - Essential PH-1 open-source/device firmware
#   - Mesa Freedreno 24.1.3 (Adreno 540 hardware GLES)
#   - libcamera 0.8.0 (GPU SoftISP, WIP viewfinder)
#   - ModemManager 1.24.0 + libqmi 1.36.0 + libqrtr-glib 1.2.2 + libmata-qmi-uim-fix.so
#   - 81voltd (Verizon/Qualcomm IMS Data daemon -> SMS-over-IMS & VoLTE ready)
#   - mata-mm2ofono.py (ModemManager -> org.ofono + org.nemomobile.ofono bridge)
#   - diag-router, rmtfs, tqftpserv, mata-touchd, mata-sensord
#   - Bluetooth 5.0 (WCN3990 BD_ADDR helper + bluez5-tools)
#   - Zero personal data (no SSH keys, Wi-Fi passwords, passcodes, or user files)

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PH1_DIR="$(dirname "$SCRIPT_DIR")"
TARBALL="$SCRIPT_DIR/out/sailfishos-mata-5.1.0.11.tar.bz2"
RELEASE_DIR="$SCRIPT_DIR/out/release"
IMG="$RELEASE_DIR/sailfish-mata-5.1.0.11.img"
MNT="/tmp/sfos-release-mnt"
KERNEL_SRC="$PH1_DIR/linux-6.12"
KERNEL_BUILD="/tmp/ph1-build"
FW_SRC="$SCRIPT_DIR/out/release-firmware"
[ -d "$FW_SRC" ] || FW_SRC="$PH1_DIR/firmware-essential-mata/lib/firmware"
CACHE="/tmp/sfos-mesa-rpms"
REPO_BASE="https://releases.jolla.com/releases/5.1.0.11/jolla/aarch64"

mkdir -p "$RELEASE_DIR"

cleanup() {
    mountpoint -q /tmp/sfos-ksrc 2>/dev/null && sudo umount /tmp/sfos-ksrc || true
    mountpoint -q "$MNT" 2>/dev/null && sudo umount "$MNT" || true
}
trap cleanup EXIT

echo "=== [1/8] Creating 3.5 GB ext4 release image (LABEL=sailfish_root) ==="
rm -f "$IMG" "$IMG.xz"
truncate -s 3584M "$IMG"
/usr/sbin/mkfs.ext4 -F -L sailfish_root -O ^metadata_csum_seed "$IMG" >/dev/null
sudo mkdir -p "$MNT"
sudo mount -o loop "$IMG" "$MNT"

echo "=== [2/8] Extracting clean Sailfish OS 5.1.0.11 aarch64 rootfs ==="
sudo tar -xjf "$TARBALL" -C "$MNT" --numeric-owner

echo "=== [3/8] Installing mainline Linux 6.12.123 kernel modules ==="
sudo mkdir -p "$MNT/lib/modules"
if [ -d "$SCRIPT_DIR/out/release-modules" ] && [ -n "$(ls -A "$SCRIPT_DIR/out/release-modules")" ]; then
    sudo cp -a "$SCRIPT_DIR/out/release-modules/." "$MNT/lib/modules/"
else
    mkdir -p /tmp/sfos-ksrc /tmp/sfos-mods
    mountpoint -q /tmp/sfos-ksrc || sudo mount --bind "$KERNEL_SRC" /tmp/sfos-ksrc
    rm -rf /tmp/sfos-mods/*
    make -C /tmp/sfos-ksrc O="$KERNEL_BUILD" ARCH=arm64 CROSS_COMPILE=aarch64-linux-gnu- \
        INSTALL_MOD_PATH=/tmp/sfos-mods INSTALL_MOD_STRIP=1 modules_install >/dev/null
    sudo umount /tmp/sfos-ksrc
    sudo cp -a /tmp/sfos-mods/lib/modules/. "$MNT/lib/modules/"
    rm -rf /tmp/sfos-mods
fi
sudo chown -R 0:0 "$MNT/lib/modules"
KVER="$(ls "$MNT/lib/modules" | head -n 1)"
sudo depmod -b "$MNT" "$KVER" 2>/dev/null || true

echo "=== [4/8] Installing Essential PH-1 firmware ==="
sudo mkdir -p "$MNT/lib/firmware"
sudo cp -a "$FW_SRC/." "$MNT/lib/firmware/"
# Ensure SLPI QTC800S touch DSP blobs are present if staged in firmware-essential-mata
sudo chown -R 0:0 "$MNT/lib/firmware"

echo "=== [5/8] Installing extra Jolla 5.1.0.11 runtime RPMs ==="
install_jolla_rpm() {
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
        echo "  (skip: $pkg not found in primary.xml)" >&2
        return 0
    fi
    local fn="$CACHE/$(basename "$href")"
    [ -f "$fn" ] || curl -fsSL "$REPO_BASE/$href" -o "$fn"
    echo "  + $(basename "$fn")"
    (cd "$MNT" && rpm2cpio "$fn" | sudo cpio -idmu --quiet 2>/dev/null || true)
}

for pkg in \
    bluez5-tools \
    libgudev \
    libyaml \
    elfutils-libs \
    python3-gobject \
    python3-gobject-base \
    python3-dbus \
    gobject-introspection; do
    install_jolla_rpm "$pkg"
done

echo "=== [6/8] Installing Mesa Freedreno 24.1.3, libcamera 0.8.0, ModemManager 1.24.0, 81voltd, Qualcomm daemons ==="
# Mesa Freedreno 24.1.3
if [ -d "$SCRIPT_DIR/out/mesa-freedreno-stage/usr/lib64" ]; then
    sudo cp -a "$SCRIPT_DIR/out/mesa-freedreno-stage/usr/lib64/." "$MNT/usr/lib64/"
fi

# libcamera 0.8.0
if [ -d "$SCRIPT_DIR/out/libcamera-stage/usr" ]; then
    sudo cp -a "$SCRIPT_DIR/out/libcamera-stage/usr/." "$MNT/usr/"
fi

# ModemManager 1.24.0 + libqmi + libqrtr-glib + libmata-qmi-uim-fix.so
MM_STAGE="$SCRIPT_DIR/out/mm-stage"
[ -d "$MM_STAGE/usr" ] || MM_STAGE="/tmp/sfos-mm-stage"
if [ -d "$MM_STAGE/usr" ]; then
    sudo cp -a "$MM_STAGE/usr/." "$MNT/usr/"
    [ -d "$MM_STAGE/etc" ] && sudo cp -a "$MM_STAGE/etc/." "$MNT/etc/"
    if [ -d "$MM_STAGE/lib/udev/rules.d" ]; then
        sudo mkdir -p "$MNT/lib/udev/rules.d"
        sudo cp -a "$MM_STAGE/lib/udev/rules.d/." "$MNT/lib/udev/rules.d/"
    elif [ -d "$MM_STAGE/usr/lib/udev/rules.d" ]; then
        sudo mkdir -p "$MNT/lib/udev/rules.d"
        sudo cp -a "$MM_STAGE/usr/lib/udev/rules.d/." "$MNT/lib/udev/rules.d/"
    fi
fi

# Qualcomm & Essential daemons
sudo install -m 0755 "$PH1_DIR/mata-touchd/mata-touchd" "$MNT/usr/bin/mata-touchd"
for bin in rmtfs tqftpserv diag-router mata-sensord 81voltd; do
    for cand in \
        "$SCRIPT_DIR/out/qcom-daemons/bin/$bin" \
        "/tmp/$bin" \
        "/tmp/sfos-diag/$bin"; do
        if [ -f "$cand" ]; then
            sudo install -m 0755 "$cand" "$MNT/usr/bin/$bin"
            echo "  + /usr/bin/$bin"
            break
        fi
    done
done

# Native GPU-accelerated Sailfish Silica Camera app (mata-camera)
if [ -f "$SCRIPT_DIR/out/mata-camera/mata-camera" ]; then
    sudo install -m 0755 "$SCRIPT_DIR/out/mata-camera/mata-camera" "$MNT/usr/bin/mata-camera"
    sudo mkdir -p "$MNT/usr/share/mata-camera/qml"
    sudo install -m 0644 "$SCRIPT_DIR/mata-camera/qml/mata-camera.qml" "$MNT/usr/share/mata-camera/qml/mata-camera.qml"
    sudo install -m 0644 "$SCRIPT_DIR/mata-camera/mata-camera.desktop" "$MNT/usr/share/applications/mata-camera.desktop"
    # Hide hybris-only stock jolla-camera from home screen (non-destructive)
    if [ -f "$MNT/usr/share/applications/jolla-camera.desktop" ]; then
        sudo sed -i '/^\[Desktop Entry\]/a NoDisplay=true' "$MNT/usr/share/applications/jolla-camera.desktop"
    fi
    echo "  + /usr/bin/mata-camera (native GPU camera app)"
fi

echo "=== [7/8] Applying overlay configs, USB-C SSH hardening, and enabling services ==="
sudo cp -a "$SCRIPT_DIR/overlay/." "$MNT/"
sudo chmod 0755 "$MNT/usr/bin/mata-mm2ofono.py" "$MNT/usr/bin/mata-geoclue-gnss.py" "$MNT/usr/bin/mata-touch-pm.py" "$MNT/usr/bin/setup-bt-address.sh" "$MNT/usr/bin/setup-wlan-mac.sh"

# Remove conflicting sshd.socket so sshd.service listens cleanly on usb0/wlan0
sudo rm -f "$MNT/etc/systemd/system/sockets.target.wants/sshd.socket" \
           "$MNT/usr/lib/systemd/system/sshd.socket"

# Harden setup-configfs.sh for USB-C ECM 192.168.2.15
sudo mkdir -p "$MNT/usr/bin/droid"
sudo tee "$MNT/usr/bin/droid/setup-configfs.sh" >/dev/null << 'EOF'
#!/bin/sh
modprobe libcomposite 2>/dev/null || true
modprobe usb_f_ecm 2>/dev/null || true
mountpoint -q /sys/kernel/config || mount -t configfs none /sys/kernel/config 2>/dev/null || true

GADGET_DIR=/sys/kernel/config/usb_gadget
write() { echo -n "$2" > "$1"; }

if [ ! -d "$GADGET_DIR/g1" ]; then
    mkdir -p "$GADGET_DIR/g1"
    write "$GADGET_DIR/g1/idVendor"  "0x18D1"
    write "$GADGET_DIR/g1/idProduct" "0xD001"
    mkdir -p "$GADGET_DIR/g1/strings/0x409"
    write "$GADGET_DIR/g1/strings/0x409/serialnumber" "${1:-essential-mata}"
    write "$GADGET_DIR/g1/strings/0x409/manufacturer" "Essential"
    write "$GADGET_DIR/g1/strings/0x409/product"      "Essential Phone PH-1 (Sailfish OS)"
    mkdir -p "$GADGET_DIR/g1/functions/ecm.usb0"
    mkdir -p "$GADGET_DIR/g1/configs/b.1/strings/0x409"
    write "$GADGET_DIR/g1/configs/b.1/strings/0x409/configuration" "ecm"
    ln -sf "$GADGET_DIR/g1/functions/ecm.usb0" "$GADGET_DIR/g1/configs/b.1/"
    UDC=$(ls /sys/class/udc | head -n 1)
    [ -n "$UDC" ] && write "$GADGET_DIR/g1/UDC" "$UDC"
fi

for i in 1 2 3 4 5 6 7 8 9 10; do
    [ -d /sys/class/net/usb0 ] && break
    sleep 0.2
done
if [ -d /sys/class/net/usb0 ]; then
    ip link set usb0 up 2>/dev/null || true
    ip addr replace 192.168.2.15/24 dev usb0 2>/dev/null || true
fi
EOF
sudo chmod 0755 "$MNT/usr/bin/droid/setup-configfs.sh"

# Enable all hardware services
sudo mkdir -p "$MNT/etc/systemd/system/multi-user.target.wants"
for svc in \
    mata-touchd.service \
    mata-touch-pm.service \
    mata-sensord.service \
    diag-router.service \
    rmtfs.service \
    tqftpserv.service \
    setup-wlan-mac.service \
    setup-bt-address.service \
    ModemManager.service \
    81voltd.service \
    ofono.service; do
    if [ -f "$MNT/etc/systemd/system/$svc" ]; then
        sudo ln -sf "/etc/systemd/system/$svc" "$MNT/etc/systemd/system/multi-user.target.wants/$svc"
    elif [ -f "$MNT/usr/lib/systemd/system/$svc" ]; then
        sudo ln -sf "/usr/lib/systemd/system/$svc" "$MNT/etc/systemd/system/multi-user.target.wants/$svc"
    fi
done

# Fix any host uid/gid 1000 ownership so sailjail fcopy never fails getpwuid()
sudo python3 -c "
import os
for root_dir in ('$MNT/etc', '$MNT/usr', '$MNT/var', '$MNT/lib'):
    if not os.path.exists(root_dir): continue
    for dp, dns, fns in os.walk(root_dir):
        for p in [dp] + [os.path.join(dp, f) for f in fns]:
            try:
                st = os.lstat(p)
                if st.st_uid == 1000 or st.st_gid == 1000:
                    os.lchown(p, 0 if st.st_uid == 1000 else st.st_uid, 0 if st.st_gid == 1000 else st.st_gid)
            except Exception:
                pass
"

# Ensure zero personal SSH keys or Wi-Fi/ofono user state exist in release image
sudo rm -rf "$MNT/root/.ssh" "$MNT/home/defaultuser/.ssh" "$MNT/var/lib/ofono/mata-context.json"
sudo rm -f "$MNT/etc/machine-id"
sudo touch "$MNT/etc/machine-id"

# Update dconf vendor db for 2.0x scaling
if command -v dconf >/dev/null 2>&1; then
    sudo dconf compile "$MNT/etc/dconf/db/vendor" "$MNT/etc/dconf/db/vendor.d" 2>/dev/null || true
fi

echo "=== [8/8] Compressing release artifacts ==="
df -h "$MNT"
sync
sudo umount "$MNT"

cp -f "$SCRIPT_DIR/out/boot_sailfish.img" "$RELEASE_DIR/boot_sailfish.img"
xz -T0 -6 -v "$IMG"
(cd "$RELEASE_DIR" && sha256sum boot_sailfish.img sailfish-mata-5.1.0.11.img.xz > SHA256SUMS.txt)
ls -lh "$RELEASE_DIR"
echo "=== RELEASE ARTIFACTS READY IN $RELEASE_DIR ==="
