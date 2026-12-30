#!/bin/bash
# Build Sailfish OS 5.1.0.11 (Pispala) aarch64 RootFS for Essential Phone PH-1 (mata)
# Bypasses legacy 32-bit sb2 completely: builds droid-config-mata via rpmbuild and
# assembles the full aarch64 rootfs via mic + host qemu-aarch64 binfmt_misc!
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
RELEASE="5.1.0.11"

# Ensure qemu-aarch64 binfmt_misc is registered on the host (needed for aarch64 mic %post)
if [ ! -e /proc/sys/fs/binfmt_misc/qemu-aarch64 ]; then
    echo "Installing qemu-user-binfmt for aarch64 chroot execution..."
    sudo apt-get update -qq && sudo apt-get install -y qemu-user-binfmt
    sudo systemctl restart systemd-binfmt || true
fi

# Space-free bind mount for sdk-chroot / rpmbuild / mic
mkdir -p "$SCRIPT_DIR/local-repo" "$SCRIPT_DIR/out"
sudo mkdir -p /tmp/sfos-mata
if ! mountpoint -q /tmp/sfos-mata; then
    sudo mount --bind "$SCRIPT_DIR" /tmp/sfos-mata
fi

cat > /tmp/sfos-mata/_inside_sdk.sh <<EOF
#!/bin/bash
set -euo pipefail

WORK=/parentroot/tmp/sfos-mata
RELEASE="${RELEASE}"

echo "=== [1/3] Building droid-config-mata RPM (native rpmbuild, no sb2 needed) ==="
if [ ! -x /usr/lib64/qt5/bin/kmap2qmap ]; then
    sudo mkdir -p /usr/lib64/qt5/bin
    printf '#!/bin/sh\ntouch "\$3"\n' | sudo tee /usr/lib64/qt5/bin/kmap2qmap >/dev/null
    sudo chmod +x /usr/lib64/qt5/bin/kmap2qmap
fi
rm -rf /tmp/rpmbuild /tmp/build-config
mkdir -p /tmp/rpmbuild/{BUILD,RPMS,SOURCES,SPECS,SRPMS}
cp -a "\$WORK/droid-config-mata" /tmp/build-config
cd /tmp/build-config
rpmbuild -bb \
    --target aarch64-meego-linux \
    --nodeps \
    --define "_topdir /tmp/rpmbuild" \
    --define "_builddir /tmp/build-config" \
    --define "_sourcedir /tmp/build-config" \
    rpm/droid-config-mata.spec

echo "=== [2/3] Creating local RPM repository ==="
rm -rf "\$WORK/local-repo"/*
find /tmp/rpmbuild/RPMS -name '*.rpm' -exec cp -v {} "\$WORK/local-repo/" \;
createrepo_c "\$WORK/local-repo/"

echo "=== [3/3] Building Sailfish OS \${RELEASE} aarch64 RootFS via mic ==="
sudo mic create fs \
    --arch=aarch64 \
    --tokenmap=ARCH:aarch64,RELEASE:\${RELEASE} \
    --pack-to="sailfishos-mata-\${RELEASE}.tar.bz2" \
    --outdir="\$WORK/out" \
    "\$WORK/kickstart/Jolla-\${RELEASE}-mata-aarch64.ks"

ls -lh "\$WORK/out/sailfishos-mata-\${RELEASE}.tar.bz2"
echo "=== DONE! Sailfish OS \${RELEASE} aarch64 RootFS ready! ==="
EOF

chmod +x /tmp/sfos-mata/_inside_sdk.sh
echo "Entering Sailfish OS Platform SDK chroot to build Sailfish OS ${RELEASE} (Pispala) aarch64..."
/tmp/sfos-mata/sdks/sfossdk/sdk-chroot /parentroot/tmp/sfos-mata/_inside_sdk.sh
