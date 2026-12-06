#!/bin/bash
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Huthaifa Foudeh
#
# Turn the box's USB-OTG port into a USB device for a laptop:
#   - NCM network interface (box side: usb0)
#   - ACM serial console (box side: /dev/ttyGS0)
set -e

GADGET=/sys/kernel/config/usb_gadget/otgbox
DEV_MAC="${DEV_MAC:-02:1a:11:00:00:01}"    # box side, locally administered
HOST_MAC="${HOST_MAC:-02:1a:11:00:00:02}"  # laptop side, stays the same across reboots

modprobe libcomposite
mountpoint -q /sys/kernel/config || mount -t configfs none /sys/kernel/config

# Switch the OTG port from host to device (Amlogic GXL/G12 USB glue exposes a role switch)
for role in /sys/class/usb_role/*/role; do
    [ -w "$role" ] && echo device > "$role"
done

if [ ! -d "$GADGET" ]; then
    mkdir -p "$GADGET"
    cd "$GADGET"
    echo 0x1d6b > idVendor          # Linux Foundation
    echo 0x0104 > idProduct         # Multifunction Composite Gadget
    echo 0x0100 > bcdDevice
    echo 0x0200 > bcdUSB
    echo 0xEF > bDeviceClass        # composite device with interface association
    echo 0x02 > bDeviceSubClass
    echo 0x01 > bDeviceProtocol
    mkdir -p strings/0x409
    cut -c1-16 /etc/machine-id > strings/0x409/serialnumber
    echo "Armbian" > strings/0x409/manufacturer
    echo "$(hostname) (Armbian)" > strings/0x409/product
    mkdir -p configs/c.1/strings/0x409
    echo "NCM network + serial console" > configs/c.1/strings/0x409/configuration
    echo 250 > configs/c.1/MaxPower
    mkdir -p functions/ncm.usb0 functions/acm.GS0
    echo "$DEV_MAC" > functions/ncm.usb0/dev_addr
    echo "$HOST_MAC" > functions/ncm.usb0/host_addr
    ln -s functions/ncm.usb0 configs/c.1/
    ln -s functions/acm.GS0 configs/c.1/
fi

cd "$GADGET"
[ -n "$(cat UDC)" ] || ls /sys/class/udc | head -1 > UDC
echo "USB gadget bound to $(cat UDC)"
