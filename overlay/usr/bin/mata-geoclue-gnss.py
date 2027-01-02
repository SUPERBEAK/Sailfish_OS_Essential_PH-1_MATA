#!/usr/bin/env python3
"""
mata-geoclue-gnss.py — Geoclue 0.12.99 GNSS provider for Sailfish OS on Essential PH-1.

Bridges ModemManager1.Modem.Location (Qualcomm QMI_LOC over QRTR) into
Sailfish OS's geoclue-master (org.freedesktop.Geoclue.Position / Velocity / Satellite).
Starts GNSS on demand when AddReference() is called and stops it when all
clients disconnect so it uses zero battery when idle.
"""

import logging
import math
import re
import signal
import sys
import time

from gi.repository import Gio, GLib

logging.basicConfig(
    level=logging.INFO,
    format="%(asctime)s [mata-geoclue-gnss] %(levelname)s: %(message)s",
)
log = logging.getLogger("mata-geoclue-gnss")

BUS_NAME = "org.freedesktop.Geoclue.Providers.MataGnss"
OBJ_PATH = "/org/freedesktop/Geoclue/Providers/MataGnss"

MM_BUS = "org.freedesktop.ModemManager1"
MM_PATH = "/org/freedesktop/ModemManager1"
MM_LOC_IFACE = "org.freedesktop.ModemManager1.Modem.Location"

# MMModemLocationSource bitmask
MM_LOC_GPS_RAW = 1 << 1   # 2
MM_LOC_GPS_NMEA = 1 << 2  # 4

# Geoclue 0.12 status & field flags
GEOCLUE_STATUS_ERROR = 0
GEOCLUE_STATUS_UNAVAILABLE = 1
GEOCLUE_STATUS_ACQUIRING = 2
GEOCLUE_STATUS_AVAILABLE = 3

GEOCLUE_POS_NONE = 0
GEOCLUE_POS_LAT = 1 << 0
GEOCLUE_POS_LON = 1 << 1
GEOCLUE_POS_ALT = 1 << 2

GEOCLUE_VEL_NONE = 0
GEOCLUE_VEL_SPEED = 1 << 0
GEOCLUE_VEL_DIRECTION = 1 << 1

GEOCLUE_ACC_DETAILED = 6

PROVIDER_XML = """
<node>
  <interface name="org.freedesktop.Geoclue">
    <method name="GetProviderInfo">
      <arg name="name" type="s" direction="out"/>
      <arg name="description" type="s" direction="out"/>
    </method>
    <method name="GetStatus">
      <arg name="status" type="i" direction="out"/>
    </method>
    <method name="SetOptions">
      <arg name="options" type="a{sv}" direction="in"/>
    </method>
    <method name="AddReference"/>
    <method name="RemoveReference"/>
    <signal name="StatusChanged">
      <arg name="status" type="i"/>
    </signal>
  </interface>
  <interface name="org.freedesktop.Geoclue.Position">
    <method name="GetPosition">
      <arg name="fields" type="i" direction="out"/>
      <arg name="timestamp" type="i" direction="out"/>
      <arg name="latitude" type="d" direction="out"/>
      <arg name="longitude" type="d" direction="out"/>
      <arg name="altitude" type="d" direction="out"/>
      <arg name="accuracy" type="(idd)" direction="out"/>
    </method>
    <signal name="PositionChanged">
      <arg name="fields" type="i"/>
      <arg name="timestamp" type="i"/>
      <arg name="latitude" type="d"/>
      <arg name="longitude" type="d"/>
      <arg name="altitude" type="d"/>
      <arg name="accuracy" type="(idd)"/>
    </signal>
  </interface>
  <interface name="org.freedesktop.Geoclue.Velocity">
    <method name="GetVelocity">
      <arg name="fields" type="i" direction="out"/>
      <arg name="timestamp" type="i" direction="out"/>
      <arg name="speed" type="d" direction="out"/>
      <arg name="direction" type="d" direction="out"/>
      <arg name="climb" type="d" direction="out"/>
    </method>
    <signal name="VelocityChanged">
      <arg name="fields" type="i"/>
      <arg name="timestamp" type="i"/>
      <arg name="speed" type="d"/>
      <arg name="direction" type="d"/>
      <arg name="climb" type="d"/>
    </signal>
  </interface>
</node>
"""


def parse_nmea_coord(val_str: str, hemi: str):
    if not val_str or not hemi:
        return None
    try:
        v = float(val_str)
        deg = int(v // 100)
        mins = v - (deg * 100)
        dec = deg + mins / 60.0
        if hemi in ("S", "W"):
            dec = -dec
        return dec
    except ValueError:
        return None


class MataGeoclueGnss:
    def __init__(self, loop):
        self.loop = loop
        self.sess_conn = None
        self.sys_conn = Gio.bus_get_sync(Gio.BusType.SYSTEM, None)
        self.refs = 0
        self.status = GEOCLUE_STATUS_UNAVAILABLE
        self.mm_modem_path = None
        self.poll_id = None

        self.pos_fields = GEOCLUE_POS_NONE
        self.pos_ts = 0
        self.lat = 0.0
        self.lon = 0.0
        self.alt = 0.0
        self.h_acc = 20.0
        self.v_acc = 30.0

        self.vel_fields = GEOCLUE_VEL_NONE
        self.speed_mps = 0.0
        self.bearing = 0.0

    def emit(self, iface, sig, sig_type, args):
        if not self.sess_conn:
            return
        try:
            self.sess_conn.emit_signal(None, OBJ_PATH, iface, sig, GLib.Variant(sig_type, args))
        except Exception as e:
            log.debug("emit %s.%s failed: %s", iface, sig, e)

    def set_status(self, new_status: int):
        if new_status != self.status:
            self.status = new_status
            self.emit("org.freedesktop.Geoclue", "StatusChanged", "(i)", (self.status,))

    def find_mm_modem(self):
        try:
            res = self.sys_conn.call_sync(
                MM_BUS, MM_PATH, "org.freedesktop.DBus.ObjectManager", "GetManagedObjects",
                None, None, Gio.DBusCallFlags.NONE, 5000, None,
            )
            for path, ifaces in res.unpack()[0].items():
                if MM_LOC_IFACE in ifaces:
                    return path
        except Exception as e:
            log.debug("MM lookup failed: %s", e)
        return None

    def start_gnss(self):
        self.mm_modem_path = self.find_mm_modem()
        if not self.mm_modem_path:
            log.warning("No ModemManager modem found for GNSS")
            self.set_status(GEOCLUE_STATUS_UNAVAILABLE)
            return
        try:
            self.sys_conn.call_sync(
                MM_BUS, self.mm_modem_path, MM_LOC_IFACE, "Setup",
                GLib.Variant("(ub)", (MM_LOC_GPS_RAW | MM_LOC_GPS_NMEA, True)),
                None, Gio.DBusCallFlags.NONE, 10000, None,
            )
            log.info("Enabled GNSS (GPS_RAW + GPS_NMEA) on %s", self.mm_modem_path)
            self.set_status(GEOCLUE_STATUS_ACQUIRING)
            if not self.poll_id:
                self.poll_id = GLib.timeout_add_seconds(1, self.poll_location)
        except Exception as e:
            log.warning("ModemManager Location.Setup failed: %s", e)
            self.set_status(GEOCLUE_STATUS_ERROR)

    def stop_gnss(self):
        if self.poll_id:
            GLib.source_remove(self.poll_id)
            self.poll_id = None
        if self.mm_modem_path:
            try:
                self.sys_conn.call_sync(
                    MM_BUS, self.mm_modem_path, MM_LOC_IFACE, "Setup",
                    GLib.Variant("(ub)", (0, False)),
                    None, Gio.DBusCallFlags.NONE, 5000, None,
                )
                log.info("Stopped GNSS on %s", self.mm_modem_path)
            except Exception as e:
                log.debug("Location.Setup(0) warning: %s", e)
        self.set_status(GEOCLUE_STATUS_UNAVAILABLE)

    def poll_location(self):
        if self.refs <= 0 or not self.mm_modem_path:
            return False
        try:
            res = self.sys_conn.call_sync(
                MM_BUS, self.mm_modem_path, MM_LOC_IFACE, "GetLocation",
                None, None, Gio.DBusCallFlags.NONE, 5000, None,
            )
            locs = res.unpack()[0]
            updated = False
            fields = GEOCLUE_POS_NONE

            if MM_LOC_GPS_RAW in locs:
                raw = locs[MM_LOC_GPS_RAW]
                lat = raw.get("latitude")
                lon = raw.get("longitude")
                alt = raw.get("altitude")
                if lat is not None and lon is not None and not (math.isnan(lat) or math.isnan(lon)):
                    self.lat = float(lat)
                    self.lon = float(lon)
                    fields |= GEOCLUE_POS_LAT | GEOCLUE_POS_LON
                    updated = True
                if alt is not None and not math.isnan(alt):
                    self.alt = float(alt)
                    fields |= GEOCLUE_POS_ALT

            if MM_LOC_GPS_NMEA in locs:
                nmea = str(locs[MM_LOC_GPS_NMEA])
                for line in nmea.splitlines():
                    parts = line.split(",")
                    if line.startswith(("$GPGGA", "$GNGGA")) and len(parts) >= 10:
                        fix_q = parts[6]
                        if fix_q and fix_q != "0":
                            la = parse_nmea_coord(parts[2], parts[3])
                            lo = parse_nmea_coord(parts[4], parts[5])
                            if la is not None and lo is not None:
                                self.lat, self.lon = la, lo
                                fields |= GEOCLUE_POS_LAT | GEOCLUE_POS_LON
                                updated = True
                            if parts[8]:
                                try:
                                    self.h_acc = max(3.0, float(parts[8]) * 5.0)
                                except ValueError:
                                    pass
                            if parts[9]:
                                try:
                                    self.alt = float(parts[9])
                                    fields |= GEOCLUE_POS_ALT
                                except ValueError:
                                    pass
                    elif line.startswith(("$GPRMC", "$GNRMC")) and len(parts) >= 9 and parts[2] == "A":
                        if parts[7]:
                            try:
                                self.speed_mps = float(parts[7]) * 0.514444
                                self.vel_fields |= GEOCLUE_VEL_SPEED
                            except ValueError:
                                pass
                        if parts[8]:
                            try:
                                self.bearing = float(parts[8])
                                self.vel_fields |= GEOCLUE_VEL_DIRECTION
                            except ValueError:
                                pass

            if updated:
                self.pos_fields = fields
                self.pos_ts = int(time.time())
                self.set_status(GEOCLUE_STATUS_AVAILABLE)
                self.emit(
                    "org.freedesktop.Geoclue.Position", "PositionChanged",
                    "(iitddd(idd))",
                    (self.pos_fields, self.pos_ts, self.lat, self.lon, self.alt,
                     (GEOCLUE_ACC_DETAILED, self.h_acc, self.v_acc)),
                )
                if self.vel_fields:
                    self.emit(
                        "org.freedesktop.Geoclue.Velocity", "VelocityChanged",
                        "(iitddd)",
                        (self.vel_fields, self.pos_ts, self.speed_mps, self.bearing, 0.0),
                    )
        except Exception as e:
            log.debug("poll_location warning: %s", e)
        return True

    def handle_call(self, conn, sender, path, iface, method, params, inv):
        if iface == "org.freedesktop.Geoclue":
            if method == "GetProviderInfo":
                inv.return_value(GLib.Variant("(ss)", ("Mata GNSS", "Essential PH-1 Qualcomm QMI_LOC GNSS provider")))
            elif method == "GetStatus":
                inv.return_value(GLib.Variant("(i)", (self.status,)))
            elif method == "SetOptions":
                inv.return_value(None)
            elif method == "AddReference":
                self.refs += 1
                if self.refs == 1:
                    self.start_gnss()
                inv.return_value(None)
            elif method == "RemoveReference":
                self.refs = max(0, self.refs - 1)
                if self.refs == 0:
                    self.stop_gnss()
                inv.return_value(None)
            return

        if iface == "org.freedesktop.Geoclue.Position":
            if method == "GetPosition":
                inv.return_value(GLib.Variant(
                    "(iitddd(idd))",
                    (self.pos_fields, self.pos_ts, self.lat, self.lon, self.alt,
                     (GEOCLUE_ACC_DETAILED, self.h_acc, self.v_acc)),
                ))
                return

        if iface == "org.freedesktop.Geoclue.Velocity":
            if method == "GetVelocity":
                inv.return_value(GLib.Variant(
                    "(iitddd)",
                    (self.vel_fields, self.pos_ts, self.speed_mps, self.bearing, 0.0),
                ))
                return

        inv.return_dbus_error("org.freedesktop.Geoclue.Error.NotImplemented", f"Unknown {iface}.{method}")

    def on_bus_acquired(self, conn, name):
        self.sess_conn = conn
        info = Gio.DBusNodeInfo.new_for_xml(PROVIDER_XML)
        for iface_info in info.interfaces:
            conn.register_object(OBJ_PATH, iface_info, self.handle_call, None, None)

    def on_name_acquired(self, conn, name):
        log.info("Registered Geoclue GNSS provider: %s", name)

    def on_name_lost(self, conn, name):
        self.stop_gnss()
        self.loop.quit()


def main():
    loop = GLib.MainLoop()
    prov = MataGeoclueGnss(loop)
    signal.signal(signal.SIGTERM, lambda *a: (prov.stop_gnss(), loop.quit()))
    signal.signal(signal.SIGINT, lambda *a: (prov.stop_gnss(), loop.quit()))
    Gio.bus_own_name(
        Gio.BusType.SESSION,
        BUS_NAME,
        Gio.BusNameOwnerFlags.NONE,
        prov.on_bus_acquired,
        prov.on_name_acquired,
        prov.on_name_lost,
    )
    loop.run()


if __name__ == "__main__":
    main()
