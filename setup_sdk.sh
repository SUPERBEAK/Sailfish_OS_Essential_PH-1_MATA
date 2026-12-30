#!/bin/bash
# Extract and initialize the Sailfish OS Platform SDK chroot for Essential PH-1 (mata)
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SDK_ROOT="$SCRIPT_DIR/sdks/sfossdk"
TARBALL="$SCRIPT_DIR/sdks/Jolla-latest-SailfishOS_Platform_SDK_Chroot-i486.tar.bz2"

if [ ! -f "$TARBALL" ]; then
    echo "ERROR: SDK tarball not found at $TARBALL"
    exit 1
fi

if [ ! -d "$SDK_ROOT/etc" ]; then
    echo "[1/2] Extracting Sailfish OS Platform SDK chroot to $SDK_ROOT (needs sudo for root ownership)..."
    mkdir -p "$SDK_ROOT"
    sudo tar --numeric-owner -p -xjf "$TARBALL" -C "$SDK_ROOT"
else
    echo "[1/2] Sailfish OS Platform SDK chroot already extracted at $SDK_ROOT."
fi

echo "[2/2] Ready! Enter the SDK chroot with:"
echo "  \"$SDK_ROOT/mer-sdk-chroot\""
echo ""
echo "Inside the SDK chroot, add the Sailfish OS 5.0.0.61 aarch64 target with:"
echo "  sdk-assistant create SailfishOS-5.0.0.61-aarch64 https://releases.sailfishos.org/sdk/targets/Sailfish_OS-5.0.0.61-Sailfish_SDK_Target-aarch64.tar.7z"
