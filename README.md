# armbian-usb-otg-gadget

Control a headless Armbian TV box from a laptop with **one USB cable** — no Ethernet,
keyboard or screen needed.

The box's **USB-OTG** port is switched to USB device mode and shows up on the laptop as:

- a **USB network adapter** (NCM): the box is `192.168.7.1`, the laptop gets an address
  by DHCP, so `ssh root@192.168.7.1` just works;
- a **USB serial console** (ACM): a shell even when networking is broken.

The DHCP on the USB link hands out **no default route and no DNS**, so the laptop keeps
using its own Wi-Fi for the internet.

## Tested on

| Item | Value |
|---|---|
| SoC | Amlogic S905W (GXL), board marked `Q5W2 V1.0` |
| OS | Armbian 26.11 (Debian 13 trixie), ophub build, kernel `6.12.120-ophub` |
| Device tree | `meson-gxl-s905w-tx3-mini.dtb` |
| Laptop | Ubuntu 24.04 with NetworkManager, USB-C port |
| Cable | USB-A (box, USB-OTG port) to USB-C (laptop) |

It should work on other Amlogic GXL/G12 boxes whose USB glue exposes a role switch
(`/sys/class/usb_role/*/role`) and whose kernel has `CONFIG_USB_DWC2_DUAL_ROLE`,
`CONFIG_USB_LIBCOMPOSITE` and `CONFIG_USB_CONFIGFS_NCM/ACM`.

## Install (on the box)

```bash
git clone https://github.com/huthaifa-foudeh/armbian-usb-otg-gadget.git
cd armbian-usb-otg-gadget
sudo ./install.sh              # or: sudo ./install.sh --autologin
```

`--autologin` makes the serial console log in as root with no password. Use it only on a
personal box where anyone with physical access may be root.

What it sets up:

| File | Purpose |
|---|---|
| `/usr/local/sbin/usb-gadget.sh` | sets the OTG role to `device`, builds the configfs gadget (NCM + ACM) |
| `usb-gadget.service` | runs it at every boot |
| `86-usb-gadget-managed.rules` | lets NetworkManager manage `usb0` (it ignores gadget links by default) |
| NM connection `usb-gadget` | static `192.168.7.1/24` on `usb0` — no forwarding, no NAT |
| `usb-gadget-dhcp.service` | small dnsmasq bound to `usb0` only: hands the laptop an address, with no gateway and no DNS |
| `serial-getty@ttyGS0` | login on the USB serial console |

`dnsmasq-base` (the binary only, not the system dnsmasq service) is installed if missing.

The USB link is deliberately not routed: a host plugged into the cable can reach the box,
but cannot use the box to reach the box's other networks (no NAT, and forwarded traffic
to/from `usb0` is dropped even on images that enable `ip_forward` globally). The USB serial number is an
app-specific hash of the machine ID, so the real `/etc/machine-id` is not exposed.

## Use (from the laptop)

1. Power the box from its normal power supply.
2. Plug the cable into the box's **USB-OTG** port and the laptop.
3. Wait about a minute, then:

```bash
ssh root@192.168.7.1
# serial console instead (the number may differ):
screen /dev/ttyACM0 115200
```

## Notes

- With Amlogic's vendor U-Boot, if the cable is already connected at power-on, the
  bootloader first waits in its USB burning mode (about 30 s) before booting Linux.
- While the gadget runs, the USB-OTG port cannot be used for USB sticks or keyboards;
  use the other USB port.
- `sudo ./uninstall.sh` removes everything and puts the port back in host mode.

## License

MIT, Copyright (c) 2026 Huthaifa Foudeh. See `LICENSE`.
