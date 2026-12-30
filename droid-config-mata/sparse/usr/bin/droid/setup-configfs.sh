#!/bin/sh
# Set up USB-C configfs gadget (ECM Ethernet) for Essential Phone PH-1 (a800000.usb)

GADGET_DIR=/sys/kernel/config/usb_gadget

write() {
    echo -n "$2" > "$1"
}

[ -d "$GADGET_DIR/g1" ] && exit 0

mkdir -p "$GADGET_DIR/g1"
write "$GADGET_DIR/g1/idVendor"  "0x18D1"
write "$GADGET_DIR/g1/idProduct" "0xD001"

mkdir -p "$GADGET_DIR/g1/strings/0x409"
write "$GADGET_DIR/g1/strings/0x409/serialnumber" "${1:-essential-mata}"
write "$GADGET_DIR/g1/strings/0x409/manufacturer" "Essential"
write "$GADGET_DIR/g1/strings/0x409/product"      "Essential Phone PH-1 (Sailfish OS)"

mkdir -p "$GADGET_DIR/g1/functions/ecm.usb0"
mkdir -p "$GADGET_DIR/g1/configs/b.1/strings/0x409"
write "$GADGET_DIR/g1/configs/b.1/strings/0x409/configuration" "ecm"
ln -sf "$GADGET_DIR/g1/functions/ecm.usb0" "$GADGET_DIR/g1/configs/b.1/"

UDC=$(ls /sys/class/udc | head -n 1)
[ -n "$UDC" ] && write "$GADGET_DIR/g1/UDC" "$UDC"
