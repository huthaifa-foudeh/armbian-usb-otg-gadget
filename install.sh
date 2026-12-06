#!/bin/bash
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Huthaifa Foudeh
#
# Install the USB-OTG gadget on Armbian: network over USB (box <subnet>.1/24, DHCP for
# the laptop) plus a serial console. Run on the box:
#   sudo ./install.sh [--autologin] [--subnet 192.168.N]
set -euo pipefail

usage() { echo "Usage: sudo ./install.sh [--autologin] [--subnet 192.168.N]"; exit 1; }
AUTOLOGIN="no"
SUBNET=""
while [ $# -gt 0 ]; do
    case "$1" in
        --autologin) AUTOLOGIN="yes" ;;
        --subnet) [ $# -ge 2 ] || usage; SUBNET="$2"; shift ;;
        *) usage ;;
    esac
    shift
done
# --subnet is the first three numbers of the box address: 192.168.9 -> box 192.168.9.1
if [ -n "$SUBNET" ]; then
    n='(0|[1-9][0-9]?|1[0-9][0-9]|2[0-4][0-9]|25[0-5])'
    [[ "$SUBNET" =~ ^$n\.$n\.$n$ ]] || { echo "Bad --subnet '$SUBNET': give three numbers, e.g. 192.168.9"; exit 1; }
fi

[ "$(id -u)" -eq 0 ] || { echo "Run as root (sudo)."; exit 1; }
HERE="$(cd "$(dirname "$0")" && pwd)"
CONF=/etc/default/usb-gadget
DT=/sys/firmware/devicetree/base
OVERLAY=rk3318-otg-peripheral
REBOOT="no"

# Keep the subnet of an earlier install unless --subnet is given
# shellcheck source=/dev/null
if [ -z "$SUBNET" ] && [ -r "$CONF" ]; then SUBNET="$(. "$CONF"; echo "${SUBNET:-}")"; fi
SUBNET="${SUBNET:-192.168.7}"

# Checks: configfs gadget support and a device-capable USB controller
modprobe libcomposite || { echo "Kernel lacks libcomposite (USB gadget) support."; exit 1; }

# Rockchip RK3318 boxes (Armbian rk3318-box device tree) use the OTG port as a host port and
# keep its 5 V output on, so a USB-C laptop becomes a power sink and never acts as USB host.
# The overlay switches the port to device mode and that output off (GPIO0_A2 held low).
is_rk3318_box() {
    local ph vbus
    [[ " $(tr '\0' ' ' 2>/dev/null < "$DT/compatible") " == *" rockchip,rk3328 "* ]] || return 1
    [ -d "$DT/usb@ff580000" ] && [ -d "$DT/vcc-otg-vbus" ] || return 1
    # Only when the 5 V switch really is GPIO0_A2 (gpio0 phandle + pin 2), the pin the overlay drives
    ph=$(od -An -tx1 "$DT/pinctrl/gpio@ff210000/phandle" 2>/dev/null | tr -d ' \n')
    vbus=$(od -An -tx1 -N8 "$DT/vcc-otg-vbus/gpio" 2>/dev/null | tr -d ' \n')
    [ -n "$ph" ] && [ "$vbus" = "${ph}00000002" ]
}
overlay_active() {
    [ "$(tr -d '\0' 2>/dev/null < "$DT/usb@ff580000/dr_mode")" = "peripheral" ] &&
        [ "$(tr -d '\0' 2>/dev/null < "$DT/vcc-otg-vbus/status")" = "disabled" ]
}
NEED_OVERLAY="no"
if is_rk3318_box; then
    if overlay_active; then echo "RK3318 box: the USB-OTG device-mode overlay is already active."
    else NEED_OVERLAY="yes"; fi
elif ! ls /sys/class/udc/* >/dev/null 2>&1; then
    echo "No USB device controller (UDC) found. See README.md for the supported boxes."; exit 1
fi

# Missing packages (needs internet once)
PKGS=()
command -v dnsmasq >/dev/null || PKGS+=(dnsmasq-base)   # the binary only, not the dnsmasq service
command -v iptables >/dev/null || PKGS+=(iptables)
NEW_NM="no"
if ! command -v nmcli >/dev/null; then NEW_NM="yes"; PKGS+=(network-manager wpasupplicant); fi
if [ "$NEED_OVERLAY" = "yes" ] && ! command -v dtc >/dev/null; then PKGS+=(device-tree-compiler); fi
if [ "$NEW_NM" = "yes" ] && systemctl is-enabled --quiet systemd-networkd 2>/dev/null; then
    # NetworkManager is only added for usb0 (and Wi-Fi); Ethernet stays with systemd-networkd
    install -d /etc/NetworkManager/conf.d
    printf '%s\n' '[keyfile]' 'unmanaged-devices+=interface-name:eth*;interface-name:end*' \
        > /etc/NetworkManager/conf.d/10-ethernet-stays-networkd.conf
fi
if [ ${#PKGS[@]} -gt 0 ]; then
    echo "Installing: ${PKGS[*]}"
    apt-get update -qq
    DEBIAN_FRONTEND=noninteractive apt-get install -y -qq --no-install-recommends "${PKGS[@]}"
fi
if [ "$NEW_NM" = "yes" ]; then systemctl enable --now NetworkManager; fi

if [ "$NEED_OVERLAY" = "yes" ]; then
    command -v armbian-add-overlay >/dev/null || { echo "armbian-add-overlay not found: the RK3318 overlay needs Armbian."; exit 1; }
    armbian-add-overlay "$HERE/overlays/$OVERLAY.dts"
    REBOOT="yes"
fi

# Settings read at boot by usb-gadget.service and usb-gadget-dhcp.service
if [ -f "$CONF" ] && grep -q '^SUBNET=' "$CONF"; then
    sed -i "s/^SUBNET=.*/SUBNET=$SUBNET/" "$CONF"
else
    cat > "$CONF" <<EOF
# armbian-usb-otg-gadget settings, read at boot. Boxes that share a laptop need different
# subnets; change it with: sudo ./install.sh --subnet 192.168.N  (then reboot)
SUBNET=$SUBNET
# Optional fixed MACs. Default: 02:1a:11:00:NN:01 (box) and 02:1a:11:00:NN:02 (laptop),
# NN = last number of SUBNET in hex.
#DEV_MAC=
#HOST_MAC=
EOF
fi
if ip -4 -o addr show | awk -v s="$SUBNET." '$2 != "usb0" && index($4, s) == 1 {f = 1} END {exit !f}'; then
    echo "Warning: another network on this box already uses $SUBNET.x; pick another --subnet."
fi

install -m 755 "$HERE/files/usb-gadget.sh" /usr/local/sbin/usb-gadget.sh
install -m 644 "$HERE/files/usb-gadget.service" /etc/systemd/system/usb-gadget.service
install -m 644 "$HERE/files/usb-gadget-dhcp.service" /etc/systemd/system/usb-gadget-dhcp.service
install -m 644 "$HERE/files/usb-gadget-unbind.service" /etc/systemd/system/usb-gadget-unbind.service
install -m 644 "$HERE/files/86-usb-gadget-managed.rules" /etc/udev/rules.d/86-usb-gadget-managed.rules
if [ "$AUTOLOGIN" = "yes" ]; then
    install -d /etc/systemd/system/serial-getty@ttyGS0.service.d
    install -m 644 "$HERE/files/serial-autologin.conf" /etc/systemd/system/serial-getty@ttyGS0.service.d/autologin.conf
fi
# Older versions used NetworkManager "shared" mode, which also enables forwarding + NAT
rm -f /etc/NetworkManager/dnsmasq-shared.d/usb-gadget.conf

udevadm control --reload-rules
systemctl daemon-reload

# A gadget that is already running keeps its MACs and address until the next boot
G=/sys/kernel/config/usb_gadget/otgbox/functions/ncm.usb0
if [ -r "$G/host_addr" ]; then
    # shellcheck source=/dev/null
    want="$(. "$CONF"; printf '%s' "${HOST_MAC:-02:1a:11:00:$(printf '%02x' "${SUBNET##*.}"):02}")"
    [ "$(tr -d '\0\n' < "$G/host_addr")" = "$want" ] || REBOOT="yes"
fi
if [ -e /sys/class/net/usb0 ]; then
    addr="$(ip -4 -o addr show dev usb0)"
    [[ "$addr" == *" $SUBNET.1/24 "* ]] || REBOOT="yes"
fi

if [ "$REBOOT" = "yes" ]; then
    # Only change what is read at boot; the running link stays as it is until the reboot
    systemctl enable usb-gadget.service serial-getty@ttyGS0.service usb-gadget-dhcp.service
else
    systemctl enable --now usb-gadget.service
    systemctl enable --now serial-getty@ttyGS0.service
    systemctl enable usb-gadget-dhcp.service   # started whenever usb0 exists
fi
# Harmless to start now (it only acts at shutdown), so even the next reboot is quick
systemctl enable --now usb-gadget-unbind.service

# usb0: static address only, no routing/NAT
ADDR="$SUBNET.1/24"
if nmcli connection show usb-gadget >/dev/null 2>&1; then
    nmcli connection modify usb-gadget ipv4.method manual ipv4.addresses "$ADDR" \
        ipv4.gateway "" ipv6.method ignore connection.autoconnect yes
else
    nmcli connection add type ethernet ifname usb0 con-name usb-gadget \
        ipv4.method manual ipv4.addresses "$ADDR" ipv6.method ignore connection.autoconnect yes >/dev/null
fi
if [ "$REBOOT" = "no" ]; then
    udevadm trigger --action=change /sys/class/net/usb0 2>/dev/null || true
    nmcli device set usb0 managed yes 2>/dev/null || true
    nmcli connection up usb-gadget >/dev/null 2>&1 || true
    systemctl restart usb-gadget-dhcp.service 2>/dev/null || true
fi

echo "USB link: box $SUBNET.1, the laptop gets $SUBNET.100-200 by DHCP (no gateway, no DNS)."
if [ "$REBOOT" = "yes" ]; then
    echo "Done. Reboot once (sudo reboot), then plug the box's USB-OTG port into a laptop:  ssh root@$SUBNET.1"
else
    echo "Done. Plug the box's USB-OTG port into a laptop, then:  ssh root@$SUBNET.1"
fi
