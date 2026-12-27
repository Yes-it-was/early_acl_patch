# Linux Bluetooth: early ACL data (v4)

**Hardware testers wanted.** [Download the v4 patch](https://raw.githubusercontent.com/Yes-it-was/early_acl_patch/v4/bluetooth-early-acl-v4.patch) · [Report test results](https://github.com/Yes-it-was/early_acl_patch/issues/new)

Some Bluetooth controllers deliver ACL data before the host receives the
Connection Complete event. Linux can then discard the first packet because
it doesn't know the connection handle yet. For example, a lost ATT Exchange
MTU Request can interrupt GATT setup. One [LE central report](https://lore.kernel.org/linux-bluetooth/20261226090255.30379-1-yoan.dimitrov@gmail.com/)
measured a 12 ms gap.

This patch buffers early packets for up to 50 ms from the first packet for
each unknown handle. Once an LE or BR/EDR connection accepts the handle,
the timeout ends. L2CAP delivers the packets in order after configuration
and any pending encryption key size check.

## Apply the patch

The base is `bluetooth-next.git` commit `0c7c851510a20a7151e0df64861ed380f17e07dc`.
For a fresh test tree, start in an empty directory:

```sh
curl -fLO https://raw.githubusercontent.com/Yes-it-was/early_acl_patch/v4/bluetooth-early-acl-v4.patch
git init linux-early-acl
cd linux-early-acl
git fetch --depth=1 https://git.kernel.org/pub/scm/linux/kernel/git/bluetooth/bluetooth-next.git 0c7c851510a20a7151e0df64861ed380f17e07dc
git switch -c test-early-acl-v4 FETCH_HEAD
git apply --check ../bluetooth-early-acl-v4.patch
git apply ../bluetooth-early-acl-v4.patch
```

Build and boot the test kernel using your distribution's usual process.
Keep a working kernel available to boot if needed. For an A/B comparison,
use the same kernel configuration and hardware with and without the patch.

## What to test

1. Repeat a connection sequence that previously failed. If possible, run
   `sudo btmon` before connecting and watch for incoming ACL data followed
   by Connection Complete for the same handle.
2. Check whether the peer gets a response and setup completes. For an early
   ATT Exchange MTU Request, look for the matching response. The original
   event order can still appear in `btmon` because it captures packets
   before L2CAP buffers them.
3. Compare successes and attempts on each kernel. Reports from LE central,
   LE peripheral, and incoming or outgoing BR/EDR connections are useful.

In your [test report](https://github.com/Yes-it-was/early_acl_patch/issues/new),
include the adapter model or USB ID, peer device, role, kernel version,
`CONFIG_HZ` if known, and results before and after patching. Include the
timing gap and relevant kernel messages if available. Remove addresses,
keys and private payloads before sharing any trace excerpts.

An optional [two-adapter test bench](https://github.com/Yes-it-was/btusb_interupt_bulk_sync_bench)
can help reproduce the MTU race. Read its warning first: it resets controllers,
restarts Bluetooth and can remove pairing records.

## Validation so far

GCC and Clang Bluetooth builds with `W=1`, strict checkpatch, and 19 synthetic
KUnit cases on User-Mode Linux with lockdep passed. The tests covered FIFO
ordering, fragmentation, expiry, blocking, readiness changes and teardown.
Physical controller testing is still pending.
