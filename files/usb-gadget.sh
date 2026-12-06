#!/bin/bash
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Huthaifa Foudeh
#
# Turn the box's USB-OTG port into a USB device for a laptop:
#   - NCM network interface (box side: usb0)
#   - ACM serial console (box side: /dev/ttyGS0)
# Settings come from /etc/default/usb-gadget (SUBNET, optional DEV_MAC/HOST_MAC).
set -e

GADGET=/sys/kernel/config/usb_gadget/otgbox
SUBNET="${SUBNET:-192.168.7}"
# Locally administered MACs. The 5th byte is the last number of SUBNET in hex, so boxes
# that share a laptop get different MACs and the laptop names each link enx021a1100<NN>02.
NN=$(printf '%02x' "${SUBNET##*.}")
DEV_MAC="${DEV_MAC:-02:1a:11:00:$NN:01}"    # box side
HOST_MAC="${HOST_MAC:-02:1a:11:00:$NN:02}"  # laptop side, stays the same across reboots

modprobe libcomposite
mountpoint -q /sys/kernel/config || mount -t configfs none /sys/kernel/config

# Switch the OTG port from host to device where the USB glue has a role switch (Amlogic
# GXL/G12). Rockchip RK3318 boxes are switched by the device-tree overlay instead.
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
    # Stable serial that does not reveal /etc/machine-id (app-specific hash of it)
    { systemd-id128 machine-id --app-specific=5f2b1c7e-8a4d-4e3b-9c61-0d7a2e9b4f10 2>/dev/null \
        || head -c 8 /dev/urandom | od -An -tx1 | tr -d ' \n'; } | cut -c1-16 > strings/0x409/serialnumber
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

# Never route between the USB link and the box's other networks. Some images enable
# net.ipv4.ip_forward globally, so drop forwarded traffic to/from usb0 explicitly.
if command -v iptables >/dev/null; then
    iptables -C FORWARD -i usb0 -j DROP 2>/dev/null || iptables -I FORWARD -i usb0 -j DROP
    iptables -C FORWARD -o usb0 -j DROP 2>/dev/null || iptables -I FORWARD -o usb0 -j DROP
fi
if command -v ip6tables >/dev/null; then
    ip6tables -C FORWARD -i usb0 -j DROP 2>/dev/null || ip6tables -I FORWARD -i usb0 -j DROP
    ip6tables -C FORWARD -o usb0 -j DROP 2>/dev/null || ip6tables -I FORWARD -o usb0 -j DROP
fi
echo "USB gadget bound to $(cat UDC), box $SUBNET.1, MACs $DEV_MAC (box) / $HOST_MAC (laptop)"
