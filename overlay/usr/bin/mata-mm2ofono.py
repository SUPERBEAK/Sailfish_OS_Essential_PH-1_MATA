#!/usr/bin/env python3
"""
mata-mm2ofono.py — ModemManager 1.x -> Sailfish OS (org.ofono + org.nemomobile.ofono) bridge.

Uses Gio/GLib GDBus directly so multiple org.ofono.* interfaces on /mata0
(all having GetProperties / SetProperty / PropertyChanged) are exported cleanly
with full D-Bus introspection XML.
"""

import json
import logging
import os
import signal
import socket
import struct
import sys
from datetime import datetime, timezone

from gi.repository import Gio, GLib

logging.basicConfig(
    level=logging.INFO,
    format="%(asctime)s [mata-mm2ofono] %(levelname)s: %(message)s",
)
log = logging.getLogger("mata-mm2ofono")

MM_BUS = "org.freedesktop.ModemManager1"
MM_PATH = "/org/freedesktop/ModemManager1"
MM_MODEM_IFACE = "org.freedesktop.ModemManager1.Modem"
MM_3GPP_IFACE = "org.freedesktop.ModemManager1.Modem.Modem3gpp"
MM_SIMPLE_IFACE = "org.freedesktop.ModemManager1.Modem.Simple"
MM_MSG_IFACE = "org.freedesktop.ModemManager1.Modem.Messaging"
MM_VOICE_IFACE = "org.freedesktop.ModemManager1.Modem.Voice"
MM_CALL_IFACE = "org.freedesktop.ModemManager1.Call"
MM_SIM_IFACE = "org.freedesktop.ModemManager1.Sim"
MM_BEARER_IFACE = "org.freedesktop.ModemManager1.Bearer"
MM_SMS_IFACE = "org.freedesktop.ModemManager1.Sms"

MODEM_PATH = "/mata0"
CTX_PATH = "/mata0/context1"
CTX_STATE_FILE = "/var/lib/ofono/mata-context.json"

DEFAULT_APNS = {
    "311480": "vzwinternet",        # Verizon US
    "310260": "fast.t-mobile.com",  # T-Mobile US
    "310410": "nxtgenphone",        # AT&T US
    "310120": "n.ispsn",            # Sprint US
    "311490": "internet",           # Dish / Boost
}

ROOT_XML = """
<node>
  <interface name="org.ofono.Manager">
    <method name="GetModems">
      <arg name="modems" type="a(oa{sv})" direction="out"/>
    </method>
    <signal name="ModemAdded">
      <arg name="path" type="o"/>
      <arg name="properties" type="a{sv}"/>
    </signal>
    <signal name="ModemRemoved">
      <arg name="path" type="o"/>
    </signal>
  </interface>
  <interface name="org.nemomobile.ofono.ModemManager">
    <method name="GetAll">
      <arg name="version" type="i" direction="out"/>
      <arg name="availableModems" type="ao" direction="out"/>
      <arg name="enabledModems" type="ao" direction="out"/>
      <arg name="defaultDataSim" type="s" direction="out"/>
      <arg name="defaultVoiceSim" type="s" direction="out"/>
      <arg name="defaultDataModem" type="s" direction="out"/>
      <arg name="defaultVoiceModem" type="s" direction="out"/>
    </method>
    <method name="GetAll2">
      <arg name="version" type="i" direction="out"/>
      <arg name="availableModems" type="ao" direction="out"/>
      <arg name="enabledModems" type="ao" direction="out"/>
      <arg name="defaultDataSim" type="s" direction="out"/>
      <arg name="defaultVoiceSim" type="s" direction="out"/>
      <arg name="defaultDataModem" type="s" direction="out"/>
      <arg name="defaultVoiceModem" type="s" direction="out"/>
      <arg name="presentSims" type="ab" direction="out"/>
    </method>
    <method name="GetAll3">
      <arg name="version" type="i" direction="out"/>
      <arg name="availableModems" type="ao" direction="out"/>
      <arg name="enabledModems" type="ao" direction="out"/>
      <arg name="defaultDataSim" type="s" direction="out"/>
      <arg name="defaultVoiceSim" type="s" direction="out"/>
      <arg name="defaultDataModem" type="s" direction="out"/>
      <arg name="defaultVoiceModem" type="s" direction="out"/>
      <arg name="presentSims" type="ab" direction="out"/>
      <arg name="imei" type="as" direction="out"/>
    </method>
    <method name="GetAll4">
      <arg name="version" type="i" direction="out"/>
      <arg name="availableModems" type="ao" direction="out"/>
      <arg name="enabledModems" type="ao" direction="out"/>
      <arg name="defaultDataSim" type="s" direction="out"/>
      <arg name="defaultVoiceSim" type="s" direction="out"/>
      <arg name="defaultDataModem" type="s" direction="out"/>
      <arg name="defaultVoiceModem" type="s" direction="out"/>
      <arg name="presentSims" type="ab" direction="out"/>
      <arg name="imei" type="as" direction="out"/>
      <arg name="mmsSim" type="s" direction="out"/>
      <arg name="mmsModem" type="s" direction="out"/>
    </method>
    <method name="GetAll5">
      <arg name="version" type="i" direction="out"/>
      <arg name="availableModems" type="ao" direction="out"/>
      <arg name="enabledModems" type="ao" direction="out"/>
      <arg name="defaultDataSim" type="s" direction="out"/>
      <arg name="defaultVoiceSim" type="s" direction="out"/>
      <arg name="defaultDataModem" type="s" direction="out"/>
      <arg name="defaultVoiceModem" type="s" direction="out"/>
      <arg name="presentSims" type="ab" direction="out"/>
      <arg name="imei" type="as" direction="out"/>
      <arg name="mmsSim" type="s" direction="out"/>
      <arg name="mmsModem" type="s" direction="out"/>
      <arg name="ready" type="b" direction="out"/>
    </method>
    <method name="GetAll6">
      <arg name="version" type="i" direction="out"/>
      <arg name="availableModems" type="ao" direction="out"/>
      <arg name="enabledModems" type="ao" direction="out"/>
      <arg name="defaultDataSim" type="s" direction="out"/>
      <arg name="defaultVoiceSim" type="s" direction="out"/>
      <arg name="defaultDataModem" type="s" direction="out"/>
      <arg name="defaultVoiceModem" type="s" direction="out"/>
      <arg name="presentSims" type="ab" direction="out"/>
      <arg name="imei" type="as" direction="out"/>
      <arg name="mmsSim" type="s" direction="out"/>
      <arg name="mmsModem" type="s" direction="out"/>
      <arg name="ready" type="b" direction="out"/>
      <arg name="modemErrors" type="aa(si)" direction="out"/>
    </method>
    <method name="GetAll7">
      <arg name="version" type="i" direction="out"/>
      <arg name="availableModems" type="ao" direction="out"/>
      <arg name="enabledModems" type="ao" direction="out"/>
      <arg name="defaultDataSim" type="s" direction="out"/>
      <arg name="defaultVoiceSim" type="s" direction="out"/>
      <arg name="defaultDataModem" type="s" direction="out"/>
      <arg name="defaultVoiceModem" type="s" direction="out"/>
      <arg name="presentSims" type="ab" direction="out"/>
      <arg name="imei" type="as" direction="out"/>
      <arg name="mmsSim" type="s" direction="out"/>
      <arg name="mmsModem" type="s" direction="out"/>
      <arg name="ready" type="b" direction="out"/>
      <arg name="modemErrors" type="aa(si)" direction="out"/>
      <arg name="imeisv" type="as" direction="out"/>
    </method>
    <method name="GetAll8">
      <arg name="version" type="i" direction="out"/>
      <arg name="availableModems" type="ao" direction="out"/>
      <arg name="enabledModems" type="ao" direction="out"/>
      <arg name="defaultDataSim" type="s" direction="out"/>
      <arg name="defaultVoiceSim" type="s" direction="out"/>
      <arg name="defaultDataModem" type="s" direction="out"/>
      <arg name="defaultVoiceModem" type="s" direction="out"/>
      <arg name="presentSims" type="ab" direction="out"/>
      <arg name="imei" type="as" direction="out"/>
      <arg name="mmsSim" type="s" direction="out"/>
      <arg name="mmsModem" type="s" direction="out"/>
      <arg name="ready" type="b" direction="out"/>
      <arg name="modemErrors" type="aa(si)" direction="out"/>
      <arg name="imeisv" type="as" direction="out"/>
      <arg name="errors" type="a(si)" direction="out"/>
    </method>
    <method name="GetInterfaceVersion"><arg name="version" type="i" direction="out"/></method>
    <method name="GetAvailableModems"><arg name="availableModems" type="ao" direction="out"/></method>
    <method name="GetEnabledModems"><arg name="enabledModems" type="ao" direction="out"/></method>
    <method name="GetPresentSims"><arg name="presentSims" type="ab" direction="out"/></method>
    <method name="GetIMEI"><arg name="imei" type="as" direction="out"/></method>
    <method name="GetIMEISV"><arg name="imeisv" type="as" direction="out"/></method>
    <method name="GetDefaultDataSim"><arg name="defaultDataSim" type="s" direction="out"/></method>
    <method name="GetDefaultVoiceSim"><arg name="defaultVoiceSim" type="s" direction="out"/></method>
    <method name="GetMmsSim"><arg name="mmsSim" type="s" direction="out"/></method>
    <method name="GetDefaultDataModem"><arg name="defaultDataModem" type="s" direction="out"/></method>
    <method name="GetDefaultVoiceModem"><arg name="defaultVoiceModem" type="s" direction="out"/></method>
    <method name="GetMmsModem"><arg name="mmsModem" type="s" direction="out"/></method>
    <method name="GetReady"><arg name="ready" type="b" direction="out"/></method>
    <method name="GetModemErrors"><arg name="modemErrors" type="aa(si)" direction="out"/></method>
    <method name="GetErrors"><arg name="errors" type="a(si)" direction="out"/></method>
    <method name="SetEnabledModems"><arg name="modems" type="ao" direction="in"/></method>
    <method name="SetDefaultDataSim"><arg name="imsi" type="s" direction="in"/></method>
    <method name="SetDefaultVoiceSim"><arg name="imsi" type="s" direction="in"/></method>
    <method name="SetMmsSim"><arg name="imsi" type="s" direction="in"/></method>
    <signal name="EnabledModemsChanged"><arg name="enabledModems" type="ao"/></signal>
    <signal name="PresentSimsChanged"><arg name="index" type="i"/><arg name="present" type="b"/></signal>
    <signal name="DefaultDataSimChanged"><arg name="defaultDataSim" type="s"/></signal>
    <signal name="DefaultVoiceSimChanged"><arg name="defaultVoiceSim" type="s"/></signal>
    <signal name="DefaultDataModemChanged"><arg name="defaultDataModem" type="s"/></signal>
    <signal name="DefaultVoiceModemChanged"><arg name="defaultVoiceModem" type="s"/></signal>
    <signal name="MmsSimChanged"><arg name="mmsSim" type="s"/></signal>
    <signal name="MmsModemChanged"><arg name="mmsModem" type="s"/></signal>
    <signal name="ReadyChanged"><arg name="ready" type="b"/></signal>
  </interface>
</node>
"""

MODEM_XML = """
<node>
  <interface name="org.ofono.Modem">
    <method name="GetProperties"><arg name="properties" type="a{sv}" direction="out"/></method>
    <method name="SetProperty"><arg name="property" type="s" direction="in"/><arg name="value" type="v" direction="in"/></method>
    <signal name="PropertyChanged"><arg name="name" type="s"/><arg name="value" type="v"/></signal>
  </interface>
  <interface name="org.ofono.SimManager">
    <method name="GetProperties"><arg name="properties" type="a{sv}" direction="out"/></method>
    <method name="SetProperty"><arg name="property" type="s" direction="in"/><arg name="value" type="v" direction="in"/></method>
    <signal name="PropertyChanged"><arg name="name" type="s"/><arg name="value" type="v"/></signal>
  </interface>
  <interface name="org.nemomobile.ofono.SimInfo">
    <method name="GetInterfaceVersion"><arg name="version" type="i" direction="out"/></method>
    <method name="GetCardIdentifier"><arg name="iccid" type="s" direction="out"/></method>
    <method name="GetSubscriberIdentity"><arg name="imsi" type="s" direction="out"/></method>
    <method name="GetServiceProviderName"><arg name="spn" type="s" direction="out"/></method>
    <method name="GetAll">
      <arg name="version" type="i" direction="out"/>
      <arg name="iccid" type="s" direction="out"/>
      <arg name="imsi" type="s" direction="out"/>
      <arg name="spn" type="s" direction="out"/>
    </method>
    <signal name="CardIdentifierChanged"><arg name="iccid" type="s"/></signal>
    <signal name="SubscriberIdentityChanged"><arg name="imsi" type="s"/></signal>
    <signal name="ServiceProviderNameChanged"><arg name="spn" type="s"/></signal>
  </interface>
  <interface name="org.ofono.NetworkRegistration">
    <method name="GetProperties"><arg name="properties" type="a{sv}" direction="out"/></method>
    <method name="Register"/>
    <method name="GetOperators"><arg name="operators" type="a(oa{sv})" direction="out"/></method>
    <method name="Scan"><arg name="operators" type="a(oa{sv})" direction="out"/></method>
    <signal name="PropertyChanged"><arg name="name" type="s"/><arg name="value" type="v"/></signal>
  </interface>
  <interface name="org.ofono.RadioSettings">
    <method name="GetProperties"><arg name="properties" type="a{sv}" direction="out"/></method>
    <method name="SetProperty"><arg name="property" type="s" direction="in"/><arg name="value" type="v" direction="in"/></method>
    <signal name="PropertyChanged"><arg name="name" type="s"/><arg name="value" type="v"/></signal>
  </interface>
  <interface name="org.ofono.ConnectionManager">
    <method name="GetProperties"><arg name="properties" type="a{sv}" direction="out"/></method>
    <method name="SetProperty"><arg name="property" type="s" direction="in"/><arg name="value" type="v" direction="in"/></method>
    <method name="GetContexts"><arg name="contexts" type="a(oa{sv})" direction="out"/></method>
    <method name="AddContext"><arg name="type" type="s" direction="in"/><arg name="path" type="o" direction="out"/></method>
    <method name="RemoveContext"><arg name="path" type="o" direction="in"/></method>
    <method name="DeactivateAll"/>
    <method name="ResetContexts"/>
    <signal name="PropertyChanged"><arg name="name" type="s"/><arg name="value" type="v"/></signal>
    <signal name="ContextAdded"><arg name="path" type="o"/><arg name="properties" type="a{sv}"/></signal>
    <signal name="ContextRemoved"><arg name="path" type="o"/></signal>
  </interface>
  <interface name="org.ofono.MessageManager">
    <method name="GetProperties"><arg name="properties" type="a{sv}" direction="out"/></method>
    <method name="SetProperty"><arg name="property" type="s" direction="in"/><arg name="value" type="v" direction="in"/></method>
    <method name="SendMessage"><arg name="to" type="s" direction="in"/><arg name="text" type="s" direction="in"/><arg name="path" type="o" direction="out"/></method>
    <method name="GetMessages"><arg name="messages" type="a(oa{sv})" direction="out"/></method>
    <signal name="PropertyChanged"><arg name="name" type="s"/><arg name="value" type="v"/></signal>
    <signal name="IncomingMessage"><arg name="message" type="s"/><arg name="info" type="a{sv}"/></signal>
  </interface>
  <interface name="org.ofono.VoiceCallManager">
    <method name="GetProperties"><arg name="properties" type="a{sv}" direction="out"/></method>
    <method name="GetCalls"><arg name="calls" type="a(oa{sv})" direction="out"/></method>
    <method name="Dial"><arg name="number" type="s" direction="in"/><arg name="hide_callerid" type="s" direction="in"/><arg name="path" type="o" direction="out"/></method>
    <method name="HangupAll"/>
    <signal name="PropertyChanged"><arg name="name" type="s"/><arg name="value" type="v"/></signal>
    <signal name="CallAdded"><arg name="path" type="o"/><arg name="properties" type="a{sv}"/></signal>
    <signal name="CallRemoved"><arg name="path" type="o"/></signal>
  </interface>
</node>
"""

CTX_XML = """
<node>
  <interface name="org.ofono.ConnectionContext">
    <method name="GetProperties"><arg name="properties" type="a{sv}" direction="out"/></method>
    <method name="SetProperty"><arg name="property" type="s" direction="in"/><arg name="value" type="v" direction="in"/></method>
    <signal name="PropertyChanged"><arg name="name" type="s"/><arg name="value" type="v"/></signal>
  </interface>
</node>
"""

CALL_XML = """
<node>
  <interface name="org.ofono.VoiceCall">
    <method name="GetProperties"><arg name="properties" type="a{sv}" direction="out"/></method>
    <method name="Answer"/>
    <method name="Hangup"/>
    <signal name="PropertyChanged"><arg name="name" type="s"/><arg name="value" type="v"/></signal>
    <signal name="DisconnectReason"><arg name="reason" type="s"/></signal>
  </interface>
</node>
"""


def mm_call_state_to_ofono(state: int) -> str:
    # MMCallState: 0=UNKNOWN, 1=DIALING, 2=RINGING_OUT, 3=RINGING_IN, 4=ACTIVE, 5=HELD, 6=WAITING, 7=TERMINATED
    return {
        1: "dialing",
        2: "alerting",
        3: "incoming",
        4: "active",
        5: "held",
        6: "waiting",
        7: "disconnected",
    }.get(int(state), "disconnected")


def prefix_to_netmask(prefix: int) -> str:
    if prefix < 0 or prefix > 32:
        return "255.255.255.0"
    mask = (0xFFFFFFFF << (32 - prefix)) & 0xFFFFFFFF
    return socket.inet_ntoa(struct.pack("!I", mask))


def mm_access_tech_to_ofono(bitmask: int) -> str:
    if bitmask & (1 << 15):
        return "nr"
    if bitmask & (1 << 14):
        return "lte"
    if bitmask & ((1 << 6) | (1 << 7) | (1 << 8)):
        return "hspa"
    if bitmask & (1 << 5):
        return "umts"
    if bitmask & (1 << 4):
        return "edge"
    if bitmask & ((1 << 1) | (1 << 2) | (1 << 3)):
        return "gsm"
    return "lte"


def mm_reg_state_to_ofono(state: int) -> str:
    return {
        0: "unregistered",
        1: "registered",
        2: "searching",
        3: "denied",
        4: "unknown",
        5: "roaming",
        6: "registered",
        7: "roaming",
    }.get(int(state), "unregistered")


def v_str(s: str):
    return GLib.Variant("s", str(s))


def v_bool(b: bool):
    return GLib.Variant("b", bool(b))


def v_byte(n: int):
    return GLib.Variant("y", max(0, min(255, int(n))))


def v_as(lst):
    return GLib.Variant("as", [str(x) for x in lst])


def v_dict_sv(d: dict):
    return GLib.Variant("a{sv}", d)


class MataMM2Ofono:
    def __init__(self):
        self.conn = None
        self.mm_modem_path = None
        self.modem_registered = False

        # Modem state
        self.powered = True
        self.online = False
        self.manufacturer = "QUALCOMM INCORPORATED"
        self.model = "Essential PH-1"
        self.revision = "2.0.c4-M2.0.10"
        self.serial = ""

        # SIM state
        self.sim_present = False
        self.imsi = ""
        self.iccid = ""
        self.mcc = ""
        self.mnc = ""
        self.spn = ""
        self.own_numbers = []

        # Netreg state
        self.reg_status = "unregistered"
        self.operator_name = ""
        self.technology = "lte"
        self.strength = 0

        # GPRS / Context state
        self.gprs_powered = True
        self.gprs_attached = False
        self.roaming_allowed = True
        self.ctx_name = "Internet"
        self.ctx_apn = ""
        self.ctx_user = ""
        self.ctx_pass = ""
        self.ctx_proto = "ip"
        self.ctx_active = False
        self.ctx_settings = {}
        self.ctx_bearer_path = None
        self._load_ctx_state()

        # SMS & Voice call tracking
        self.seen_sms = set()
        self.sms_sub_id = None
        self.sent_msg_counter = 0
        self.calls = {}  # ofono_path -> {"mm_path": str, "reg_id": int, "number": str, "state": str}
        self.call_counter = 0
        self.failed_recovery_tried = False

    def _load_ctx_state(self):
        try:
            if os.path.exists(CTX_STATE_FILE):
                with open(CTX_STATE_FILE, "r") as f:
                    d = json.load(f)
                self.ctx_apn = d.get("apn", self.ctx_apn)
                self.ctx_user = d.get("username", self.ctx_user)
                self.ctx_pass = d.get("password", self.ctx_pass)
                self.ctx_name = d.get("name", self.ctx_name)
                self.ctx_proto = d.get("protocol", self.ctx_proto)
        except Exception as e:
            log.warning("Failed loading context state: %s", e)

    def _save_ctx_state(self):
        try:
            os.makedirs(os.path.dirname(CTX_STATE_FILE), exist_ok=True)
            with open(CTX_STATE_FILE, "w") as f:
                json.dump({
                    "apn": self.ctx_apn,
                    "username": self.ctx_user,
                    "password": self.ctx_pass,
                    "name": self.ctx_name,
                    "protocol": self.ctx_proto,
                }, f)
        except Exception as e:
            log.warning("Failed saving context state: %s", e)

    def emit(self, path, iface, sig, sig_type, args):
        if not self.conn:
            return
        try:
            self.conn.emit_signal(None, path, iface, sig, GLib.Variant(sig_type, args))
        except Exception as e:
            log.debug("emit %s.%s failed: %s", iface, sig, e)

    def emit_prop(self, path, iface, name, val_variant):
        self.emit(path, iface, "PropertyChanged", "(sv)", (name, val_variant))

    # --- Property dicts ---
    def get_interfaces(self):
        ifaces = [
            "org.ofono.SimManager",
            "org.nemomobile.ofono.SimInfo",
            "org.ofono.RadioSettings",
            "org.ofono.VoiceCallManager",
        ]
        if self.sim_present:
            ifaces.extend([
                "org.ofono.NetworkRegistration",
                "org.ofono.ConnectionManager",
                "org.ofono.MessageManager",
            ])
        return ifaces

    def get_features(self):
        feats = ["sim", "rat"]
        if self.sim_present:
            feats.extend(["net", "gprs", "sms"])
        return feats

    def modem_props(self):
        return {
            "Powered": v_bool(self.powered),
            "Online": v_bool(self.online),
            "Lockdown": v_bool(False),
            "Emergency": v_bool(False),
            "Manufacturer": v_str(self.manufacturer),
            "Model": v_str(self.model),
            "Revision": v_str(self.revision),
            "Serial": v_str(self.serial),
            "Type": v_str("hardware"),
            "Interfaces": v_as(self.get_interfaces()),
            "Features": v_as(self.get_features()),
        }

    def sim_props(self):
        return {
            "Present": v_bool(self.sim_present),
            "SubscriberIdentity": v_str(self.imsi),
            "CardIdentifier": v_str(self.iccid),
            "MobileCountryCode": v_str(self.mcc),
            "MobileNetworkCode": v_str(self.mnc),
            "SubscriberNumbers": v_as(self.own_numbers),
            "ServiceProviderName": v_str(self.spn or self.operator_name),
            "PinRequired": v_str("none"),
            "LockedPins": v_as([]),
            "Retries": GLib.Variant("a{sy}", {"pin": 3, "puk": 10, "pin2": 3, "puk2": 10}),
            "FixedDialing": v_bool(False),
            "BarredDialing": v_bool(False),
            "PreferredLanguages": v_as(["en"]),
        }

    def netreg_props(self):
        return {
            "Mode": v_str("auto"),
            "Status": v_str(self.reg_status),
            "Name": v_str(self.operator_name or self.spn),
            "MobileCountryCode": v_str(self.mcc),
            "MobileNetworkCode": v_str(self.mnc),
            "Technology": v_str(self.technology),
            "Strength": v_byte(self.strength),
        }

    def radio_props(self):
        return {
            "TechnologyPreference": v_str("lte"),
            "AvailableTechnologies": v_as(["gsm", "umts", "lte"]),
            "FastDormancy": v_bool(False),
        }

    def connmgr_props(self):
        return {
            "Attached": v_bool(self.gprs_attached),
            "Bearer": v_str(self.technology),
            "Powered": v_bool(self.gprs_powered),
            "RoamingAllowed": v_bool(self.roaming_allowed),
            "Suspended": v_bool(False),
        }

    def ctx_props(self):
        return {
            "Name": v_str(self.ctx_name),
            "Active": v_bool(self.ctx_active),
            "Type": v_str("internet"),
            "Protocol": v_str(self.ctx_proto),
            "AccessPointName": v_str(self.ctx_apn),
            "Username": v_str(self.ctx_user),
            "Password": v_str(self.ctx_pass),
            "AuthenticationMethod": v_str("chap"),
            "Settings": v_dict_sv(self.ctx_settings),
            "IPv6.Settings": v_dict_sv({}),
        }

    def msgmgr_props(self):
        return {
            "UseDeliveryReports": v_bool(False),
            "Bearer": v_str("ps-preferred"),
            "Alphabet": v_str("default"),
            "ServiceCenterAddress": v_str(""),
        }

    def vcmgr_props(self):
        return {
            "EmergencyNumbers": v_as(["911", "112"]),
        }

    # --- ModemManager sync ---
    def mm_call(self, path, iface, method, params=None, timeout_ms=10000):
        return self.conn.call_sync(
            MM_BUS, path, iface, method, params, None,
            Gio.DBusCallFlags.NONE, timeout_ms, None,
        )

    def mm_get_all(self, path, iface):
        res = self.mm_call(
            path, "org.freedesktop.DBus.Properties", "GetAll",
            GLib.Variant("(s)", (iface,)),
        )
        return res.unpack()[0]

    def find_mm_modem(self):
        try:
            res = self.mm_call(
                MM_PATH, "org.freedesktop.DBus.ObjectManager", "GetManagedObjects"
            )
            objs = res.unpack()[0]
            for path, ifaces in objs.items():
                if MM_MODEM_IFACE in ifaces:
                    return path
        except Exception as e:
            log.debug("ModemManager not ready: %s", e)
        return None

    def poll_mm(self):
        mm_path = self.find_mm_modem()
        if not mm_path:
            return True

        first_seen = (self.mm_modem_path != mm_path)
        self.mm_modem_path = mm_path

        try:
            m = self.mm_get_all(mm_path, MM_MODEM_IFACE)
        except Exception as e:
            log.warning("Failed reading MM modem: %s", e)
            return True

        state = int(m.get("State", 0))
        if state == -1 and not self.failed_recovery_tried:  # MM_MODEM_STATE_FAILED (SIM init race on boot)
            self.failed_recovery_tried = True
            log.warning("Modem %s is in FAILED state on boot; scheduling ModemManager restart in 6s...", mm_path)
            GLib.timeout_add_seconds(6, self._recover_failed_mm)
            return True
        if state >= 3:
            self.failed_recovery_tried = False
        if state == 3 and self.powered:  # DISABLED
            log.info("Auto-enabling ModemManager modem %s...", mm_path)
            try:
                self.mm_call(mm_path, MM_MODEM_IFACE, "Enable", GLib.Variant("(b)", (True,)))
            except Exception as e:
                log.warning("Enable failed: %s", e)

        self.manufacturer = str(m.get("Manufacturer", self.manufacturer)) or self.manufacturer
        self.revision = str(m.get("Revision", self.revision)) or self.revision
        eq = str(m.get("EquipmentIdentifier", ""))
        if eq:
            self.serial = eq
        own = [str(x) for x in m.get("OwnNumbers", []) if str(x)]
        if own:
            self.own_numbers = own

        sig_q = m.get("SignalQuality", (0, False))
        new_strength = max(0, min(100, int(sig_q[0])))
        new_tech = mm_access_tech_to_ofono(int(m.get("AccessTechnologies", 0)))
        new_online = state >= 6

        # SIM
        sim_path = str(m.get("Sim", "/"))
        old_sim_present = self.sim_present
        if sim_path and sim_path != "/":
            try:
                s = self.mm_get_all(sim_path, MM_SIM_IFACE)
                self.sim_present = True
                new_imsi = str(s.get("Imsi", ""))
                new_iccid = str(s.get("SimIdentifier", ""))
                op_id = str(s.get("OperatorIdentifier", ""))
                op_name = str(s.get("OperatorName", ""))
                if new_imsi != self.imsi:
                    self.imsi = new_imsi
                    self.emit(MODEM_PATH, "org.nemomobile.ofono.SimInfo", "SubscriberIdentityChanged", "(s)", (self.imsi,))
                    self.emit_prop(MODEM_PATH, "org.ofono.SimManager", "SubscriberIdentity", v_str(self.imsi))
                if new_iccid != self.iccid:
                    self.iccid = new_iccid
                    self.emit(MODEM_PATH, "org.nemomobile.ofono.SimInfo", "CardIdentifierChanged", "(s)", (self.iccid,))
                    self.emit_prop(MODEM_PATH, "org.ofono.SimManager", "CardIdentifier", v_str(self.iccid))
                if len(op_id) >= 5:
                    self.mcc = op_id[:3]
                    self.mnc = op_id[3:]
                    if not self.ctx_apn and op_id in DEFAULT_APNS:
                        self.ctx_apn = DEFAULT_APNS[op_id]
                        self._save_ctx_state()
                        log.info("Auto-selected APN '%s' for %s", self.ctx_apn, op_id)
                        self.emit_prop(CTX_PATH, "org.ofono.ConnectionContext", "AccessPointName", v_str(self.ctx_apn))
                if op_name and op_name != self.spn:
                    self.spn = op_name
                    self.emit(MODEM_PATH, "org.nemomobile.ofono.SimInfo", "ServiceProviderNameChanged", "(s)", (self.spn,))
            except Exception as e:
                log.warning("Failed reading SIM: %s", e)
        else:
            self.sim_present = False

        # 3GPP
        new_reg = self.reg_status
        new_op = self.operator_name
        try:
            g = self.mm_get_all(mm_path, MM_3GPP_IFACE)
            new_reg = mm_reg_state_to_ofono(int(g.get("RegistrationState", 0)))
            op_code = str(g.get("OperatorCode", ""))
            if len(op_code) >= 5:
                self.mcc = op_code[:3]
                self.mnc = op_code[3:]
                if not self.ctx_apn and op_code in DEFAULT_APNS:
                    self.ctx_apn = DEFAULT_APNS[op_code]
                    self._save_ctx_state()
                    self.emit_prop(CTX_PATH, "org.ofono.ConnectionContext", "AccessPointName", v_str(self.ctx_apn))
            op_name = str(g.get("OperatorName", ""))
            if op_name:
                new_op = op_name
                if not self.spn:
                    self.spn = op_name
                    self.emit(MODEM_PATH, "org.nemomobile.ofono.SimInfo", "ServiceProviderNameChanged", "(s)", (self.spn,))
            imei = str(g.get("Imei", ""))
            if imei:
                self.serial = imei
        except Exception:
            pass

        # Announce modem once
        if not self.modem_registered:
            self.modem_registered = True
            self.emit("/", "org.ofono.Manager", "ModemAdded", "(oa{sv})", (MODEM_PATH, self.modem_props()))
            self.emit("/", "org.nemomobile.ofono.ModemManager", "ReadyChanged", "(b)", (True,))
            self.emit("/", "org.nemomobile.ofono.ModemManager", "EnabledModemsChanged", "(ao)", ([MODEM_PATH],))
            if self.sim_present:
                self.emit("/", "org.nemomobile.ofono.ModemManager", "PresentSimsChanged", "(ib)", (0, True))
                self.emit("/", "org.nemomobile.ofono.ModemManager", "DefaultDataSimChanged", "(s)", (self.imsi,))
                self.emit("/", "org.nemomobile.ofono.ModemManager", "DefaultVoiceSimChanged", "(s)", (self.imsi,))
                self.emit("/", "org.nemomobile.ofono.ModemManager", "DefaultDataModemChanged", "(s)", (MODEM_PATH,))
                self.emit("/", "org.nemomobile.ofono.ModemManager", "DefaultVoiceModemChanged", "(s)", (MODEM_PATH,))
            log.info("Registered %s on org.ofono (SIM=%s, op=%s, reg=%s, tech=%s, sig=%d%%)",
                     MODEM_PATH, self.sim_present, new_op, new_reg, new_tech, new_strength)

        if old_sim_present != self.sim_present:
            self.emit_prop(MODEM_PATH, "org.ofono.Modem", "Interfaces", v_as(self.get_interfaces()))
            self.emit_prop(MODEM_PATH, "org.ofono.Modem", "Features", v_as(self.get_features()))
            self.emit_prop(MODEM_PATH, "org.ofono.SimManager", "Present", v_bool(self.sim_present))
            self.emit("/", "org.nemomobile.ofono.ModemManager", "PresentSimsChanged", "(ib)", (0, self.sim_present))

        if new_online != self.online:
            self.online = new_online
            self.emit_prop(MODEM_PATH, "org.ofono.Modem", "Online", v_bool(self.online))

        if new_reg != self.reg_status:
            self.reg_status = new_reg
            self.emit_prop(MODEM_PATH, "org.ofono.NetworkRegistration", "Status", v_str(self.reg_status))

        if new_op != self.operator_name:
            self.operator_name = new_op
            self.emit_prop(MODEM_PATH, "org.ofono.NetworkRegistration", "Name", v_str(self.operator_name))

        if new_tech != self.technology:
            self.technology = new_tech
            self.emit_prop(MODEM_PATH, "org.ofono.NetworkRegistration", "Technology", v_str(self.technology))
            self.emit_prop(MODEM_PATH, "org.ofono.ConnectionManager", "Bearer", v_str(self.technology))

        if new_strength != self.strength:
            self.strength = new_strength
            self.emit_prop(MODEM_PATH, "org.ofono.NetworkRegistration", "Strength", v_byte(self.strength))

        new_attached = self.reg_status in ("registered", "roaming")
        if new_attached != self.gprs_attached:
            self.gprs_attached = new_attached
            self.emit_prop(MODEM_PATH, "org.ofono.ConnectionManager", "Attached", v_bool(self.gprs_attached))

        # Sync active data bearer (NEVER touch IMS bearers owned by 81voltd!)
        bearers = [str(b) for b in m.get("Bearers", [])]
        active_bearer = None
        active_bearer_path = None
        for bp in bearers:
            try:
                b = self.mm_get_all(bp, MM_BEARER_IFACE)
                b_props = dict(b.get("Properties", {}))
                b_apn = str(b_props.get("apn", "")).lower()
                if b_apn in ("ims", "sos", "vzwemergency"):
                    continue
                if bool(b.get("Connected", False)) and int(b.get("BearerType", 1)) == 1:
                    active_bearer = b
                    active_bearer_path = bp
                    break
            except Exception:
                pass

        if active_bearer:
            self.ctx_bearer_path = active_bearer_path
            self._apply_bearer(active_bearer)
        elif self.ctx_active:
            self.ctx_bearer_path = None
            self.ctx_active = False
            self.ctx_settings = {}
            self.emit_prop(CTX_PATH, "org.ofono.ConnectionContext", "Settings", v_dict_sv({}))
            self.emit_prop(CTX_PATH, "org.ofono.ConnectionContext", "Active", v_bool(False))

        if first_seen:
            self._subscribe_sms(mm_path)

        self._sync_voice_calls(mm_path)

        return True

    def _recover_failed_mm(self):
        log.info("Restarting ModemManager to recover from early-boot SIM init race...")
        os.system("systemctl restart ModemManager &")
        return False

    def _call_props(self, c: dict):
        return {
            "LineIdentification": v_str(c.get("number", "")),
            "State": v_str(c.get("state", "disconnected")),
            "Multiparty": v_bool(False),
            "Emergency": v_bool(False),
            "RemoteHeld": v_bool(False),
            "RemoteMultiparty": v_bool(False),
        }

    def _register_call(self, mm_call_path: str, number: str, state: str) -> str:
        for opath, c in self.calls.items():
            if c["mm_path"] == mm_call_path:
                return opath
        self.call_counter += 1
        opath = f"{MODEM_PATH}/voicecall{self.call_counter:02d}"
        info = Gio.DBusNodeInfo.new_for_xml(CALL_XML)
        reg_id = self.conn.register_object(opath, info.interfaces[0], self.handle_call, None, None)
        self.calls[opath] = {"mm_path": mm_call_path, "reg_id": reg_id, "number": number, "state": state}
        self.emit(MODEM_PATH, "org.ofono.VoiceCallManager", "CallAdded", "(oa{sv})", (opath, self._call_props(self.calls[opath])))
        log.info("VoiceCall added: %s (%s, %s)", opath, number, state)
        return opath

    def _remove_call(self, opath: str):
        c = self.calls.pop(opath, None)
        if not c:
            return
        self.emit(opath, "org.ofono.VoiceCall", "DisconnectReason", "(s)", ("remote",))
        self.emit(MODEM_PATH, "org.ofono.VoiceCallManager", "CallRemoved", "(o)", (opath,))
        try:
            self.conn.unregister_object(c["reg_id"])
        except Exception:
            pass
        log.info("VoiceCall removed: %s", opath)

    def _sync_voice_calls(self, mm_path: str):
        try:
            v = self.mm_get_all(mm_path, MM_VOICE_IFACE)
            mm_calls = [str(p) for p in v.get("Calls", [])]
        except Exception:
            return

        active_mm = set()
        for cp in mm_calls:
            try:
                c = self.mm_get_all(cp, MM_CALL_IFACE)
                st = mm_call_state_to_ofono(int(c.get("State", 7)))
                num = str(c.get("Number", ""))
                if st == "disconnected":
                    continue
                active_mm.add(cp)
                opath = self._register_call(cp, num, st)
                if self.calls[opath]["state"] != st:
                    self.calls[opath]["state"] = st
                    self.emit_prop(opath, "org.ofono.VoiceCall", "State", v_str(st))
            except Exception:
                pass

        for opath in list(self.calls.keys()):
            if self.calls[opath]["mm_path"] not in active_mm:
                self._remove_call(opath)

    def handle_call(self, conn, sender, path, iface, method, params, inv):
        c = self.calls.get(path)
        if not c:
            inv.return_dbus_error("org.ofono.Error.Failed", "Call not found")
            return
        if method == "GetProperties":
            inv.return_value(GLib.Variant("(a{sv})", (self._call_props(c),)))
        elif method == "Answer":
            try:
                self.mm_call(c["mm_path"], MM_CALL_IFACE, "Accept")
                c["state"] = "active"
                self.emit_prop(path, "org.ofono.VoiceCall", "State", v_str("active"))
                inv.return_value(None)
            except Exception as e:
                inv.return_dbus_error("org.ofono.Error.Failed", str(e))
        elif method == "Hangup":
            try:
                self.mm_call(c["mm_path"], MM_CALL_IFACE, "Hangup")
            except Exception as e:
                log.warning("Hangup warning: %s", e)
            self._remove_call(path)
            inv.return_value(None)
        else:
            inv.return_dbus_error("org.ofono.Error.NotImplemented", method)

    def _apply_bearer(self, b: dict):
        iface = str(b.get("Interface", ""))
        ip4 = dict(b.get("Ip4Config", {}))
        settings = {}
        if iface:
            settings["Interface"] = v_str(iface)
            method = int(ip4.get("method", 0))
            if method == 2:  # STATIC
                settings["Method"] = v_str("static")
                if ip4.get("address"):
                    settings["Address"] = v_str(ip4["address"])
                if "prefix" in ip4:
                    settings["Netmask"] = v_str(prefix_to_netmask(int(ip4["prefix"])))
                if ip4.get("gateway"):
                    settings["Gateway"] = v_str(ip4["gateway"])
                dns = [str(ip4[k]) for k in ("dns1", "dns2", "dns3") if ip4.get(k)]
                if dns:
                    settings["DomainNameServers"] = v_as(dns)
            elif method == 3:  # DHCP
                settings["Method"] = v_str("dhcp")
        old_iface = self.ctx_settings.get("Interface")
        new_iface = settings.get("Interface")
        if (not self.ctx_active) or (str(old_iface) != str(new_iface)):
            self.ctx_settings = settings
            self.ctx_active = True
            self.emit_prop(CTX_PATH, "org.ofono.ConnectionContext", "Settings", v_dict_sv(self.ctx_settings))
            self.emit_prop(CTX_PATH, "org.ofono.ConnectionContext", "Active", v_bool(True))

    def _subscribe_sms(self, mm_path: str):
        if self.sms_sub_id:
            self.conn.signal_unsubscribe(self.sms_sub_id)
        self.sms_sub_id = self.conn.signal_subscribe(
            MM_BUS, MM_MSG_IFACE, "Added", mm_path, None,
            Gio.DBusSignalFlags.NONE, self._on_mm_sms_added, None,
        )

    def _on_mm_sms_added(self, conn, sender, path, iface, sig, params, user_data):
        sms_path, received = params.unpack()
        if not received or sms_path in self.seen_sms:
            return
        self.seen_sms.add(sms_path)
        try:
            s = self.mm_get_all(sms_path, MM_SMS_IFACE)
            text = str(s.get("Text", ""))
            number = str(s.get("Number", ""))
            ts = str(s.get("Timestamp", "")) or datetime.now(timezone.utc).isoformat()
            info = {
                "Sender": v_str(number),
                "LocalSentTime": v_str(ts),
                "SentTime": v_str(ts),
            }
            log.info("Incoming SMS from %s (%d chars)", number, len(text))
            self.emit(MODEM_PATH, "org.ofono.MessageManager", "IncomingMessage", "(sa{sv})", (text, info))
        except Exception as e:
            log.warning("Failed reading incoming SMS %s: %s", sms_path, e)

    # --- D-Bus method dispatchers ---
    def handle_root(self, conn, sender, path, iface, method, params, inv):
        modems = [MODEM_PATH] if self.modem_registered else []
        present = [self.sim_present] if self.modem_registered else []
        imei = [self.serial] if self.modem_registered else []
        imeisv = [self.serial] if self.modem_registered else []
        imsi = self.imsi if self.sim_present else ""
        dm = MODEM_PATH if self.modem_registered else ""

        if iface == "org.ofono.Manager":
            if method == "GetModems":
                arr = [(MODEM_PATH, self.modem_props())] if self.modem_registered else []
                inv.return_value(GLib.Variant("(a(oa{sv}))", (arr,)))
                return
        elif iface == "org.nemomobile.ofono.ModemManager":
            if method == "GetInterfaceVersion":
                inv.return_value(GLib.Variant("(i)", (8,)))
            elif method == "GetAvailableModems":
                inv.return_value(GLib.Variant("(ao)", (modems,)))
            elif method == "GetEnabledModems":
                inv.return_value(GLib.Variant("(ao)", (modems,)))
            elif method == "GetPresentSims":
                inv.return_value(GLib.Variant("(ab)", (present,)))
            elif method == "GetIMEI":
                inv.return_value(GLib.Variant("(as)", (imei,)))
            elif method == "GetIMEISV":
                inv.return_value(GLib.Variant("(as)", (imeisv,)))
            elif method in ("GetDefaultDataSim", "GetDefaultVoiceSim", "GetMmsSim"):
                inv.return_value(GLib.Variant("(s)", (imsi,)))
            elif method in ("GetDefaultDataModem", "GetDefaultVoiceModem", "GetMmsModem"):
                inv.return_value(GLib.Variant("(s)", (dm,)))
            elif method == "GetReady":
                inv.return_value(GLib.Variant("(b)", (True,)))
            elif method == "GetModemErrors":
                inv.return_value(GLib.Variant("(aa(si))", ([[]] if self.modem_registered else [],)))
            elif method == "GetErrors":
                inv.return_value(GLib.Variant("(a(si))", ([],)))
            elif method == "GetAll":
                inv.return_value(GLib.Variant("(iaoaoassss)" if False else "(iaoaossss)", (8, modems, modems, imsi, imsi, dm, dm)))
            elif method == "GetAll2":
                inv.return_value(GLib.Variant("(iaoaossssab)", (8, modems, modems, imsi, imsi, dm, dm, present)))
            elif method == "GetAll3":
                inv.return_value(GLib.Variant("(iaoaossssabas)", (8, modems, modems, imsi, imsi, dm, dm, present, imei)))
            elif method == "GetAll4":
                inv.return_value(GLib.Variant("(iaoaossssabasss)", (8, modems, modems, imsi, imsi, dm, dm, present, imei, imsi, dm)))
            elif method == "GetAll5":
                inv.return_value(GLib.Variant("(iaoaossssabasssb)", (8, modems, modems, imsi, imsi, dm, dm, present, imei, imsi, dm, True)))
            elif method == "GetAll6":
                inv.return_value(GLib.Variant("(iaoaossssabasssbaa(si))", (8, modems, modems, imsi, imsi, dm, dm, present, imei, imsi, dm, True, [[]])))
            elif method == "GetAll7":
                inv.return_value(GLib.Variant("(iaoaossssabasssbaa(si)as)", (8, modems, modems, imsi, imsi, dm, dm, present, imei, imsi, dm, True, [[]], imeisv)))
            elif method == "GetAll8":
                inv.return_value(GLib.Variant("(iaoaossssabasssbaa(si)asa(si))", (8, modems, modems, imsi, imsi, dm, dm, present, imei, imsi, dm, True, [[]], imeisv, [])))
            elif method in ("SetEnabledModems", "SetDefaultDataSim", "SetDefaultVoiceSim", "SetMmsSim"):
                inv.return_value(None)
            else:
                inv.return_dbus_error("org.ofono.Error.NotImplemented", f"Unknown {method}")
            return
        inv.return_dbus_error("org.ofono.Error.NotImplemented", f"Unknown {iface}.{method}")

    def handle_modem(self, conn, sender, path, iface, method, params, inv):
        if iface == "org.ofono.Modem":
            if method == "GetProperties":
                inv.return_value(GLib.Variant("(a{sv})", (self.modem_props(),)))
                return
            if method == "SetProperty":
                k, v = params.unpack()
                log.info("Modem.SetProperty(%s, %r)", k, v)
                if k in ("Powered", "Online"):
                    b = bool(v)
                    if k == "Powered":
                        self.powered = b
                    else:
                        self.online = b
                    if self.mm_modem_path:
                        try:
                            self.mm_call(self.mm_modem_path, MM_MODEM_IFACE, "Enable", GLib.Variant("(b)", (b,)))
                        except Exception as e:
                            log.warning("MM Enable(%s) failed: %s", b, e)
                    self.emit_prop(MODEM_PATH, iface, k, v_bool(b))
                inv.return_value(None)
                return

        elif iface == "org.ofono.SimManager":
            if method == "GetProperties":
                inv.return_value(GLib.Variant("(a{sv})", (self.sim_props(),)))
                return
            if method == "SetProperty":
                inv.return_value(None)
                return

        elif iface == "org.nemomobile.ofono.SimInfo":
            if method == "GetInterfaceVersion":
                inv.return_value(GLib.Variant("(i)", (1,)))
            elif method == "GetCardIdentifier":
                inv.return_value(GLib.Variant("(s)", (self.iccid,)))
            elif method == "GetSubscriberIdentity":
                inv.return_value(GLib.Variant("(s)", (self.imsi,)))
            elif method == "GetServiceProviderName":
                inv.return_value(GLib.Variant("(s)", (self.spn or self.operator_name,)))
            elif method == "GetAll":
                inv.return_value(GLib.Variant("(isss)", (1, self.iccid, self.imsi, self.spn or self.operator_name)))
            else:
                inv.return_dbus_error("org.ofono.Error.NotImplemented", method)
            return

        elif iface == "org.ofono.NetworkRegistration":
            if method == "GetProperties":
                inv.return_value(GLib.Variant("(a{sv})", (self.netreg_props(),)))
            elif method == "Register":
                inv.return_value(None)
            elif method in ("GetOperators", "Scan"):
                inv.return_value(GLib.Variant("(a(oa{sv}))", ([],)))
            return

        elif iface == "org.ofono.RadioSettings":
            if method == "GetProperties":
                inv.return_value(GLib.Variant("(a{sv})", (self.radio_props(),)))
            elif method == "SetProperty":
                inv.return_value(None)
            return

        elif iface == "org.ofono.ConnectionManager":
            if method == "GetProperties":
                inv.return_value(GLib.Variant("(a{sv})", (self.connmgr_props(),)))
            elif method == "SetProperty":
                k, v = params.unpack()
                log.info("ConnectionManager.SetProperty(%s, %r)", k, v)
                if k == "Powered":
                    self.gprs_powered = bool(v)
                    if not self.gprs_powered and self.ctx_active:
                        self._deactivate_ctx()
                    self.emit_prop(MODEM_PATH, iface, k, v_bool(self.gprs_powered))
                elif k == "RoamingAllowed":
                    self.roaming_allowed = bool(v)
                    self.emit_prop(MODEM_PATH, iface, k, v_bool(self.roaming_allowed))
                inv.return_value(None)
            elif method == "GetContexts":
                inv.return_value(GLib.Variant("(a(oa{sv}))", ([(CTX_PATH, self.ctx_props())],)))
            elif method == "AddContext":
                inv.return_value(GLib.Variant("(o)", (CTX_PATH,)))
            elif method in ("RemoveContext", "ResetContexts"):
                inv.return_value(None)
            elif method == "DeactivateAll":
                self._deactivate_ctx()
                inv.return_value(None)
            return

        elif iface == "org.ofono.MessageManager":
            if method == "GetProperties":
                inv.return_value(GLib.Variant("(a{sv})", (self.msgmgr_props(),)))
            elif method == "SetProperty":
                inv.return_value(None)
            elif method == "GetMessages":
                inv.return_value(GLib.Variant("(a(oa{sv}))", ([],)))
            elif method == "SendMessage":
                to, text = params.unpack()
                log.info("SendMessage -> %s (%d chars)", to, len(text))
                if not self.mm_modem_path:
                    inv.return_dbus_error("org.ofono.Error.Failed", "No modem")
                    return
                try:
                    sms_res = self.mm_call(
                        self.mm_modem_path, MM_MSG_IFACE, "Create",
                        GLib.Variant("(a{sv})", ({"number": v_str(to), "text": v_str(text)},)),
                    )
                    sms_path = sms_res.unpack()[0]
                    self.mm_call(sms_path, MM_SMS_IFACE, "Send", None, timeout_ms=30000)
                    self.sent_msg_counter += 1
                    inv.return_value(GLib.Variant("(o)", (f"{MODEM_PATH}/message_{self.sent_msg_counter}",)))
                except Exception as e:
                    log.error("SendMessage failed: %s", e)
                    inv.return_dbus_error("org.ofono.Error.Failed", str(e))
            return

        elif iface == "org.ofono.VoiceCallManager":
            if method == "GetProperties":
                inv.return_value(GLib.Variant("(a{sv})", (self.vcmgr_props(),)))
            elif method == "GetCalls":
                arr = [(op, self._call_props(c)) for op, c in self.calls.items()]
                inv.return_value(GLib.Variant("(a(oa{sv}))", (arr,)))
            elif method == "Dial":
                number, _hide = params.unpack()
                log.info("VoiceCallManager.Dial(%s)", number)
                if not self.mm_modem_path:
                    inv.return_dbus_error("org.ofono.Error.Failed", "No modem")
                    return
                try:
                    res = self.mm_call(
                        self.mm_modem_path, MM_VOICE_IFACE, "CreateCall",
                        GLib.Variant("(a{sv})", ({"number": v_str(number)},)),
                    )
                    mm_call_path = res.unpack()[0]
                    self.mm_call(mm_call_path, MM_CALL_IFACE, "Start", None, timeout_ms=20000)
                    opath = self._register_call(mm_call_path, number, "dialing")
                    inv.return_value(GLib.Variant("(o)", (opath,)))
                except Exception as e:
                    log.error("Dial failed: %s", e)
                    inv.return_dbus_error("org.ofono.Error.Failed", str(e))
            elif method == "HangupAll":
                if self.mm_modem_path:
                    try:
                        self.mm_call(self.mm_modem_path, MM_VOICE_IFACE, "HangupAll")
                    except Exception as e:
                        log.warning("HangupAll warning: %s", e)
                for opath in list(self.calls.keys()):
                    self._remove_call(opath)
                inv.return_value(None)
            return

        inv.return_dbus_error("org.ofono.Error.NotImplemented", f"Unknown {iface}.{method}")

    def handle_ctx(self, conn, sender, path, iface, method, params, inv):
        if method == "GetProperties":
            inv.return_value(GLib.Variant("(a{sv})", (self.ctx_props(),)))
            return
        if method == "SetProperty":
            k, v = params.unpack()
            log.info("ConnectionContext.SetProperty(%s, %r)", k, v)
            if k == "AccessPointName":
                self.ctx_apn = str(v)
                self._save_ctx_state()
                self.emit_prop(CTX_PATH, iface, k, v_str(self.ctx_apn))
            elif k == "Username":
                self.ctx_user = str(v)
                self._save_ctx_state()
                self.emit_prop(CTX_PATH, iface, k, v_str(self.ctx_user))
            elif k == "Password":
                self.ctx_pass = str(v)
                self._save_ctx_state()
                self.emit_prop(CTX_PATH, iface, k, v_str(self.ctx_pass))
            elif k == "Name":
                self.ctx_name = str(v)
                self._save_ctx_state()
                self.emit_prop(CTX_PATH, iface, k, v_str(self.ctx_name))
            elif k == "Protocol":
                self.ctx_proto = str(v)
                self._save_ctx_state()
                self.emit_prop(CTX_PATH, iface, k, v_str(self.ctx_proto))
            elif k == "Active":
                want = bool(v)
                if want:
                    try:
                        self._activate_ctx()
                    except Exception as e:
                        inv.return_dbus_error("org.ofono.Error.Failed", str(e))
                        return
                else:
                    self._deactivate_ctx()
            inv.return_value(None)
            return
        inv.return_dbus_error("org.ofono.Error.NotImplemented", method)

    def _activate_ctx(self):
        if not self.mm_modem_path:
            raise RuntimeError("No modem available")
        props = {}
        if self.ctx_apn:
            props["apn"] = v_str(self.ctx_apn)
        if self.ctx_user:
            props["user"] = v_str(self.ctx_user)
        if self.ctx_pass:
            props["password"] = v_str(self.ctx_pass)
        res = self.mm_call(
            self.mm_modem_path, MM_SIMPLE_IFACE, "Connect",
            GLib.Variant("(a{sv})", (props,)), timeout_ms=30000,
        )
        bearer_path = res.unpack()[0]
        self.ctx_bearer_path = bearer_path
        log.info("Activated mobile data bearer: %s", bearer_path)
        b = self.mm_get_all(bearer_path, MM_BEARER_IFACE)
        self._apply_bearer(b)

    def _deactivate_ctx(self):
        if self.mm_modem_path and self.ctx_bearer_path:
            try:
                self.mm_call(
                    self.mm_modem_path, MM_SIMPLE_IFACE, "Disconnect",
                    GLib.Variant("(o)", (self.ctx_bearer_path,)), timeout_ms=15000,
                )
            except Exception as e:
                log.warning("Simple.Disconnect(%s) warning: %s", self.ctx_bearer_path, e)
        self.ctx_bearer_path = None
        self.ctx_active = False
        self.ctx_settings = {}
        self.emit_prop(CTX_PATH, "org.ofono.ConnectionContext", "Settings", v_dict_sv({}))
        self.emit_prop(CTX_PATH, "org.ofono.ConnectionContext", "Active", v_bool(False))

    def on_bus_acquired(self, conn, name):
        self.conn = conn
        for xml, path, handler in (
            (ROOT_XML, "/", self.handle_root),
            (MODEM_XML, MODEM_PATH, self.handle_modem),
            (CTX_XML, CTX_PATH, self.handle_ctx),
        ):
            info = Gio.DBusNodeInfo.new_for_xml(xml)
            for iface_info in info.interfaces:
                conn.register_object(path, iface_info, handler, None, None)
        log.info("Registered org.ofono objects on system bus")

    def on_name_acquired(self, conn, name):
        log.info("Acquired D-Bus name: %s", name)
        self.poll_mm()
        GLib.timeout_add_seconds(3, self.poll_mm)

    def on_name_lost(self, conn, name):
        log.error("Lost D-Bus name %s; exiting", name)
        sys.exit(1)


def main():
    bridge = MataMM2Ofono()
    loop = GLib.MainLoop()
    signal.signal(signal.SIGTERM, lambda *a: loop.quit())
    signal.signal(signal.SIGINT, lambda *a: loop.quit())

    Gio.bus_own_name(
        Gio.BusType.SYSTEM,
        "org.ofono",
        Gio.BusNameOwnerFlags.ALLOW_REPLACEMENT | Gio.BusNameOwnerFlags.REPLACE,
        bridge.on_bus_acquired,
        bridge.on_name_acquired,
        bridge.on_name_lost,
    )
    loop.run()


if __name__ == "__main__":
    main()
