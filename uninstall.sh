#!/bin/bash
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Huthaifa Foudeh
# Remove the USB-OTG gadget setup and give the port back to host mode.
set -u
[ "$(id -u)" -eq 0 ] || { echo "Run as root (sudo)."; exit 1; }

nmcli connection delete usb-gadget 2>/dev/null
systemctl disable --now usb-gadget-dhcp.service serial-getty@ttyGS0.service usb-gadget.service 2>/dev/null
G=/sys/kernel/config/usb_gadget/otgbox
if [ -d "$G" ]; then
    echo "" > "$G/UDC" 2>/dev/null
    rm -f "$G"/configs/c.1/ncm.usb0 "$G"/configs/c.1/acm.GS0
    rmdir "$G"/configs/c.1/strings/0x409 "$G"/configs/c.1 "$G"/functions/* "$G"/strings/0x409 "$G" 2>/dev/null
fi
for role in /sys/class/usb_role/*/role; do [ -w "$role" ] && echo host > "$role"; done
rm -f /usr/local/sbin/usb-gadget.sh /etc/systemd/system/usb-gadget.service \
      /etc/systemd/system/usb-gadget-dhcp.service \
      /etc/udev/rules.d/86-usb-gadget-managed.rules \
      /etc/NetworkManager/dnsmasq-shared.d/usb-gadget.conf
rm -rf /etc/systemd/system/serial-getty@ttyGS0.service.d
systemctl daemon-reload; udevadm control --reload-rules
echo "Removed. The USB-OTG port is back in host mode."
