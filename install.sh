#!/bin/bash
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Huthaifa Foudeh
#
# Install the USB-OTG gadget on Armbian: network over USB (box 192.168.7.1/24, DHCP for
# the laptop) plus a serial console. Run on the box:  sudo ./install.sh [--autologin]
set -euo pipefail

[ "$(id -u)" -eq 0 ] || { echo "Run as root (sudo)."; exit 1; }
HERE="$(cd "$(dirname "$0")" && pwd)"
AUTOLOGIN="no"
[ "${1:-}" = "--autologin" ] && AUTOLOGIN="yes"
ADDR="192.168.7.1/24"   # must match the DHCP range in files/usb-gadget-dhcp.service

# Checks: configfs gadget support and a device-capable USB controller
modprobe libcomposite || { echo "Kernel lacks libcomposite (USB gadget) support."; exit 1; }
ls /sys/class/udc/* >/dev/null 2>&1 || { echo "No USB device controller (UDC) found."; exit 1; }

# dnsmasq binary only (not the system-wide dnsmasq service)
command -v dnsmasq >/dev/null || { apt-get update -qq; apt-get install -y -qq dnsmasq-base; }

install -m 755 "$HERE/files/usb-gadget.sh" /usr/local/sbin/usb-gadget.sh
install -m 644 "$HERE/files/usb-gadget.service" /etc/systemd/system/usb-gadget.service
install -m 644 "$HERE/files/usb-gadget-dhcp.service" /etc/systemd/system/usb-gadget-dhcp.service
install -m 644 "$HERE/files/86-usb-gadget-managed.rules" /etc/udev/rules.d/86-usb-gadget-managed.rules
if [ "$AUTOLOGIN" = "yes" ]; then
    install -d /etc/systemd/system/serial-getty@ttyGS0.service.d
    install -m 644 "$HERE/files/serial-autologin.conf" /etc/systemd/system/serial-getty@ttyGS0.service.d/autologin.conf
fi
# Older versions used NetworkManager "shared" mode, which also enables forwarding + NAT
rm -f /etc/NetworkManager/dnsmasq-shared.d/usb-gadget.conf

udevadm control --reload-rules
systemctl daemon-reload
systemctl enable --now usb-gadget.service
systemctl enable --now serial-getty@ttyGS0.service

# usb0: static address only, no routing/NAT
if nmcli -t -f NAME connection show | grep -qx usb-gadget; then
    nmcli connection modify usb-gadget ipv4.method manual ipv4.addresses "$ADDR" \
        ipv4.gateway "" ipv6.method ignore connection.autoconnect yes
else
    nmcli connection add type ethernet ifname usb0 con-name usb-gadget \
        ipv4.method manual ipv4.addresses "$ADDR" ipv6.method ignore connection.autoconnect yes
fi
udevadm trigger --action=change /sys/class/net/usb0 2>/dev/null || true
nmcli device set usb0 managed yes 2>/dev/null || true
nmcli connection up usb-gadget >/dev/null 2>&1 || true

# DHCP for the laptop, started whenever usb0 exists
systemctl enable usb-gadget-dhcp.service
systemctl restart usb-gadget-dhcp.service 2>/dev/null || true

echo "Done. Plug the box's USB-OTG port into a laptop, then:  ssh root@${ADDR%/*}"
