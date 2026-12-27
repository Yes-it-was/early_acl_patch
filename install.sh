#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
set -euo pipefail
export LC_ALL=C
export PATH="$PATH:/usr/sbin:/sbin"
here=$(cd -- "$(dirname -- "$0")" && pwd -P)
# shellcheck source=common.sh
source "$here/common.sh"

usage() {
	cat <<'EOF'
Usage: ./install.sh [--baseline] [--build-only | --prepare-only]
  Default: build v4 and offer to install it alongside your current kernel.
  --baseline      Use the same upstream commit without the patch.
  --build-only    Create a package without sudo or installation.
  --prepare-only  Fetch, verify and configure the source without building a package.
Run as your normal user. Set JOBS=4 to limit parallel builds.
EOF
}

variant=v4
mode=install
for arg in "$@"; do
	case "$arg" in
	--baseline) variant=baseline ;;
	--build-only|--prepare-only)
		[[ $mode == install ]] || die "Choose only one build mode."
		mode=$arg ;;
	-h|--help) usage; exit 0 ;;
	*) usage >&2; exit 2 ;;
	esac
done

(( EUID != 0 )) || die "Run as your normal user, without sudo."
platform
select_kernel "$variant"
[[ $here != *[[:space:]]* && $here != *:* ]] || die "Use a path without spaces or colons for Kbuild."
jobs=${JOBS:-$(nproc)}
[[ $jobs =~ ^[1-9][0-9]*$ ]] || die "JOBS must be a positive integer."
unset ARCH CROSS_COMPILE KBUILD_OUTPUT KCONFIG_CONFIG KERNELRELEASE
build="$here/.build/$variant"
base=0c7c851510a20a7151e0df64861ed380f17e07dc
upstream=https://git.kernel.org/pub/scm/linux/kernel/git/bluetooth/bluetooth-next.git

check_install() {
	local undo=./uninstall.sh
	if [[ $variant == baseline ]]; then
		undo+=" --baseline"
	fi
	command -v sudo >/dev/null || die "Install sudo or use --build-only."
	case $(secure_boot) in
	disabled|"legacy BIOS") ;;
	*) die "Cannot confirm Secure Boot is off. Use --build-only and your own signing process." ;;
	esac
	[[ $(uname -r) != "$release" && ! -e /lib/modules/$release && ! -e /boot/vmlinuz-$release ]] ||
		die "$release appears to be installed. Boot your usual kernel and run $undo first."
	[[ $(df -Pk /boot | awk 'END {print $4}') -ge 204800 ]] ||
		die "Free at least 200 MiB in /boot first."
	case "$format" in
	rpm) command -v kernel-install >/dev/null || die "Missing kernel-install." ;;
	deb) command -v update-initramfs >/dev/null || command -v dracut >/dev/null ||
		die "Missing initramfs-tools or dracut." ;;
	arch) command -v mkinitcpio >/dev/null || die "Arch installation requires mkinitcpio." ;;
	esac
}

dependencies() {
	local deps=(git bc bison flex cpio kmod openssl rsync zstd)
	local cmd states
	case "$format" in
	rpm)
		deps+=(gcc make binutils elfutils-devel elfutils-libelf-devel openssl-devel
		       dwarves perl python3 rpm-build xz)
		rpm -q --quiet "${deps[@]}" && return 0
		cmd=(dnf install) ;;
	deb)
		deps+=(build-essential debhelper libssl-dev libelf-dev libdw-dev
		       python3 xz-utils lz4 pkg-config)
		if states=$(dpkg-query -W -f='${db:Status-Status}\n' "${deps[@]}" 2>/dev/null | sort -u) &&
		   [[ $states == installed ]]; then
			return 0
		fi
		cmd=(apt-get install) ;;
	arch)
		deps+=(base-devel gettext libelf pahole perl python tar xz)
		pacman -T "${deps[@]}" >/dev/null && return 0
		cmd=(pacman -S --needed) ;;
	esac
	echo "Build dependencies: sudo ${cmd[*]} ${deps[*]}"
	[[ $mode == install ]] || die "Install the dependencies above, then retry."
	sudo "${cmd[@]}" "${deps[@]}"
}

if [[ $mode == install ]]; then
	check_install
	echo "This builds a complete $release test kernel. Keep a working boot entry."
	echo "Allow about 20 GiB of workspace and time for a kernel build."
	if [[ ! -d $build/linux && $(df -Pk "$here" | awk 'END {print $4}') -lt 12582912 ]]; then
		die "Use a filesystem with at least 12 GiB free for a fresh build."
	fi
fi
dependencies
mkdir -p "$build"
if [[ -n ${KERNEL_CONFIG:-} && $mode != install ]]; then
	cp -- "$KERNEL_CONFIG" "$build/input.config"
else
	kernel_config > "$build/input.config" ||
		die "Cannot read the running kernel config. See README.md."
fi

cd "$build"
if [[ ! -e linux ]]; then
	git init -q linux
fi
[[ -d linux/.git ]] || die "Unexpected directory: $build/linux"
cd linux
if ! git rev-parse --verify --quiet HEAD >/dev/null; then
	echo "Fetching bluetooth-next $base (about 300 MiB)..."
	git fetch --depth=1 --no-tags "$upstream" "$base"
	git checkout -q --detach "$base"
fi
[[ $(git rev-parse HEAD) == "$base" ]] || die "Unexpected source revision in $PWD."
git diff --quiet && [[ -z $(git ls-files --others --exclude-standard) ]] ||
	die "Modified kernel sources in $PWD. Move that directory aside and retry."
expected=$(git rev-parse "$base^{tree}")
if [[ $variant == v4 ]]; then
	expected=3757f2d92acc93a5c701f1f5ca9004d351f08050
	if git diff --cached --quiet; then
		git apply --index --whitespace=error "$here/bluetooth-early-acl-v4.patch"
	fi
fi
[[ $(git write-tree) == "$expected" ]] || die "Kernel source does not match the $variant tree."
echo "Verified $variant source tree: $expected"

# Use the distribution's driver selection. Its certificate files aren't
# available in the upstream tree. Kbuild generates its own module key.
export LOCALVERSION='' KBUILD_BUILD_HOST=early-acl
cp ../input.config .config
scripts/config --set-str LOCALVERSION "$suffix" -d LOCALVERSION_AUTO \
	--set-str SYSTEM_TRUSTED_KEYS "" --set-str SYSTEM_REVOCATION_KEYS "" \
	--set-str MODULE_SIG_KEY certs/signing_key.pem \
	-d DEBUG_INFO_DWARF_TOOLCHAIN_DEFAULT -d DEBUG_INFO_DWARF4 \
	-d DEBUG_INFO_DWARF5 -e DEBUG_INFO_NONE -d WERROR
make -s olddefconfig
[[ $(make -s kernelrelease) == "$release" ]] || die "Unexpected kernel release. Stopping."
for option in MODULES BLK_DEV_INITRD BT BT_BREDR BT_LE BT_HCIBTUSB; do
	grep -Eq "^CONFIG_$option=[ym]$" .config || die "Missing CONFIG_$option; check the kernel configuration."
done
echo "Configured $release in $PWD"
[[ $mode != --prepare-only ]] || exit 0

echo "Building the kernel package with $jobs jobs..."
touch ../build-start
shopt -s nullglob
case "$format" in
rpm)
	make -j"$jobs" binrpm-pkg RPMOPTS='--without devel'
	files=("$PWD/rpmbuild/RPMS/x86_64/kernel-$rpm_version-"*.x86_64.rpm) ;;
deb)
	DEB_BUILD_PROFILES=pkg.linux-upstream.nokernelheaders \
		make -j"$jobs" bindeb-pkg
	files=("$build/${deb_package}_"*_amd64.deb) ;;
arch)
	PACMAN_PKGBASE="$arch_package" PACMAN_EXTRAPACKAGES="" PKGDEST="$build" \
		make -j"$jobs" pacman-pkg MAKEPKGOPTS='--force --nosign'
	files=("$build/$arch_package-"*-x86_64.pkg.tar*) ;;
esac
packages=()
for file in "${files[@]}"; do
	if [[ -f $file && $file -nt ../build-start && $file != *.sig ]]; then
		packages+=("$file")
	fi
done
(( ${#packages[@]} == 1 )) || die "Expected a single new kernel image package in $build."
package=${packages[0]}
case "$format" in
rpm) [[ $(rpm -qp --qf '%{NAME}-%{VERSION}' "$package") == "kernel-$rpm_version" ]] ;;
deb) [[ $(dpkg-deb -f "$package" Package) == "$deb_package" ]] ;;
arch) [[ $(pacman -Qp "$package" | cut -d' ' -f1) == "$arch_package" ]] ;;
esac || die "Unexpected kernel package metadata."
echo "Built: $package"
[[ $mode == install ]] || exit 0

check_install
echo "Your distribution may make this the default boot entry. No reboot is automatic."
read -r -p "Install $release alongside $(uname -r)? [y/N] " answer
[[ $answer == [yY] ]] || exit 0
case "$format" in
rpm) sudo rpm -ivh "$package" ;;
deb) sudo dpkg -i "$package" ;;
arch)
	sudo pacman -U "$package"
	echo "Arch: add a boot entry for $arch_package as described in README.md." ;;
esac
case "$format" in
rpm) image="vmlinuz-$release"; initrd="initramfs-$release.img" ;;
deb) image="vmlinuz-$release"; initrd="initrd.img-$release" ;;
arch) image="vmlinuz-$arch_package"; initrd="initramfs-$arch_package.img" ;;
esac
if [[ ! -s /boot/$image || ! -s /boot/$initrd ]]; then
	echo "Could not verify /boot/$image and /boot/$initrd." >&2
	die "Check your distribution's boot files and package hooks before trying to boot $release."
fi
echo "Check the boot menu. Reboot into $release, then run ./diagnose.sh."
