# armbian-usb-otg-gadget

Control a headless Armbian TV box from a laptop with **one USB cable** — no Ethernet,
keyboard or screen needed.

The box's **USB-OTG** port is switched to USB device mode and shows up on the laptop as:

- a **USB network adapter** (NCM): the box is `192.168.7.1`, the laptop gets an address
  by DHCP, so `ssh root@192.168.7.1` just works;
- a **USB serial console** (ACM): a shell even when networking is broken.

The DHCP on the USB link hands out **no default route and no DNS**, so the laptop keeps
using its own Wi-Fi for the internet. Several boxes can share one laptop, each on its own
subnet (see [below](#several-boxes-on-one-laptop)).

## Tested on

| Item | Amlogic box | Rockchip box |
|---|---|---|
| SoC | Amlogic S905W (GXL), board marked `Q5W2 V1.0` | Rockchip RK3318, H96 Max |
| OS | Armbian 26.11 (Debian 13 trixie), ophub build | Armbian community 26.11 (Debian 13 trixie) |
| Kernel | `6.12.120-ophub` | `6.18.64-current-rockchip64` |
| Device tree | `meson-gxl-s905w-tx3-mini.dtb` | `rk3318-box.dtb` + this kit's overlay |
| Laptop | Ubuntu 24.04 with NetworkManager, USB-C port | same |
| Cable | USB-A (box, USB-OTG port) to USB-C (laptop) | same |

Other Amlogic GXL/G12 boxes should work if their USB glue exposes a role switch
(`/sys/class/usb_role/*/role`) and the kernel has `CONFIG_USB_DWC2_DUAL_ROLE`,
`CONFIG_USB_LIBCOMPOSITE` and `CONFIG_USB_CONFIGFS_NCM/ACM`.

Other RK3318/RK3328 boxes that use Armbian's `rk3318-box` device tree should work too.
`install.sh` adds the Rockchip overlay only when the board matches it (OTG controller at
`ff580000`, its 5 V switch on `GPIO0_A2`); for another board, adapt
`overlays/rk3318-otg-peripheral.dts` first.

## Install (on the box)

```bash
git clone https://github.com/huthaifa-foudeh/armbian-usb-otg-gadget.git
cd armbian-usb-otg-gadget
sudo ./install.sh              # or: sudo ./install.sh --autologin --subnet 192.168.9
```

- `--autologin` makes the serial console log in as root with no password. Use it only on
  a personal box where anyone with physical access may be root.
- `--subnet 192.168.N` puts the box at `192.168.N.1` instead of `192.168.7.1`. Running
  `install.sh` again keeps the subnet chosen before.
- On Rockchip boxes the first install ends with **one reboot**, for the device-tree overlay.
  `install.sh` also says when a reboot is needed elsewhere (a new subnet, for example).
- Missing packages are installed with apt, so the box needs internet once: `dnsmasq-base`
  (the binary only, not the system dnsmasq service), `iptables`, `device-tree-compiler`
  (Rockchip), and on images without NetworkManager `network-manager` + `wpasupplicant`.
  In that last case Ethernet stays with systemd-networkd; NetworkManager only takes `usb0`
  (and Wi-Fi, if you set it up with `nmcli`).

What it sets up:

| File | Purpose |
|---|---|
| `/usr/local/sbin/usb-gadget.sh` | sets the OTG role to `device` where there is a role switch, builds the configfs gadget (NCM + ACM) |
| `usb-gadget.service` | runs it at every boot |
| `/etc/default/usb-gadget` | the subnet, and optional fixed MAC addresses |
| `86-usb-gadget-managed.rules` | lets NetworkManager manage `usb0` (it ignores gadget links by default) |
| NM connection `usb-gadget` | static `<subnet>.1/24` on `usb0` — no forwarding, no NAT |
| `usb-gadget-dhcp.service` | small dnsmasq bound to `usb0` only: hands the laptop an address, with no gateway and no DNS |
| `serial-getty@ttyGS0` | login on the USB serial console |
| `usb-gadget-unbind.service` | unbinds the gadget early at shutdown, so a serial-console shell whose output nobody read cannot delay shutdown by 90 s |
| overlay `rk3318-otg-peripheral` (Rockchip only) | added with `armbian-add-overlay`: OTG port in device mode, its 5 V output off |

The USB link is deliberately not routed: a host plugged into the cable can reach the box,
but cannot use the box to reach the box's other networks (no NAT, and forwarded traffic
to/from `usb0` is dropped even on images that enable `ip_forward` globally). The USB serial number is an
app-specific hash of the machine ID, so the real `/etc/machine-id` is not exposed.

## Use (from the laptop)

1. Power the box from its own power supply.
2. Plug the cable into the box's **USB-OTG** port and the laptop.
3. Wait about a minute, then:

```bash
ssh root@192.168.7.1           # or <subnet>.1 if you chose another subnet
# serial console instead (the number may differ):
screen /dev/ttyACM0 115200
```

## Several boxes on one laptop

Give every box its own subnet when you install it:

```bash
sudo ./install.sh --subnet 192.168.9      # this box: ssh root@192.168.9.1
```

The USB MAC addresses follow the subnet: `02:1a:11:00:NN:01` on the box and
`02:1a:11:00:NN:02` on the laptop, where `NN` is the subnet's last number in hex. Each box
therefore shows up on the laptop as its own interface, for example `enx021a11000902` for
`192.168.9`. To move a box to another subnet later, run `install.sh --subnet ...` again and
reboot. Fixed MACs can be set in `/etc/default/usb-gadget` instead.

## Rockchip RK3318 notes

- The USB-OTG port is the USB 2.0 port that Rockchip loader mode also uses (on the
  H96 Max, the black one).
- Armbian's `rk3318-box` device tree uses that port as a host port and keeps its 5 V output
  (`vcc_otg_vbus`) always on. A USB-C laptop then sees a power source, becomes a power sink
  and never acts as USB host. The overlay switches the port to device mode, disables that
  regulator and holds `GPIO0_A2` low.
- `uninstall.sh` removes the overlay too; reboot afterwards to get the host port, and its
  5 V output, back.

## Notes

- With Amlogic's vendor U-Boot, if the cable is already connected at power-on, the
  bootloader first waits in its USB burning mode (about 30 s) before booting Linux.
- While the gadget runs, the USB-OTG port cannot be used for USB sticks or keyboards;
  use the other USB port.
- `sudo ./uninstall.sh` removes the gadget setup and puts the port back in host mode
  (after a reboot on Rockchip). Packages that `install.sh` added stay installed.

## License

MIT, Copyright (c) 2026 Huthaifa Foudeh. See `LICENSE`.
