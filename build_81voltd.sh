#!/usr/bin/env bash
set -euo pipefail

# Cross-compile 81voltd (Qualcomm IMS Data daemon for VoLTE & SMS-over-IMS)
# for Sailfish OS 5.1.0.11 (Pispala) aarch64.
# Requires build_modemmanager.sh to have been run first (populates /tmp/sfos-mm-sysroot & /tmp/sfos-mm-stage).

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SRC="$SCRIPT_DIR/src/81voltd"
SYS="/tmp/sfos-mm-sysroot"
STG="/tmp/sfos-mm-stage"
OUT="$SCRIPT_DIR/out/qcom-daemons/bin/81voltd"

if [ ! -d "$SRC" ]; then
    mkdir -p "$(dirname "$SRC")"
    git clone --depth 1 https://gitlab.postmarketos.org/modem/81voltd.git "$SRC"
fi

mkdir -p "$(dirname "$OUT")"

aarch64-linux-gnu-gcc -std=gnu11 -include stdbool.h -O2 \
    -I"$SRC" \
    -I/tmp/sfos-diag-inc \
    -I"$STG/usr/include/libmm-glib" \
    -I"$STG/usr/include/ModemManager" \
    -I"$STG/usr/include/libqmi-glib" \
    -I"$STG/usr/include/libqrtr-glib" \
    -I"$SYS/usr/include/glib-2.0" \
    -I"$SYS/usr/lib64/glib-2.0/include" \
    -I"$SYS/usr/include/gio-unix-2.0" \
    "$SRC/main.c" "$SRC/qvd-connection.c" "$SRC/qvd-message.c" \
    "$SRC/qvd-modem.c" "$SRC/qvd-server.c" "$SRC/qmi_imsd.c" \
    /tmp/sfos-diag-lib/libqrtr.a \
    -L"$STG/usr/lib64" -L"$SYS/usr/lib64" -L"$SYS/lib64" \
    -Wl,-rpath-link,"$STG/usr/lib64:$SYS/usr/lib64:$SYS/lib64" \
    -Wl,--allow-shlib-undefined \
    -lmm-glib -lqmi-glib -lqrtr-glib -lgio-2.0 -lgobject-2.0 -lglib-2.0 \
    -o "$OUT"

aarch64-linux-gnu-strip "$OUT"
echo "Built: $OUT ($(stat -c %s "$OUT") bytes)"
readelf --dyn-syms -W "$OUT" | grep -E "GLIBC_2\.4[2-9]" || echo "CLEAN <= GLIBC_2.41!"
