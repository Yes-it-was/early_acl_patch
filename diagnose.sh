#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# Read-only: no sudo, Bluetooth commands, packet capture or uploads.
set -eu
# shellcheck source=common.sh
source "$(dirname -- "$0")/common.sh"
export LC_ALL=C

kernel=$(uname -r)
select_kernel v4
echo "Kernel: $kernel ($(uname -m))"
case "$kernel" in
"$release") echo "Running the v4 test kernel" ;;
7.3.0-early-acl-baseline) echo "Running the unpatched baseline" ;;
*)
	if [[ -d /lib/modules/$release ]]; then
		echo "v4 is installed. Select $release at boot to test it."
	else
		echo "No v4 test kernel detected."
	fi ;;
esac
echo "Secure Boot: $(secure_boot)"
if config=$(kernel_config); then
	grep -E '^CONFIG_(HZ|BT|BT_HCIBTUSB|BT_LE|BT_BREDR)=' <<< "$config" || :
else
	echo "Running kernel configuration unavailable."
fi

shopt -s nullglob
adapters=(/sys/class/bluetooth/hci[0-9]*)
if (( ${#adapters[@]} == 0 )); then
	echo "No Bluetooth adapter detected."
fi
for hci in "${adapters[@]}"; do
	[[ ${hci##*/} =~ ^hci[0-9]+$ ]] || continue
	driver=$(readlink "$hci/device/driver" || echo unknown)
	usb=$hci/device/..
	ident=
	if [[ -r $usb/idVendor && -r $usb/idProduct ]]; then
		ident=" USB $(<"$usb/idVendor"):$(<"$usb/idProduct")"
	fi
	echo "${hci##*/}: ${driver##*/}$ident"
done
if [[ -e /sys/module/btusb/parameters/early_acl_hold_ms ]]; then
	echo "Another early-ACL workaround is present in btusb. This can affect comparisons."
fi

# Print a count, never raw log messages or peer addresses. An unreadable
# journal is different from a readable one with no matching messages.
count_errors() {
	awk '/ACL packet for unknown connection handle/ {n++}
	     END { if (NR) print n+0 }'
}
count=$(journalctl -q -b -k --no-pager -o cat 2>/dev/null | count_errors)
if [[ -n $count ]]; then
	echo "Unknown-handle ACL messages this boot: $count"
elif count=$(dmesg 2>/dev/null | count_errors) && [[ -n $count ]]; then
	echo "Unknown-handle ACL messages in the kernel ring buffer: $count"
else
	echo "Kernel log unavailable. To check locally:"
	echo "  sudo journalctl -k -b -g 'ACL packet for unknown connection handle'"
fi
