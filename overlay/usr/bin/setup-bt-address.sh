#!/bin/sh
# WCN3990 on Essential PH-1 has HCI_QUIRK_INVALID_BDADDR; set a stable public BD_ADDR from machine-id
for i in 1 2 3 4 5 6 7 8 9 10; do
    [ -d /sys/class/bluetooth/hci0 ] && break
    sleep 0.5
done
[ -d /sys/class/bluetooth/hci0 ] || exit 0
rfkill unblock bluetooth 2>/dev/null || true
MID=$(cat /etc/machine-id 2>/dev/null || echo 89981a2b3c4d)
MAC=$(echo "$MID" | sed -E 's/^(..)(..)(..)(..)(..).*/02:\1:\2:\3:\4:\5/')
/usr/bin/btmgmt --index 0 public-addr "$MAC" 2>/dev/null || true
