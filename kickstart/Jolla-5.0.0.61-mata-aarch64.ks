# Sailfish OS 5.0.0.61 (aarch64) Mainline Linux 6.12 Kickstart — Essential Phone PH-1 (mata)
# Build inside Sailfish Platform SDK:
#   sudo mic create fs --arch=aarch64 --tokenmap=ARCH:aarch64,RELEASE:5.0.0.61 \
#     --outdir=./out Jolla-5.0.0.61-mata-aarch64.ks

lang en_US.UTF-8
keyboard us
timezone --utc UTC
part / --size=2500 --ondisk=sda --fstype=ext4
rootpw sailfish

repo --name=jolla --baseurl=https://releases.jolla.com/releases/@RELEASE@/jolla/@ARCH@/
repo --name=adaptation-common --baseurl=https://releases.jolla.com/releases/@RELEASE@/jolla-hw/adaptation-common/@ARCH@/
repo --name=adaptation-mata --baseurl=file:///home/mersdk/share/sailfish-mata/local-repo/

%packages
@Sailfish Core
@Sailfish Configuration for Essential Phone PH-1 (mata)
patterns-sailfish-device-configuration-mata
droid-config-mata
mata-touchd
mata-sensord
%end

%post
# Enable USB-C configfs gadget before usb-moded
systemctl enable setup-configfs.service || true
systemctl enable mata-touchd.service || true
systemctl enable mata-sensord.service || true
systemctl enable sshd.service || true

# Ensure developer-mode USB networking comes up on first boot
mkdir -p /etc/usb-moded
%end
