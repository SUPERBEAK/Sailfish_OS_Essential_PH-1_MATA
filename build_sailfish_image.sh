#!/usr/bin/env bash
set -euo pipefail

# Assemble bootable Sailfish OS 5.1.0.11 (Pispala) aarch64 ext4 rootfs image
# for Essential Phone PH-1 (essential-mata) with mainline 6.12.123-r29 kernel modules,
# local-only firmware, mata-touchd, and guaranteed USB-C ECM SSH access.

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PH1_DIR="$(dirname "$SCRIPT_DIR")"
TARBALL="$SCRIPT_DIR/out/sailfishos-mata-5.1.0.11.tar.bz2"
IMG="$SCRIPT_DIR/out/sailfish-mata-5.1.0.11.img"
MNT="/tmp/sfos-mata-mnt"
KERNEL_SRC="$PH1_DIR/linux-6.12"
KERNEL_BUILD="/tmp/ph1-build"
FW_SRC="$PH1_DIR/firmware-essential-mata/lib/firmware"
TOUCHD_BIN="$PH1_DIR/mata-touchd/mata-touchd"
TOUCHD_SVC="$SCRIPT_DIR/rpm/mata-touchd.service"
SSH_PUB="${HOME}/.ssh/id_ed25519.pub"

if [ ! -f "$TARBALL" ]; then
    echo "ERROR: $TARBALL not found! Run build_sailfish_rootfs.sh first." >&2
    exit 1
fi

cleanup() {
    if mountpoint -q /tmp/sfos-ksrc 2>/dev/null; then
        sudo umount /tmp/sfos-ksrc || true
    fi
    if mountpoint -q "$MNT" 2>/dev/null; then
        sudo umount "$MNT" || true
    fi
}
trap cleanup EXIT

echo "=== [1/6] Creating 3.5 GB ext4 image (LABEL=sailfish_root) ==="
rm -f "$IMG"
truncate -s 3584M "$IMG"
/usr/sbin/mkfs.ext4 -F -L sailfish_root -O ^metadata_csum_seed "$IMG" >/dev/null

sudo mkdir -p "$MNT"
sudo mount -o loop "$IMG" "$MNT"

echo "=== [2/6] Extracting Sailfish OS 5.1.0.11 aarch64 rootfs ==="
sudo tar -xjf "$TARBALL" -C "$MNT" --numeric-owner

echo "=== [3/6] Installing mainline Linux 6.12.123 kernel modules ==="
mkdir -p /tmp/sfos-ksrc /tmp/sfos-mods
mountpoint -q /tmp/sfos-ksrc || sudo mount --bind "$KERNEL_SRC" /tmp/sfos-ksrc
rm -rf /tmp/sfos-mods/*
make -C /tmp/sfos-ksrc O="$KERNEL_BUILD" ARCH=arm64 CROSS_COMPILE=aarch64-linux-gnu- \
    INSTALL_MOD_PATH=/tmp/sfos-mods INSTALL_MOD_STRIP=1 modules_install >/dev/null
sudo umount /tmp/sfos-ksrc
sudo mkdir -p "$MNT/lib/modules"
sudo cp -a /tmp/sfos-mods/lib/modules/. "$MNT/lib/modules/"
sudo chown -R 0:0 "$MNT/lib/modules"
rm -rf /tmp/sfos-mods
KVER="$(ls "$MNT/lib/modules" | head -n 1)"
echo "Installed kernel modules for: $KVER"
sudo depmod -b "$MNT" "$KVER" 2>/dev/null || true

echo "=== [4/6] Installing Essential PH-1 firmware (local-only) ==="
sudo mkdir -p "$MNT/lib/firmware"
sudo cp -a "$FW_SRC/." "$MNT/lib/firmware/"

echo "=== [5/6] Installing mata-touchd and hardening USB-C SSH + boot config ==="
# Static aarch64 mata-touchd
sudo install -m 0755 "$TOUCHD_BIN" "$MNT/usr/bin/mata-touchd"
sudo install -m 0644 "$TOUCHD_SVC" "$MNT/usr/lib/systemd/system/mata-touchd.service"
# Update Before= to include lipstick.service for Sailfish OS
sudo sed -i 's/^Before=.*/Before=display-manager.service lipstick.service/' \
    "$MNT/usr/lib/systemd/system/mata-touchd.service"
sudo mkdir -p "$MNT/etc/systemd/system/multi-user.target.wants"
sudo ln -sf /usr/lib/systemd/system/mata-touchd.service \
    "$MNT/etc/systemd/system/multi-user.target.wants/mata-touchd.service"

# Harden setup-configfs.sh so USB-C ECM (192.168.2.15) comes up reliably on boot
sudo tee "$MNT/usr/bin/droid/setup-configfs.sh" >/dev/null << 'EOF'
#!/bin/sh
# Set up USB-C configfs gadget (ECM Ethernet) for Essential Phone PH-1 (a800000.usb)
modprobe libcomposite 2>/dev/null || true
modprobe usb_f_ecm 2>/dev/null || true
mountpoint -q /sys/kernel/config || mount -t configfs none /sys/kernel/config 2>/dev/null || true

GADGET_DIR=/sys/kernel/config/usb_gadget

write() {
    echo -n "$2" > "$1"
}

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

# Bring up usb0 with Sailfish developer IP (192.168.2.15) as immediate SSH fallback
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

# Ensure SSH root + defaultuser key login works on first boot
if [ -f "$SSH_PUB" ]; then
    sudo mkdir -p "$MNT/root/.ssh"
    sudo cp "$SSH_PUB" "$MNT/root/.ssh/authorized_keys"
    sudo chmod 0700 "$MNT/root/.ssh"
    sudo chmod 0600 "$MNT/root/.ssh/authorized_keys"

    if [ -d "$MNT/home/defaultuser" ]; then
        DU_UID=$(stat -c '%u' "$MNT/home/defaultuser")
        DU_GID=$(stat -c '%g' "$MNT/home/defaultuser")
        sudo mkdir -p "$MNT/home/defaultuser/.ssh"
        sudo cp "$SSH_PUB" "$MNT/home/defaultuser/.ssh/authorized_keys"
        sudo chmod 0700 "$MNT/home/defaultuser/.ssh"
        sudo chmod 0600 "$MNT/home/defaultuser/.ssh/authorized_keys"
        sudo chown -R "${DU_UID}:${DU_GID}" "$MNT/home/defaultuser/.ssh"
    fi
fi

# Enable sshd PermitRootLogin yes for bring-up
if [ -f "$MNT/etc/ssh/sshd_config" ]; then
    sudo sed -i 's/^#*PermitRootLogin.*/PermitRootLogin yes/' "$MNT/etc/ssh/sshd_config"
    if ! grep -q '^PermitRootLogin' "$MNT/etc/ssh/sshd_config"; then
        echo "PermitRootLogin yes" | sudo tee -a "$MNT/etc/ssh/sshd_config" >/dev/null
    fi
fi

# Verify /etc/fstab doesn't have broken entries
echo "=== [6/6] RootFS Sanity Audit ==="
echo "--- /etc/fstab ---"
cat "$MNT/etc/fstab" 2>/dev/null || echo "(no /etc/fstab)"
echo "--- /sbin/init ---"
ls -la "$MNT/sbin/init" "$MNT/usr/lib/systemd/systemd" 2>/dev/null || true
echo "--- systemd version ---"
strings "$MNT/usr/lib/systemd/systemd" 2>/dev/null | grep -E '^systemd 2[0-9]{2}' | head -n 3 || true
echo "--- /etc/os-release ---"
cat "$MNT/etc/os-release" 2>/dev/null || true
echo "--- /home ---"
ls -la "$MNT/home" 2>/dev/null || true
echo "--- disk usage ---"
df -h "$MNT"

sync
sudo umount "$MNT"
ls -lh "$IMG"
echo "=== DONE: $IMG ==="
