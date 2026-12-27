#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
set -euo pipefail
# shellcheck source=common.sh
source "$(dirname -- "$0")/common.sh"
export LC_ALL=C

case "$*" in
"") select_kernel v4 ;;
--baseline) select_kernel baseline ;;
-h|--help) echo "Usage: ./uninstall.sh [--baseline]"; exit 0 ;;
*) die "Usage: ./uninstall.sh [--baseline]" ;;
esac

platform
[[ $(uname -r) != "$release" ]] || die "Boot your normal kernel before removing $release."
case "$format" in
rpm)
	package=$(rpm -q --qf '%{NAME}-%{VERSION}-%{RELEASE}.%{ARCH}\n' --whatprovides "kernel-$release") ||
		die "$release is not installed."
	[[ $package == "kernel-$rpm_version-"*.x86_64 && $package != *$'\n'* ]] ||
		die "Unexpected RPM provider for $release."
	remove=(rpm -e "$package") ;;
deb)
	# Allow removal after a failed post-install hook as well.
	state=$(dpkg-query -W -f='${db:Status-Status}' "$deb_package" 2>/dev/null) ||
		die "$deb_package is not installed."
	[[ $state != not-installed ]] || die "$deb_package is not installed."
	remove=(dpkg --purge "$deb_package") ;;
arch)
	pacman -Q "$arch_package" >/dev/null 2>&1 || die "$arch_package is not installed."
	remove=(pacman -R "$arch_package") ;;
esac

echo "Remove only the $release test package: ${remove[*]}"
read -r -p "Continue? [y/N] " answer
[[ $answer == [yY] ]] || exit 0
if (( EUID != 0 )); then
	remove=(sudo "${remove[@]}")
fi
"${remove[@]}"
if [[ $format == arch ]]; then
	echo "Remove any manual $arch_package boot entry or refresh the GRUB menu."
fi
echo "Removed $release. Local build files remain in .build/."
