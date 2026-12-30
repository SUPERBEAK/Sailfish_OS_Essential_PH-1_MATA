#!/bin/bash
set -euo pipefail

WORK=/parentroot/tmp/sfos-mata
RELEASE="5.1.0.11"

echo "=== [1/3] Building droid-config-mata RPM (native rpmbuild, no sb2 needed) ==="
if [ ! -x /usr/lib64/qt5/bin/kmap2qmap ]; then
    sudo mkdir -p /usr/lib64/qt5/bin
    printf '#!/bin/sh\ntouch "$3"\n' | sudo tee /usr/lib64/qt5/bin/kmap2qmap >/dev/null
    sudo chmod +x /usr/lib64/qt5/bin/kmap2qmap
fi
rm -rf /tmp/rpmbuild /tmp/build-config
mkdir -p /tmp/rpmbuild/{BUILD,RPMS,SOURCES,SPECS,SRPMS}
cp -a "$WORK/droid-config-mata" /tmp/build-config
cd /tmp/build-config
rpmbuild -bb     --target aarch64-meego-linux     --nodeps     --define "_topdir /tmp/rpmbuild"     --define "_builddir /tmp/build-config"     --define "_sourcedir /tmp/build-config"     rpm/droid-config-mata.spec

echo "=== [2/3] Creating local RPM repository ==="
rm -rf "$WORK/local-repo"/*
find /tmp/rpmbuild/RPMS -name '*.rpm' -exec cp -v {} "$WORK/local-repo/" \;
createrepo_c "$WORK/local-repo/"

echo "=== [3/3] Building Sailfish OS ${RELEASE} aarch64 RootFS via mic ==="
sudo mic create fs     --arch=aarch64     --tokenmap=ARCH:aarch64,RELEASE:${RELEASE}     --pack-to="sailfishos-mata-${RELEASE}.tar.bz2"     --outdir="$WORK/out"     "$WORK/kickstart/Jolla-${RELEASE}-mata-aarch64.ks"

ls -lh "$WORK/out/sailfishos-mata-${RELEASE}.tar.bz2"
echo "=== DONE! Sailfish OS ${RELEASE} aarch64 RootFS ready! ==="
