# Linux Bluetooth: test the early ACL fix (v4)

Does your Bluetooth mouse or keyboard connect and then freeze? Does GATT
discovery miss services? If the kernel logs this message **at connection
time**, your controller may be delivering the first data packet early:

```text
Bluetooth: hci0: ACL packet for unknown connection handle 16
```

V4 holds early packets until Linux recognizes the connection. You can test
it by installing a separate kernel alongside your current one.

**Hardware testers wanted.** [Report your results](https://github.com/Yes-it-was/early_acl_patch/issues/new?template=hardware-test.md) · [Download the patch](https://raw.githubusercontent.com/Yes-it-was/early_acl_patch/v4/bluetooth-early-acl-v4.patch)

## 1. Check your system

```sh
git clone https://github.com/Yes-it-was/early_acl_patch.git
cd early_acl_patch
./diagnose.sh
```

This read-only check shows the adapter, kernel, Secure Boot status and a
count of unknown-handle messages when logs are readable. It needs no root
access and uploads nothing. Reconnect the device and run it again. An
increased count is a clue; other problems can produce the same message.

## 2. Install the test kernel

On **x86-64 Fedora, Debian, Ubuntu or Arch Linux**, run as your usual user:

```sh
./install.sh
```

The script uses `sudo` for package installation. It offers to install missing
build dependencies, downloads the pinned kernel
source (about 300 MiB), verifies the patched source tree and builds a package.
It asks before installing. Allow about **20 GiB** of workspace, **200 MiB**
in `/boot` and time for a full kernel build. Use `JOBS=4 ./install.sh` to
limit CPU use.

**Keep your normal kernel bootable.** This is an experimental kernel. Your
distribution may select it by default. The script never reboots the machine.
Have a way to use the boot menu without Bluetooth.

- **Fedora, Debian and Ubuntu:** check the kernel and initramfs were created
  and your bootloader picked up the new entry. Immutable Fedora is unsupported.
- **Arch with mkinitcpio:** refresh GRUB with `sudo grub-mkconfig -o /boot/grub/grub.cfg`
  if that is your GRUB config path. For systemd-boot, copy your working
  Linux entry under `/boot/loader/entries/` to a new file. Change its title,
  `linux` path to `/vmlinuz-linux-early-acl-v4` and kernel `initrd` path to
  `/initramfs-linux-early-acl-v4.img`. Keep your options and microcode lines.
- **Secure Boot:** automatic installation stops if the kernel would need
  signing or the status is unknown. Use `./install.sh --build-only` and
  your normal kernel signing process. The script leaves Secure Boot settings alone.
- **External drivers:** only the kernel image and in-tree modules are
  installed. If you depend on external modules such as ZFS for your root
  filesystem, use your distribution's kernel build process instead.

## 3. Reboot and test

Select **`7.3.0-early-acl-v4`** in the boot menu. From this directory, run:

```sh
./diagnose.sh
```

Look for `Running the v4 test kernel`. Repeat the same connections you tried
before. Check that setup completes and the device still works after a minute,
after idle time and on reconnect. Compare successes out of total attempts.

[Send a hardware report](https://github.com/Yes-it-was/early_acl_patch/issues/new?template=hardware-test.md)
even if nothing changed. LE central, LE peripheral and incoming or outgoing
BR/EDR results are all useful. Review any logs before posting.

## 4. Go back to your normal kernel

Reboot, select your distribution kernel and run:

```sh
./uninstall.sh
```

The script refuses to remove the running kernel. On Arch, remove any manual
test entry or regenerate the GRUB menu. You can delete `.build/` in this
clone to reclaim disk space. This snapshot gets no automatic kernel updates.

## Why a separate kernel?

The [btusb workaround](https://github.com/caiolombello/btusb-early-acl-fix)
changes a USB driver. This patch changes the Bluetooth core, L2CAP and
structures that drivers access directly. Mixing different layouts can crash
the kernel. Building the core and drivers together keeps them compatible.
There is no live reload or DKMS override. Avoid combining the two fixes.

Some controllers deliver ACL data before Connection Complete tells Linux
which peer owns the handle. Dropping the first packet can lose an ATT
Exchange MTU Request. One [LE central report](https://lore.kernel.org/linux-bluetooth/20261226090255.30379-1-yoan.dimitrov@gmail.com/)
measured a 12 ms gap. V4 waits up to 50 ms from the first packet for each
unknown handle. Once the connection accepts the handle, the deadline ends.
L2CAP delivers the packets in order after configuration and any pending
encryption key size check.

## More precise testing

- **A/B comparison:** from your normal kernel, run `./install.sh --baseline`
  for the same upstream source without v4. Test `7.3.0-early-acl-baseline`
  and `7.3.0-early-acl-v4` on the same hardware. The baseline requires a
  second build and its own boot entry. Remove it with `./uninstall.sh --baseline`
  after booting your normal kernel.
- **Packet timing:** start `sudo btmon` before connecting. Look for ACL data
  arriving before Connection Complete for the same handle. `btmon` captures
  the original order before buffering. For an early ATT Exchange MTU Request,
  look for the matching response. V4 does not log each successful delivery.
  Never post raw traces containing addresses, keys or private payloads.
- **Two adapters:** the optional [test bench](https://github.com/Yes-it-was/btusb_interupt_bulk_sync_bench)
  can help reproduce the race. Read its warning: it resets controllers,
  restarts Bluetooth and can remove pairing records.

## Build options and manual patching

`./install.sh --prepare-only` downloads, verifies and configures the source.
`./install.sh --build-only` also produces a package and prints its path.
Neither uses sudo. If dependencies are missing they print the install command.
The helper looks for `/proc/config.gz`, `/boot/config-$(uname -r)` or
`/lib/modules/$(uname -r)/build/.config`. For these two modes you can supply
a plain config file with `KERNEL_CONFIG=/path/to/config`.

The helper starts with your kernel configuration, sets a unique release
suffix, omits debug info and clears distribution certificate paths. Kbuild
can then generate its own module signing key. For a manual build against
`bluetooth-next.git`, start in an empty directory:

```sh
curl -fLO https://raw.githubusercontent.com/Yes-it-was/early_acl_patch/v4/bluetooth-early-acl-v4.patch
git init linux-early-acl
cd linux-early-acl
git fetch --depth=1 https://git.kernel.org/pub/scm/linux/kernel/git/bluetooth/bluetooth-next.git 0c7c851510a20a7151e0df64861ed380f17e07dc
git switch -c test-early-acl-v4 FETCH_HEAD
git apply --check ../bluetooth-early-acl-v4.patch
git apply ../bluetooth-early-acl-v4.patch
```

Build and install with your distribution's usual kernel tools. Use a unique
release suffix so the test kernel has its own modules directory.

## Validation so far

GCC and Clang Bluetooth builds with `W=1`, strict checkpatch and 19 synthetic
KUnit cases on User-Mode Linux with lockdep passed. The package helpers
produced packages in Fedora 44, Debian 13, Ubuntu 24.04 and Arch containers
with a minimal x86-64 configuration. All four kernels booted in QEMU with a
test initramfs and loaded the patched Bluetooth core and `btusb`. Package
installation and removal were tested in the containers. Full distribution
configurations, bootloader integration and physical controllers still need
testing.
