# Sailfish OS 5.1.0.11 (Pispala, aarch64) Mainline Linux 6.12 Kickstart — Essential Phone PH-1 (mata)

lang en_US.UTF-8
keyboard us
timezone --utc UTC
part / --size=2500 --ondisk=sda --fstype=ext4
rootpw sailfish

repo --name=jolla --baseurl=https://releases.jolla.com/releases/@RELEASE@/jolla/@ARCH@/
repo --name=adaptation-common --baseurl=https://releases.jolla.com/releases/@RELEASE@/jolla-hw/adaptation-common/@ARCH@/
repo --name=adaptation-mata --baseurl=file:///parentroot/tmp/sfos-mata/local-repo/

%packages
patterns-sailfish-device-configuration-mata
droid-config-mata
%end

%post
systemctl enable setup-configfs.service || true
systemctl enable mata-touchd.service || true
systemctl enable mata-sensord.service || true
systemctl enable sshd.service || true
mkdir -p /etc/usb-moded
%end
