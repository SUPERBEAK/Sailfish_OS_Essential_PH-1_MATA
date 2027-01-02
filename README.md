# Sailfish OS 5.1.0.11 (Pispala) — Essential Phone PH-1 (`essential-mata`)

Pure mainline Linux (`6.12.123` LTS, `aarch64`) port of **Sailfish OS `5.1.0.11` (Pispala)** for the **Essential Phone PH-1 (`essential-mata`, Qualcomm Snapdragon 835 / `msm8998`)** — **no `libhybris`**.

> **Companion Kernel Repo:** [SUPERBEAK/Linux-6.1.2.123-Essential-Phone-MATA](https://github.com/SUPERBEAK/Linux-6.1.2.123-Essential-Phone-MATA)

---

## Hardware Status

| Subsystem | Status | Notes |
| :--- | :--- | :--- |
| **Mainline Kernel** | Working | Linux `6.12.123` (`Image.pigz-dtb` ≤ `6,983,680` B ABL limit, `CONFIG_PM_AUTOSLEEP=y` for `s2idle` deep sleep) |
| **Display & Compositor** | Working | 1312×2560 @ 60 Hz DSC (`msm_dpu` + `NT35597`), native center notch cutout (`cutouts=[[564, 0, 184, 145]]`) & rounded corners, Lipstick `eglfs_kms` (`2.0×` Silica + `z2.0` icons) |
| **GPU Acceleration** | Working | Adreno 540 (`FD540`) hardware GLES 3.1 via custom Mesa `24.1.3` (`freedreno`, `msm_dri.so`) |
| **Touchscreen** | Working | QTC800S SLPI multitouch via `mata-touchd` (`/dev/fastrpc-sdsp` → `/dev/uinput`) |
| **Wi-Fi (`wlan0`)** | Working | WCN3990 (`ath10k_snoc`) + `setup-wlan-mac.service` (persistent MAC) + `diag-router` + `rmtfs` + `tqftpserv` + `connman` |
| **Bluetooth 5.0 (`hci0`)** | Working | WCN3990 + `setup-bt-address.service` (`btmgmt` public BD_ADDR fix) + BlueZ 5 |
| **Cellular (4G LTE + SMS over IMS)** | Working | `ModemManager 1.24.0` + `libmata-qmi-uim-fix.so` + `81voltd` (Verizon IMS registered!) + `mata-mm2ofono.py` (`org.ofono` + `org.nemomobile.ofono` bridge). Mobile data (`qmapmux0.0`) & native Sailfish Messages SMS verified! |
| **GPS / GNSS** | Working | Snapdragon 835 `QMI_LOC` (`standalone` + NMEA) bridged on-demand into Sailfish Location via [`mata-geoclue-gnss.py`](overlay/usr/bin/mata-geoclue-gnss.py) |
| **Audio & Volume Control** | Working | ADSP APR + `TFA9891` speaker + Essential-PH1 ALSA UCM2 + PulseAudio `module-meego-mainvolume` & `module-dbus-protocol` (working hardware Volume Up/Down) |
| **Power & Deep Sleep** | Working | `schedutil` governor on all 8 Kryo 280 cores, `cpu-sleep` power collapse, GPU runtime PM, `CONFIG_PM_AUTOSLEEP=y` (`s2idle`), display-off SLPI sensor pause |
| **Backlight, Power & Volume** | Working | `pmi8998_wled` (`/sys/class/backlight/backlight`), `pm8941_pwrkey`, `gpio-keys`, `mce` |
| **Haptics** | Working | `pmi8998_haptics` (`FF_RUMBLE`) via `ngfd` `ffmemless` |
| **Battery & Charging** | Working | `pmi8998_fg` + `pmi8998-charger` |
| **Sensors (Auto-Rotate, ALS, Proximity)** | Working | `mata-sensord --uinput` bridges SLPI sensors into native Sailfish `sensorfwd` (`accelerometeradaptor`, `alsadaptor-evdev`, `proximityadaptor-evdev`) and pauses on display-off |
| **USB-C Networking & SSH** | Working | `a800000.usb` configfs ECM (`192.168.2.15`) + `usb-moded` + `sshd` |
| **Cameras (Rear, Front, Mono)** | Working | Native Silica [`mata-camera`](mata-camera/) app using separate-process `libcamerasrc` + Adreno 540 GPU SoftISP (`LIBCAMERA_SOFTISP_MODE=gpu`), `ak7375` manual focus slider, white LED torch toggle, and JPEG capture to Gallery |
| **Waydroid** | Working | LineageOS container + `waydroid-runner` nested compositor with working multitouch and Aurora Store |
| **VoLTE Voice Calls / Mic / Earpiece** | WIP | `org.ofono.VoiceCallManager` wired in `mata-mm2ofono.py`; internal mics/earpiece need `WCD9335` SLIMBus DT bring-up (Bluetooth headset audio path available) |
| **NFC** | WIP | Kernel probes `/sys/class/nfc/nfc0` (NXP PN80T, `PF_NFC`); needs a native `PF_NFC` adapter plugin for Sailfish `nfcd` |

---

## Flashing a Release (Non-Destructive Dual-Boot on `slot_a`)

> **Important:**
> - **Never touch `slot_b`** if you keep Android / LineageOS installed there. Only flash `boot_a`.
> - **Never write to `/dev/sda4` (`persist`).**
> - Essential PH-1's ABL does not support `fastboot boot`; always use `fastboot flash boot_a`.

1. Download `boot_sailfish.img`, `sailfish-mata-5.1.0.11.img.xz`, and `SHA256SUMS.txt` from the [Releases](https://github.com/SUPERBEAK/Sailfish_OS_Essential_PH-1_MATA/releases) page.
2. Verify checksums and decompress the rootfs image:
   ```bash
   sha256sum -c SHA256SUMS.txt
   xz -d sailfish-mata-5.1.0.11.img.xz
   ```
3. Place `sailfish-mata-5.1.0.11.img` at the root of your `userdata` partition (`/dev/sda16`) named **`sailfish.img`** (e.g., via TWRP/recovery or another Linux OS on `userdata`: `cp sailfish-mata-5.1.0.11.img /mnt/userdata/sailfish.img`).
   - Alternatively, you can flash `sailfish-mata-5.1.0.11.img` directly to a dedicated partition labeled `sailfish_root` — the initramfs checks for `/sailfish.img` on `/dev/sda16` first, then falls back to `LABEL=sailfish_root`.
4. Reboot to fastboot (`Volume Down + Power`) and flash `boot_a`:
   ```bash
   fastboot set_active a
   fastboot flash boot_a boot_sailfish.img
   fastboot reboot
   ```
5. Complete the Sailfish OS first-boot setup wizard on the phone. USB-C Ethernet SSH is available at `192.168.2.15`.

---

## Repository Layout

- [`droid-config-mata/`](droid-config-mata/) — Native Sailfish OS device adaptation (`%define native_build 1`), `patterns`, `eglfs`, `mce`, `usb-moded`, `connman`, `ngfd`, `udev`, `dconf`, and Essential-PH1 ALSA UCM2 configs.
- [`overlay/`](overlay/) — Verified system configs, systemd units (`81voltd`, `diag-router`, `rmtfs`, `tqftpserv`, `setup-bt-address`, `mata-touchd`, `mata-sensord`), udev rules, `libcamera` SoftISP tuning files, and [`mata-mm2ofono.py`](overlay/usr/bin/mata-mm2ofono.py).
- [`kickstart/Jolla-5.1.0.11-mata-aarch64.ks`](kickstart/Jolla-5.1.0.11-mata-aarch64.ks) — `mic` kickstart targeting Jolla `5.1.0.11` `aarch64` repositories.
- [`rpm/`](rpm/) — Native C daemons (`mata-touchd`, `mata-sensord`), systemd service units, and RPM specs.
- [`build_sailfish_rootfs.sh`](build_sailfish_rootfs.sh) — Builds `droid-config-mata` RPMs and generates `sailfishos-mata-5.1.0.11.tar.bz2` via Sailfish Platform SDK + `mic`.
- [`build_sailfish_image.sh`](build_sailfish_image.sh) / [`build_release_image.sh`](build_release_image.sh) — Assembles the 3.5 GB ext4 rootfs image (`LABEL=sailfish_root`).
- [`build_sailfish_bootimg.sh`](build_sailfish_bootimg.sh) — Packs `boot_sailfish.img` (`pigz -11` kernel+DTB + loop-boot initramfs).
- [`build_mesa_freedreno.sh`](build_mesa_freedreno.sh) — Cross-compiles Mesa `24.1.3` (`freedreno` + `swrast`, `<= GLIBC_2.41`).
- [`build_libcamera.sh`](build_libcamera.sh) — Cross-compiles `libcamera 0.8.0` (`simple` + GPU `softisp` + GStreamer + `v4l2-compat`).
- [`build_modemmanager.sh`](build_modemmanager.sh) — Cross-compiles `libqrtr-glib`, `libqmi`, `ModemManager 1.24.0`, and `libmata-qmi-uim-fix.so`.
- [`mata-camera/`](mata-camera/) & [`build_mata_camera.sh`](build_mata_camera.sh) — Native Sailfish OS Silica camera app using a separate-process Adreno 540 GPU SoftISP `libcamera` pipeline, `ak7375` focus control, and white LED torch toggle.
- [`build_81voltd.sh`](build_81voltd.sh) — Cross-compiles `81voltd` for Qualcomm IMS Data (`QMI_IMSDCM`).
- [`SAILFISH_PORT_PLAN.md`](SAILFISH_PORT_PLAN.md) — Phased bring-up plan and architecture notes.
