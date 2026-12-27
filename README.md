# Linux Bluetooth: early ACL packets (v4)

[Patch v4](bluetooth-early-acl-v4.patch) buffers ACL packets that arrive before
HCI Connection Complete. Linux waits up to 50 ms for each unknown handle.

All 19 KUnit tests passed. The kernel boots in QEMU. Hardware testing is pending.

## Install

The installer builds a separate kernel on x86-64 Debian, Ubuntu, Fedora
or Arch Linux. Allow 20 GiB for the build and 200 MiB in `/boot`.
Run as a regular user.

```sh
git clone https://github.com/Yes-it-was/early_acl_patch.git
cd early_acl_patch
./diagnose.sh
./install.sh
```

Keep your original kernel bootable. The installer skips external modules.

- **Secure Boot:** use `./install.sh --build-only` and sign the kernel before installing.
- **Arch:** update the GRUB configuration or add a systemd-boot entry for
  `vmlinuz-linux-early-acl-v4` and `initramfs-linux-early-acl-v4.img`.
- **Missing kernel config:** use `KERNEL_CONFIG=/path/to/config ./install.sh --build-only`.

## Test

Boot `7.3.0-early-acl-v4`, reconnect the device and run `./diagnose.sh` again.
[Report results](https://github.com/Yes-it-was/early_acl_patch/issues/new?template=hardware-test.md)
with the adapter, device and connection success rate before and after patching.

## Uninstall

Boot your original kernel and run `./uninstall.sh`.
