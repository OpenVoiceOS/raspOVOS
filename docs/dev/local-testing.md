# Test images locally & in CI

CI and your laptop run the **byte-identical commands** — every workflow
calls the same `make` targets you do. If it is green locally, it is green
in CI.

```bash
make lint                          # shellcheck over the whole repo
sudo make test-static IMG=out.img.xz          # Tier 1  (~2 min)
sudo make test-chroot IMG=out.img.xz VARIANT=lite   # Tier 2  (~10 min)
sudo make test-boot   IMG=out.img.xz          # Tier 3  (~20-40 min)
```

All three accept `.img` or `.img.xz`. See [CI tiers](ci-tiers.md) for
what each tier checks and how to extend it.

## Prerequisites

| Distro | Packages |
|--------|----------|
| Debian/Ubuntu | `qemu-system-arm qemu-user-static expect xz-utils mtools systemd-container` |
| Arch | `qemu-system-aarch64 qemu-user-static expect xz mtools systemd` |

You don't need to build the image yourself — grab any published one:

```bash
wget https://github.com/OpenVoiceOS/raspOVOS/releases/download/<release>/raspOVOS-DEV-bookworm-arm64-lite.img.xz
```

## Which tier when

- Touched an **overlay, unit file or provisioning script** → Tier 1 + 2.
- Touched **first-boot behavior, service ordering, anything systemd-runtime**
  → also Tier 3.
- Touched **docs only** → none (the docs build checks itself).

## Boot it yourself (interactive qemu)

`make test-boot` is unattended; when you want a **shell inside the booted
image** — poke at services, talk to the message bus — drive qemu by hand.
The recipe below is exactly what Tier 3 automates, and every quirk in it
was learned the hard way:

- The Pi kernel has **no virtio drivers** and its only PCI controller
  driver is `pcie-brcmstb`, so the generic `virt` machine shows it no
  disk, ever. You must use qemu's real Pi model, `-M raspi3b`
  (the lite image officially targets Pi 3; RAM is fixed at 1 GiB).
- The raspi3b SD controller requires a **power-of-two disk size**.
- The shipped **initramfs panics** under raspi3b (`Attempted to kill
  init!`) — skip it; ext4, mmc and pl011 are all built into the kernel.
- First boot must run Raspberry Pi OS's **firstboot init** (user config,
  ssh switch, filesystem resize) before systemd can boot normally — on
  real hardware `cmdline.txt` arranges this; with `-kernel` you pass it
  yourself, once.

```bash
# 1. unpack and pad the image (8 GiB is the next power of two)
xz -dk raspOVOS-DEV-bookworm-arm64-lite.img.xz
mv raspOVOS-DEV-bookworm-arm64-lite.img disk.img
truncate -s 8G disk.img

# 2. pull kernel + dtb out of the FAT boot partition — no root needed
#    (offset = start sector 16384 x 512 bytes)
mcopy -n -i disk.img@@8388608 ::kernel8.img kernel8.img
mcopy -n -i disk.img@@8388608 ::bcm2710-rpi-3-b.dtb pi3.dtb

# 3. enable ssh in the guest (the stock Pi OS boot-partition flag file)
touch ssh && mcopy -o -i disk.img@@8388608 ssh ::ssh

# 4. stage 1 — run the firstboot init once; qemu exits when it's done
qemu-system-aarch64 -M raspi3b \
  -kernel kernel8.img -dtb pi3.dtb \
  -append "earlycon=pl011,mmio32,0x3f201000 console=ttyAMA0,115200 root=/dev/mmcblk0p2 rootfstype=ext4 rootwait init=/usr/lib/raspberrypi-sys-mods/firstboot" \
  -drive file=disk.img,format=raw,if=sd \
  -no-reboot -nographic -serial mon:stdio

# 5. stage 2 — normal boot, with ssh forwarded to localhost:2222
qemu-system-aarch64 -M raspi3b \
  -kernel kernel8.img -dtb pi3.dtb \
  -append "earlycon=pl011,mmio32,0x3f201000 console=ttyAMA0,115200 root=/dev/mmcblk0p2 rootfstype=ext4 rootwait" \
  -drive file=disk.img,format=raw,if=sd \
  -netdev user,id=net0,hostfwd=tcp::2222-:22 -device usb-net,netdev=net0 \
  -nographic -serial mon:stdio
```

Log in on the serial console (or `ssh -p 2222 ovos@localhost`) as
`ovos` / `ovos`. TCG emulation of a Pi 3 is slow — expect several
minutes to the login prompt, longer for the OVOS stack to settle.

### Poking at OVOS inside the guest

```bash
systemctl --user list-units 'ovos-*'      # everything should be active
journalctl --user -u ovos-core -f          # watch the brain
ovos-cli-client                            # type an utterance, see the reply
ls-skills                                  # what's installed
```

`earlycon=pl011,mmio32,0x3f201000` in `-append` prints from the first
instruction, before the pl011 driver probe.

## Testing without a full build

Tier 1's assertion engine can run against any unpacked rootfs directory —
useful for testing new assertions without a 40-minute build:

```bash
RASPOVOS_CI_ROOTFS=/path/to/rootfs ./scripts/ci/assert_image.sh -
```

## The rule for new test infra

Any new check must be **proven to fail** on an injected defect before it
counts as done (rename a unit, break a config, point at a missing model —
then show the red run). A check that has never failed proves nothing.

## What CI cannot see

Tier 3 boots the qemu `raspi3b` machine, not real Pi hardware: firmware,
Pi 4/5 device-tree, HATs, actual audio and Wi-Fi are **not** exercised.
Those live in the [release checklist](release-checklist.md), executed by
a human on real hardware before a stable release.
