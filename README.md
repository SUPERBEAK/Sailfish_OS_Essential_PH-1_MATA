# Sailfish OS 5.1.0.11 (Pispala) — Essential Phone PH-1 (`essential-mata`)

Pure mainline Linux (`6.12.123` LTS, `aarch64`) port of **Sailfish OS `5.1.0.11` (Pispala)** for the **Essential Phone PH-1 (`essential-mata`, Qualcomm Snapdragon 835 / `msm8998`)** — **no `libhybris`**.

> **Companion Kernel Repo:** [SUPERBEAK/Linux-6.1.2.123-Essential-Phone-MATA](https://github.com/SUPERBEAK/Linux-6.1.2.123-Essential-Phone-MATA)

---

## Hardware Status

| Subsystem | Status | Notes |
| :--- | :--- | :--- |
| **Mainline Kernel** | Working | Linux `6.12.123` (`Image.pigz-dtb` ≤ `6,983,680` B ABL limit) |
| **Display & Compositor** | Working | 1312×2560 @ 60 Hz DSC (`msm_dpu` + `NT35597`) + Lipstick `eglfs_kms` (`2.0×` Silica + `z2.0` icons) |
| **GPU Acceleration** | Working | Adreno 540 (`FD540`) hardware GLES via custom Mesa `24.1.3` (`freedreno`, `msm_dri.so`) |
| **Touchscreen** | Working | QTC800S SLPI multitouch via `mata-touchd` (`/dev/fastrpc-sdsp` → `/dev/uinput`) |
| **Wi-Fi (`wlan0`)** | Working | WCN3990 (`ath10k_snoc`) + `rmtfs` + `tqftpserv` + `connman` / `wpa_supplicant` |
| **Audio (Speaker)** | Working | ADSP APR + `TFA9891` + Essential-PH1 ALSA UCM2 + PulseAudio |
| **Backlight, Power & Volume** | Working | `pmi8998_wled` (`/sys/class/backlight/backlight`), `pm8941_pwrkey`, `gpio-keys`, `mce` |
| **Haptics** | Working | `pmi8998_haptics` (`FF_RUMBLE`) via `ngfd` `ffmemless` |
| **Battery & Charging** | Working | `pmi8998_fg` + `pmi8998-charger` |
| **Sensors** | Working | `mata-sensord` (9 SLPI sensors: Accel, Gyro, Mag, Pressure, Prox/ALS, RGB, Humidity, UV, Hall) |
| **USB-C Networking & SSH** | Working | `a800000.usb` configfs ECM (`192.168.2.15`) + `usb-moded` + `sshd` |
| **Bluetooth & NFC** | Probed | `hci0` (WCN3990) and `nfc0` (NXP PN80T) probed — integration WIP |
| **Cellular (4G LTE + SMS)** | WIP | MPSS (`4080000.remoteproc`) + `rmnet_ipa0` up — `ofono` integration next |
| **Cameras** | WIP | `imx258` / `imx268` / `ak7375` — `libcamera` / GStreamer integration pending |

---

## Repository Layout

- [`droid-config-mata/`](droid-config-mata/) — Native Sailfish OS device adaptation (`%define native_build 1`), `patterns`, `eglfs`, `mce`, `usb-moded`, `connman`, `ngfd`, `udev`, `dconf`, and Essential-PH1 ALSA UCM2 configs.
- [`kickstart/Jolla-5.1.0.11-mata-aarch64.ks`](kickstart/Jolla-5.1.0.11-mata-aarch64.ks) — `mic` kickstart targeting Jolla `5.1.0.11` `aarch64` repositories.
- [`rpm/`](rpm/) — Native C daemons (`mata-touchd`, `mata-sensord`), systemd service units, and RPM specs.
- [`build_sailfish_rootfs.sh`](build_sailfish_rootfs.sh) — Builds `droid-config-mata` RPMs and generates `sailfishos-mata-5.1.0.11.tar.bz2` via Sailfish Platform SDK + `mic` (no legacy 32-bit `sb2` required).
- [`build_sailfish_image.sh`](build_sailfish_image.sh) — Assembles a 3.5 GB ext4 rootfs image (`LABEL=sailfish_root`) with mainline kernel modules, local firmware (user-supplied, not included), `mata-touchd`, and USB-C SSH config.
- [`build_sailfish_bootimg.sh`](build_sailfish_bootimg.sh) — Packs `boot_sailfish.img` (`pigz -11` kernel+DTB + minimal busybox loop-boot initramfs supporting non-destructive `/sailfish.img` dual-boot on `boot_a`).
- [`build_mesa_freedreno.sh`](build_mesa_freedreno.sh) — Cross-compiles Mesa `24.1.3` (`freedreno` + `swrast`) against the Sailfish `5.1.0.11` `aarch64` devel sysroot.
- [`SAILFISH_PORT_PLAN.md`](SAILFISH_PORT_PLAN.md) — Phased bring-up plan and architecture notes.

---

## Notes

- **No proprietary firmware blobs** are included in this repository; supply your own Essential PH-1 firmware files locally before running `build_sailfish_image.sh`.
- **Non-destructive dual-boot:** `boot_sailfish.img` supports loop-mounting `/sailfish.img` from `/dev/sda16` (`userdata`), keeping existing OS installations and `slot_b` completely untouched.
