%package -n patterns-sailfish-device-adaptation-mata
Summary: Sailfish Mainline HW Adaptation for Essential Phone PH-1 (mata)

# Graphics (Phase 1: Mesa llvmpipe over DRM/KMS; Phase 3: Mesa freedreno FD540)
Requires: mesa-llvmpipe
Requires: mesa-llvmpipe-dri-swrast-driver
Requires: mesa-llvmpipe-libEGL
Requires: mesa-llvmpipe-libGLESv2
Requires: mesa-llvmpipe-libgbm
Requires: wayland-egl
Requires: qt5-plugin-platform-eglfs
Requires: qt5-qtwayland-wayland_egl
Requires: qtscenegraph-adaptation

# Essential PH-1 native mainline daemons (installed into rootfs post-mic)
# Requires: mata-touchd
# Requires: mata-sensord

# Audio (native ALSA + PulseAudio; Essential-PH1 UCM2 shipped in droid-config-mata)
Requires: pulseaudio
Requires: pulseaudio-module-keepalive

# Networking & Bluetooth
Requires: connman
Requires: bluez5
Requires: rfkill

# Haptics (PMI8998 LRA FF_MEMLESS)
Requires: libngf-qt5-qtfeedback

# USB gadget (configfs ECM/RNDIS)
Requires: usb-moded

# Multimedia
Requires: gstreamer1.0
Requires: gstreamer1.0-plugins-good
Requires: gstreamer1.0-plugins-base
Requires: gstreamer1.0-plugins-bad
Requires: nemo-gstreamer1.0-interfaces
Requires: qt5-qtmultimedia-plugin-mediaservice-gstmediacapture

%description -n patterns-sailfish-device-adaptation-mata
Mainline Linux 6.12 hardware adaptation pattern for Essential Phone PH-1 (mata).

%files -n patterns-sailfish-device-adaptation-mata
