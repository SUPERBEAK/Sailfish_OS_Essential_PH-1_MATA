#!/usr/bin/env bash
set -euo pipefail

# Build boot_sailfish.img for Essential Phone PH-1 (essential-mata):
# - Uses our verified Mainline Linux 6.12.123-r29 kernel (pigz -11 + msm8998-essential-mata.dtb)
# - Strictly enforces Essential PH-1 ABL kernel size limit (<= 6,983,680 bytes)
# - Includes a minimal aarch64 busybox initramfs that supports BOTH:
#   1. Non-destructive dual-boot via /sailfish.img on /dev/sda16 (leaves Nura OS intact!)
#   2. Direct rootfs boot if /dev/sda16 itself contains Sailfish OS (/etc/sailfish-release)
# - NEVER touches slot_b!

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PH1_DIR="$(dirname "$SCRIPT_DIR")"
OUT_DIR="$SCRIPT_DIR/out"
KERNEL_IMG="/tmp/ph1-build/arch/arm64/boot/Image"
KERNEL_DTB="/tmp/ph1-build/arch/arm64/boot/dts/qcom/msm8998-essential-mata.dtb"
LOOP_KO="/tmp/ph1-build/drivers/block/loop.ko"
BUSYBOX="$PH1_DIR/initramfs_build/bin/busybox"

mkdir -p "$OUT_DIR"

echo "=== [1/3] Packing Image.pigz-dtb (pigz -11) ==="
KERNEL_DTB_OUT="$OUT_DIR/Image.pigz-dtb"
pigz -11 -c "$KERNEL_IMG" > "$OUT_DIR/Image.pigz"
cat "$OUT_DIR/Image.pigz" "$KERNEL_DTB" > "$KERNEL_DTB_OUT"
rm -f "$OUT_DIR/Image.pigz"

KSIZE=$(stat -c '%s' "$KERNEL_DTB_OUT")
echo "Image.pigz-dtb size: $KSIZE bytes (ABL limit: 6983680)"
if [ "$KSIZE" -gt 6983680 ]; then
    echo "ERROR: Image.pigz-dtb ($KSIZE) exceeds Essential PH-1 ABL limit (6983680)!" >&2
    exit 1
fi

echo "=== [2/3] Building minimal loop-boot initramfs ==="
INITRD_DIR="/tmp/sfos-initrd"
rm -rf "$INITRD_DIR"
mkdir -p "$INITRD_DIR"/{bin,sbin,dev,proc,sys,mnt/host,sysroot,lib/modules,ssh_keys}

cp "$BUSYBOX" "$INITRD_DIR/bin/busybox"
chmod 0755 "$INITRD_DIR/bin/busybox"
for cmd in sh ash mount umount mkdir mknod sleep insmod losetup switch_root ls cat dmesg echo blkid ln chmod sync cp rm sed; do
    ln -sf busybox "$INITRD_DIR/bin/$cmd"
done
ln -sf /bin/busybox "$INITRD_DIR/sbin/switch_root"

cp "$LOOP_KO" "$INITRD_DIR/lib/modules/loop.ko"
cp "$OUT_DIR/ssh_keys/"* "$INITRD_DIR/ssh_keys/" 2>/dev/null || true

cat > "$INITRD_DIR/init" << 'EOF'
#!/bin/sh
export PATH=/bin:/sbin

mount -t proc proc /proc
mount -t sysfs sysfs /sys
mount -t devtmpfs devtmpfs /dev

echo "[sfos-init] Waiting for UFS /dev/sda16..." > /dev/kmsg
i=0
while [ ! -b /dev/sda16 ] && [ $i -lt 50 ]; do
    sleep 0.2
    i=$((i + 1))
done

if [ ! -b /dev/sda16 ]; then
    echo "[sfos-init] ERROR: /dev/sda16 not found!" > /dev/kmsg
    exec /bin/sh
fi

echo "[sfos-init] Mounting /dev/sda16..." > /dev/kmsg
mount -t ext4 -o rw,noatime /dev/sda16 /mnt/host

if [ -f /mnt/host/sailfish.img ]; then
    echo "[sfos-init] Found /sailfish.img — loop-mounting Sailfish OS rootfs!" > /dev/kmsg
    insmod /lib/modules/loop.ko 2>/dev/null || true
    sleep 0.2
    [ -b /dev/loop0 ] || mknod -m 660 /dev/loop0 b 7 0
    losetup /dev/loop0 /mnt/host/sailfish.img
    mount -t ext4 -o rw,noatime /dev/loop0 /sysroot
    mkdir -p /sysroot/mnt/host
    mount --move /mnt/host /sysroot/mnt/host
elif [ -f /mnt/host/etc/sailfish-release ]; then
    echo "[sfos-init] Direct Sailfish OS rootfs on /dev/sda16!" > /dev/kmsg
    mount --move /mnt/host /sysroot
else
    echo "[sfos-init] ERROR: Neither /sailfish.img nor /etc/sailfish-release found on /dev/sda16!" > /dev/kmsg
    exec /bin/sh
fi

if [ ! -x /sysroot/sbin/init ]; then
    echo "[sfos-init] ERROR: /sysroot/sbin/init missing!" > /dev/kmsg
    exec /bin/sh
fi

# One-time idempotent bring-up patch: SSH host keys + usb0 IP + touch udev rules
if [ ! -f /sysroot/etc/udev/rules.d/99-mata-usb0.rules ]; then
    echo "[sfos-init] Applying SSH + USB + touch bring-up patch to /sysroot..." > /dev/kmsg
    rm -f /sysroot/etc/systemd/system/sockets.target.wants/sshd.socket \
          /sysroot/usr/lib/systemd/system/sockets.target.wants/sshd.socket
    if [ ! -f /sysroot/etc/ssh/ssh_host_ed25519_key ] && [ -f /ssh_keys/ssh_host_ed25519_key ]; then
        cp /ssh_keys/ssh_host_* /sysroot/etc/ssh/
        chmod 600 /sysroot/etc/ssh/ssh_host_rsa_key /sysroot/etc/ssh/ssh_host_ed25519_key
        chmod 644 /sysroot/etc/ssh/ssh_host_rsa_key.pub /sysroot/etc/ssh/ssh_host_ed25519_key.pub
    fi
    sed -i 's/^NetworkInterfaceBlacklist = .*/NetworkInterfaceBlacklist = p2p,rmnet,rev_rmnet,wlan1,usb0/' \
        /sysroot/etc/connman/main-native.conf 2>/dev/null || true
    sed -i 's/^DontBringDownAtStartup = .*/DontBringDownAtStartup = rndis,usb0/' \
        /sysroot/etc/connman/main-native.conf 2>/dev/null || true
    sed -i 's/^network_interface = rndis0/network_interface = usb0/' \
        /sysroot/etc/usb-moded/dyn-modes/developer_mode-android.ini 2>/dev/null || true
    mkdir -p /sysroot/etc/udev/rules.d
    echo 'ACTION=="add", SUBSYSTEM=="net", KERNEL=="usb0", RUN+="/bin/sh -c '\''/sbin/ip link set usb0 up; /sbin/ip addr replace 192.168.2.15/24 dev usb0'\''"' \
        > /sysroot/etc/udev/rules.d/99-mata-usb0.rules
    cat > /sysroot/etc/udev/rules.d/99-mata-touch.rules << 'UDEVEOF'
SUBSYSTEM=="input", KERNEL=="event*", MODE="0666"
SUBSYSTEM=="input", KERNEL=="event*", ATTRS{name}=="*QTC800S*|*mata*|*touch*", ENV{ID_INPUT}="1", ENV{ID_INPUT_TOUCHSCREEN}="1", SYMLINK+="input/touchscreen0"
UDEVEOF
    sed -i 's/^Before=.*/Before=display-manager.service user@.service/' \
        /sysroot/usr/lib/systemd/system/mata-touchd.service 2>/dev/null || true
    sync
fi

echo "[sfos-init] Switching root to Sailfish OS (/sbin/init)..." > /dev/kmsg
umount /proc
umount /sys
mount --move /dev /sysroot/dev
exec /sbin/switch_root /sysroot /sbin/init
EOF
chmod 0755 "$INITRD_DIR/init"

INITRD_OUT="$OUT_DIR/initramfs-sailfish.cpio.gz"
(
    cd "$INITRD_DIR"
    find . -print0 | cpio --null -ov --format=newc 2>/dev/null | gzip -9 > "$INITRD_OUT"
)
rm -rf "$INITRD_DIR"
ls -lh "$INITRD_OUT"

echo "=== [3/3] Packing boot_sailfish.img ==="
BOOT_OUT="$OUT_DIR/boot_sailfish.img"
mkbootimg \
    --kernel "$KERNEL_DTB_OUT" \
    --ramdisk "$INITRD_OUT" \
    --cmdline "clk_ignore_unused pd_ignore_unused fw_devlink=permissive console=tty0" \
    --base 0x00000000 \
    --kernel_offset 0x00008000 \
    --ramdisk_offset 0x02700000 \
    --tags_offset 0x02500000 \
    --pagesize 4096 \
    -o "$BOOT_OUT"

ls -lh "$BOOT_OUT"
echo "=== DONE: $BOOT_OUT ==="
