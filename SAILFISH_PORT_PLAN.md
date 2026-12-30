# Sailfish OS 5.0 (Mainline Linux 6.12) — Essential Phone PH-1 (`essential-mata`) Port Plan

**Target Device:** Essential Phone PH-1 (`essential-mata`, Qualcomm Snapdragon 835 / `msm8998`)  
**Target OS:** Sailfish OS `5.0.0.61` (`aarch64`, pure mainline native build — **no `libhybris`**)  
**Kernel:** Our hardware-verified Mainline Linux `6.12.123-r29` LTS (`mata-6.12`)  
**Workspace:** `sailfish-mata/` (reference mainline port cloned in `sailfish-mata/ref/droid-config-pinephone`)

---

## Verified Upstream Sources (Live `HTTP 200`)
- **Sailfish OS 5.0.0.61 `aarch64` Core Repo (3,706 RPMs):**  
  `https://releases.jolla.com/releases/5.0.0.61/jolla/aarch64/`
- **Sailfish OS 5.0.0.61 `adaptation-common`:**  
  `https://releases.jolla.com/releases/5.0.0.61/jolla-hw/adaptation-common/aarch64/`
- **Sailfish OS Platform SDK Chroot (`274 MB`):**  
  `https://releases.sailfishos.org/sdk/installers/latest/Jolla-latest-SailfishOS_Platform_SDK_Chroot-i486.tar.bz2`
- **Reference Mainline Adaptation (`%define native_build 1`):**  
  `sailfish-mata/ref/droid-config-pinephone` (PinePhone DRM/KMS + Mesa + EGLFS + Lipstick + USB configfs + PulseAudio + oFono)

---

## Architecture: What Carries Over Directly vs. What We Adapt

| Subsystem | Status on Mainline 6.12 | Sailfish OS 5.0 Adaptation Plan |
| :--- | :--- | :--- |
| **Kernel, DTB & Firmware** | Verified (`6.12.123-r29`, 9.2 GB/s DRAM, 1 ms CPU ramp, 21 TSENS, `s2idle`) | Reuse exact `boot_a` kernel (`pigz -11` ≤ 6,983,680 B) + `/lib/modules/6.12.123/` + `/lib/firmware/` |
| **Display & Compositor** | `msm_dpu` + `NT35597` (`1312×2560 @ 60 Hz`, `/dev/dri/card0`) | Lipstick (`lipstick-jolla-home-qt5`) on `qt5-plugin-platform-eglfs` (`eglfs_kms`) + `/etc/eglfs-config.json` (`card0`). Phase 1: stock `mesa-llvmpipe` for instant first boot; Phase 2: build `mesa` RPM with `freedreno` (`FD540` Adreno 540 hardware GLES) |
| **Touchscreen** | `mata-touchd` (SLPI FastRPC → `/dev/uinput`) | Package `mata-touchd` as an RPM + systemd service (`Before=lipstick.service`); Lipstick reads `/dev/input/event*` via `libinput`/evdev |
| **USB Networking & SSH** | `a800000.dwc3` configfs gadget (`172.16.42.1`) | `usb-moded` (`usb-moded-configfs.ini` + `jolla-rnd-device`) for developer mode SSH over USB-C (`192.168.2.15`) |
| **Wi-Fi & Bluetooth** | `WCN3990` (`ath10k_snoc` `wlan0` + `hci0`) | Native `connman` (`main-native.conf`) + `bluez5` — works out of the box with firmware in `/lib/firmware/` |
| **Display Backlight, Power Key & RGB LED** | `pmi8998_wled`, `pm8998_pon`, `pmi8998_lpg` | `mce` (`/etc/mce/99-mata.ini`, vanilla LED backend + backlight + power/volume keys) |
| **Haptics** | `pmi8998_haptics` (`FF_RUMBLE` `/dev/input/event0`) | `ngfd` + `libngf-qt5-qtfeedback` (`FF_MEMLESS` config matching PinePhone) |
| **Battery & Charger** | `pmi8998_fg` (`bms`) + `pmi8998-charger` (`2.5 A` FCC) | `mce` / `statefs` UDev power-supply monitoring |
| **Audio (Speaker)** | ADSP APR + `TFA9891` + ALSA UCM2 | `pulseaudio` (`arm_native_default.pa` + our `Essential-PH1` ALSA UCM2 profile) |
| **Sensors (Accel/ALS/Prox)** | `mata-sensord` (SLPI `SNS_REG2` + `SNS_SMGR`) | Package `mata-sensord` RPM + bridge to `sensorfw-qt5` (or `iio-sensor-proxy` / `sensorfw` plugin) |
| **Cellular (4G LTE + SMS)** | `4080000.remoteproc` + `rmnet_ipa0` + `libmata-qmi-uim-fix.so` | `ofono` (`qmimodem`/`gobi` over QRTR/QMI, or `ModemManager` bridge) + port `card_state = 0x4e` SIM fix |
| **Flashlight / NFC / ToF / Cameras** | `pmi8998_flash`, `NXP PN80T`, `VL53L0X`, `imx258`/`imx268` (WIP) | Native sysfs/IIO/NFC/GStreamer-libcamera integration in Phase 4 |
| **Android Apps** | Waydroid (`1.6.3`) verified on 6.12 | Waydroid on Sailfish (replaces licensed Alien Dalvik) |

---

## Phased Roadmap

### Phase 1 — Toolchain & Adaptation Scaffolding (Offline, Zero Phone Risk)
1. Download & initialize the official **Sailfish OS Platform SDK Chroot** (`Jolla-latest-SailfishOS_Platform_SDK_Chroot-i486.tar.bz2`, 274 MB) into `sailfish-mata/sdks/sfossdk` with `aarch64` (`SailfishOS-5.0.0.61-aarch64`) target.
2. Create `sailfish-mata/droid-config-mata/` (modeled on `droid-config-pinephone`, `%define native_build 1`, `pixel_ratio` tuned for `1312×2560` 5.71" display):
   - `rpm/droid-config-mata.spec` + `patterns-sailfish-device-{adaptation,configuration}-mata.inc`
   - `sparse/etc/eglfs-config.json` (`/dev/dri/card0`)
   - `sparse/var/lib/environment/compositor/droid-hal-device.conf` (`eglfs_kms`, `64×125 mm` physical size)
   - `sparse/etc/mce/99-mata.ini` (`pmi8998_lpg` RGB LED, `pmi8998_wled` backlight, battery)
   - `sparse/etc/usb-moded/usb-moded-configfs.ini` (USB-C NCM/RNDIS developer mode)
   - `sparse/etc/pulse/arm_native_default.pa` + Essential PH-1 ALSA UCM2 configs
3. Create RPM packaging for our native C daemons:
   - `mata-touchd.spec` (SLPI FastRPC touchscreen daemon + `mata-touchd.service`)
   - `mata-sensord.spec` (SLPI sensor daemon + `mata-sensord.service`)
   - `firmware-essential-mata.spec` (local-only, never pushed to git)
   - `kernel-mata-6.12.spec` (packages our prebuilt `6.12.123-r29` modules + DTB)

### Phase 2 — First Bootable Sailfish OS 5.0 Image (USB SSH + Lipstick UI)
1. Write a clean `mic` kickstart (`Jolla-@RELEASE@-mata-@ARCH@.ks`) pointing to Jolla `5.0.0.61` `aarch64` repos + our local RPM repo.
2. Build the Sailfish OS 5.0 `aarch64` rootfs tarball (`sailfishos-mata-5.0.0.61.tar.bz2`) via `mic` inside the Platform SDK.
3. **Safe Dual-Boot / Non-Destructive Testing:**
   - **NEVER touch `slot_b`** (LineageOS 22.2 stays untouched).
   - Pack a dedicated `boot_sailfish.img` (our exact `6.12.123-r29` `Image.pigz-dtb` + minimal initramfs pointing to a Sailfish ext4 image or partition, e.g. `LABEL=sailfish_root` or loop-mounted image on `userdata` so we can even keep Nura OS intact while testing!).
4. Boot into Sailfish OS 5.0, verify USB SSH (`192.168.2.15`), `mata-touchd`, and **Lipstick home screen** on `/dev/dri/card0` (initially via `mesa-llvmpipe` if needed to prove UI boot immediately).

### Phase 3 — Hardware-Accelerated Adreno 540 GPU (`mesa` + `freedreno`)
1. Build Sailfish OS 5.0 `mesa` RPMs for `aarch64` with `-Dgallium-drivers=freedreno,swrast` (`FD540` OpenGL ES 3.1 + GBM + Wayland EGL).
2. Replace `mesa-llvmpipe` with `mesa-freedreno` and verify smooth 60 FPS Lipstick gestures on Adreno 540.
3. Configure teardrop notch safe-area / top-bar margin for PH-1's `1312×2560` screen.

### Phase 4 — Core Hardware Integration (Wi-Fi, Audio, Haptics, Sensors, Cellular)
1. Verify `connman` Wi-Fi (`wlan0`), `bluez5` Bluetooth (`hci0`), `pmi8998_wled` brightness, `pmi8998_lpg` LED, `pmi8998_haptics` (`ngfd`), and `pmi8998_flash` torch.
2. Verify PulseAudio + `TFA9891` speaker audio (`arm_native_default.pa` + UCM2).
3. Wire `mata-sensord` → `sensorfw-qt5` (auto-rotation, auto-brightness, proximity).
4. Bring up cellular 4G LTE + SMS via `ofono` (QMI over QRTR + Verizon SIM `0x4e` quirk) or `ModemManager` bridge.

### Phase 5 — Polish & Release
1. Cameras (`gstreamer1.0` + `libcamera` CPU SoftISP) & NFC (`nxp-nci` / `nfcd`).
2. Waydroid for Android apps.
3. Flashable release bundle (`boot_a` + `sailfish-mata.img`) + GitHub repo (zero personal paths or proprietary firmware blobs).
