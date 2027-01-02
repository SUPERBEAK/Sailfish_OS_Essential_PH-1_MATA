#!/usr/bin/env python3
"""
mata-touch-pm.py — Essential Phone PH-1 QTC800S display power-management bridge.

Sailfish OS / Lipstick does not toggle /sys/class/drm/card0-DSI-1/dpms when
blanking the screen. This daemon listens to MCE's display_status_ind D-Bus
signal and notifies mata-touchd via SIGUSR1 (display off -> UTF_Stop + idle)
and SIGUSR2 (display on -> UTF_Start / DeInit+Init+Start), keeping the single
FastRPC session alive and never stopping SLPI (which triggers mainline
qcom_fastrpc CMA/assign_mem errors on restart).
"""

import logging
import signal
import subprocess

from gi.repository import Gio, GLib

logging.basicConfig(
    level=logging.INFO,
    format="%(asctime)s [mata-touch-pm] %(levelname)s: %(message)s",
)
log = logging.getLogger("mata-touch-pm")


class MataTouchPM:
    def __init__(self):
        self.last_state = None

    def send_sig(self, sig_name):
        subprocess.run(
            ["systemctl", "kill", "-s", sig_name, "--kill-who=main", "mata-touchd.service"],
            check=False,
        )

    def on_display_status(self, conn, sender, path, iface, sig, params, user_data):
        status = params.unpack()[0]
        if status == "off" and self.last_state != "off":
            self.last_state = "off"
            log.info("Display off -> SIGUSR1 to mata-touchd (UTF_Stop)")
            self.send_sig("SIGUSR1")
        elif status == "on" and self.last_state != "on":
            self.last_state = "on"
            log.info("Display on -> SIGUSR2 to mata-touchd (UTF_Start)")
            self.send_sig("SIGUSR2")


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
