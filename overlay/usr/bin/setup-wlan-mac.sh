#!/bin/sh
# Keep wlan0 MAC stable across reboots so ConnMan remembers saved Wi-Fi networks
for i in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15; do
    [ -d /sys/class/net/wlan0 ] && break
    sleep 0.5
done
[ -d /sys/class/net/wlan0 ] || exit 0

MAC_FILE=/var/lib/mata-wlan-mac
if [ ! -f "$MAC_FILE" ]; then
    # Preserve existing ConnMan Wi-Fi MAC if one was already saved
    EXISTING=$(ls /home/.system/var/lib/connman/ 2>/dev/null | sed -n "s/^wifi_\([0-9a-f]\{12\}\)_.*/\1/p" | head -n 1)
    if [ -n "$EXISTING" ]; then
        echo "$EXISTING" | sed -E "s/(..)(..)(..)(..)(..)(..)/\1:\2:\3:\4:\5:\6/" > "$MAC_FILE"
    else
        MID=$(cat /etc/machine-id 2>/dev/null || echo 8998a1b2c3d4)
        echo "$MID" | sed -E "s/^(..)(..)(..)(..)(..).*/02:\1:\2:\3:\4:\5/" > "$MAC_FILE"
    fi
fi

MAC=$(cat "$MAC_FILE")
if [ -n "$MAC" ]; then
    ip link set wlan0 down 2>/dev/null || true
    ip link set wlan0 address "$MAC" 2>/dev/null || true
    ip link set wlan0 up 2>/dev/null || true
fi
