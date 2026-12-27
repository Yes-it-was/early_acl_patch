# SPDX-License-Identifier: GPL-2.0-only
# shellcheck shell=bash
# shellcheck disable=SC2034
# Shared by the installer, diagnostics and removal tool.

die() { echo "early-acl: $*" >&2; exit 1; }

select_kernel() {
	case "$1" in
	v4|baseline) ;;
	*) die "Unknown test kernel: $1" ;;
	esac
	suffix="-early-acl-$1"
	release="7.3.0$suffix"
	arch_package="linux$suffix"
	deb_package="linux-image-$release"
	rpm_version=${release//-/_}
}

platform() {
	[[ $(uname -m) == x86_64 ]] || die "The package helper supports x86-64 only."
	[[ -r /etc/os-release ]] || die "Cannot identify the distribution."
	# shellcheck source=/dev/null
	. /etc/os-release
	case "$ID" in
	fedora)
		[[ ! -e /run/ostree-booted ]] || die "Immutable Fedora systems are unsupported."
		format=rpm ;;
	debian|ubuntu) format=deb ;;
	arch) format=arch ;;
	*) die "Use the manual patch instructions on $ID." ;;
	esac
}

kernel_config() {
	local kernel
	kernel=$(uname -r)
	if [[ -r /proc/config.gz ]]; then
		gzip -dc /proc/config.gz
	elif [[ -r /boot/config-$kernel ]]; then
		cat "/boot/config-$kernel"
	elif [[ -r /lib/modules/$kernel/build/.config ]]; then
		cat "/lib/modules/$kernel/build/.config"
	else
		return 1
	fi
}

secure_boot() {
	local flag=/sys/firmware/efi/efivars/SecureBoot-8be4df61-93ca-11d2-aa0d-00e098032b8c
	if [[ ! -d /sys/firmware/efi ]]; then
		echo "legacy BIOS"
	elif [[ -r $flag ]]; then
		case $(od -An -j4 -N1 -tu1 "$flag" | tr -d ' ') in
		0) echo disabled ;;
		1) echo enabled ;;
		*) echo unknown ;;
		esac
	else
		echo unknown
	fi
}
