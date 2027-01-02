#!/usr/bin/env python3
"""
mata-touch-pm.py — Essential Phone PH-1 SLPI / QTC800S power-management bridge.

Listens to Sailfish MCE's com.nokia.mce.signal.display_status_ind:
  - On display "off": cleanly stops mata-touchd, mata-sensord, and SLPI (remoteproc1)
    so s2idle never interrupts FastRPC (ERESTARTSYS 512) or fails task freezing.
  - On display "on": restarts SLPI (remoteproc1), waits for /dev/fastrpc-sdsp,
    and starts a fresh mata-touchd + mata-sensord session so touch always works on wake.
"""

import glob
import logging
import os
import signal
import subprocess
import time

from gi.repository import Gio, GLib

logging.basicConfig(
    level=logging.INFO,
    format="%(asctime)s [mata-touch-pm] %(levelname)s: %(message)s",
)
log = logging.getLogger("mata-touch-pm")


def find_slpi_remoteproc():
    for path in sorted(glob.glob("/sys/class/remoteproc/remoteproc*")):
        try:
            with open(os.path.join(path, "name"), "r") as f:
                if f.read().strip() == "slpi":
                    return path
        except Exception:
            pass
    return "/sys/class/remoteproc/remoteproc1"


def write_file(path, val):
    try:
        with open(path, "w") as f:
            f.write(val)
        return True
    except Exception as e:
        log.warning("write %s -> %s failed: %s", val, path, e)
        return False


def read_file(path):
    try:
        with open(path, "r") as f:
            return f.read().strip()
    except Exception:
        return ""


class MataTouchPM:
    def __init__(self):
        self.slpi = find_slpi_remoteproc()
        self.state_file = os.path.join(self.slpi, "state")
        self.is_off = False
        log.info("Using SLPI remoteproc at %s", self.slpi)

    def suspend_touch(self):
        if self.is_off:
            return
        self.is_off = True
        log.info("Display off -> stopping mata-touchd, mata-sensord, and SLPI")
        subprocess.run(["systemctl", "stop", "mata-touchd", "mata-sensord"], check=False)
        if read_file(self.state_file) == "running":
            write_file(self.state_file, "stop")

    def resume_touch(self):
        if not self.is_off:
            # Even if not marked off, ensure mata-touchd is running
            r = subprocess.run(["systemctl", "is-active", "--quiet", "mata-touchd"])
            if r.returncode == 0:
                return
        self.is_off = False
        log.info("Display on -> starting SLPI, mata-sensord, and mata-touchd")
        if read_file(self.state_file) != "running":
            write_file(self.state_file, "start")
        for _ in range(25):
            if os.path.exists("/dev/fastrpc-sdsp"):
                break
            time.sleep(0.2)
        subprocess.run(["systemctl", "reset-failed", "mata-touchd", "mata-sensord"], check=False)
        subprocess.run(["systemctl", "start", "mata-sensord", "mata-touchd"], check=False)

    def on_display_status(self, conn, sender, path, iface, sig, params, user_data):
        status = params.unpack()[0]
        if status == "off":
            self.suspend_touch()
        elif status == "on":
            self.resume_touch()


def main():
    pm = MataTouchPM()
    bus = Gio.bus_get_sync(Gio.BusType.SYSTEM, None)
    bus.signal_subscribe(
        "com.nokia.mce",
        "com.nokia.mce.signal",
        "display_status_ind",
        "/com/nokia/mce/signal",
        None,
        Gio.DBusSignalFlags.NONE,
        pm.on_display_status,
        None,
    )
    loop = GLib.MainLoop()
    signal.signal(signal.SIGTERM, lambda *a: loop.quit())
    signal.signal(signal.SIGINT, lambda *a: loop.quit())
    log.info("Listening for MCE display_status_ind...")
    loop.run()


if __name__ == "__main__":
    main()
