#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# Build omarchy-sl7-camera-dkms in the Arch Linux ARM builder container, against
# the current edge linux-omarchy-headers, and prove the modules compile and
# install (CI only; never run it on a machine you care about).
# Runs as root, with the package directory mounted read-only at /src and an
# output directory at /out.
#   1. makepkg: fetches the pinned sources and applies the patches
#   2. compile both modules straight against the headers (the compile verdict)
#   3. pacman -U the package: the real DKMS alpm hook builds and installs them
#   4. check what DKMS installed (paths, aliases, marker, firmware)
#   5. pacman -R: the modules are gone again
set -euo pipefail

echo "::group::pacman setup"
grep -q '^DisableSandbox' /etc/pacman.conf || sed -i '/^\[options\]/a DisableSandbox' /etc/pacman.conf

# linux-omarchy and its headers come from Omarchy's edge channel. The image
# carries Omarchy's package signing key, so the channel is verified. It goes
# before [core], as Omarchy's own builder has it.
if ! grep -q '^\[omarchy\]' /etc/pacman.conf; then
    sed -i '/^\[core\]$/i [omarchy]\nSigLevel = Required DatabaseOptional\nServer = https://pkgs.omarchy.org/edge/aarch64\n' /etc/pacman.conf
fi

# No boot images in a container: switch the kernel's initramfs hooks off, by
# name for limine's and for Arch's.
mkdir -p /etc/pacman.d/hooks
for h in 60-mkinitcpio-remove 90-mkinitcpio-install 90-limine-mkinitcpio-install; do
    ln -sf /dev/null "/etc/pacman.d/hooks/$h.hook"
done

pacman -Syu --noconfirm --needed base-devel dkms
pacman -S --noconfirm --needed linux-omarchy linux-omarchy-headers
echo "::endgroup::"

pacman -Q linux-omarchy linux-omarchy-headers dkms
kver=$(basename "$(find /usr/lib/modules -mindepth 1 -maxdepth 1 -type d -name '*-omarchy' | head -n1)")
[[ -n $kver && -d /usr/lib/modules/$kver/build ]] || {
    echo "no -omarchy kernel with headers in the container" >&2
    exit 1
}
echo "kernel: $kver"
{
    echo "### omarchy-sl7-camera-dkms against $kver"
    echo
    pacman -Q linux-omarchy linux-omarchy-headers dkms | sed 's/^/- /'
} >> "${GITHUB_STEP_SUMMARY:-/dev/null}"

id builder > /dev/null 2>&1 || useradd -m builder
cp -r /src /home/builder/build
chown -R builder:builder /home/builder/build
cd /home/builder/build

echo "::group::makepkg"
# --nodeps: the runtime dependencies are installed above, and a build needs no
# others.
su builder -c "PKGEXT=.pkg.tar.zst makepkg --nodeps --noconfirm --cleanbuild"
echo "::endgroup::"
pkg=$(ls /home/builder/build/omarchy-sl7-camera-dkms-*.pkg.tar.zst)
cp "$pkg" /out/

# The package holds the DKMS sources, firmware and one modprobe file, and no
# hook, script or unit that could act on an installed system.
tar -tf "$pkg" | sort > /out/contents.txt
cat /out/contents.txt
if grep -vE '^(\.PKGINFO|\.BUILDINFO|\.MTREE|usr/|usr/src/|usr/src/omarchy-sl7-camera-[^/]+/|usr/src/omarchy-sl7-camera-[^/]+/(dkms\.conf|Makefile|vd55g\.c|vd55g-fw\.h|ov02c10\.c)|usr/lib/|usr/lib/firmware/|usr/lib/firmware/vd55g0-cut[12]\.bin|usr/lib/modprobe\.d/|usr/lib/modprobe\.d/omarchy-sl7-camera\.conf|usr/share/|usr/share/licenses/|usr/share/licenses/omarchy-sl7-camera-dkms/|usr/share/licenses/omarchy-sl7-camera-dkms/LICENSE\.vd55g-firmware)$' /out/contents.txt; then
    echo "unexpected files in the package" >&2
    exit 1
fi
mkdir /tmp/pkgx
tar -C /tmp/pkgx -xf "$pkg"
cat /tmp/pkgx/.PKGINFO
grep -qx 'conflict = linux-sl7' /tmp/pkgx/.PKGINFO
if grep -q '^install' /tmp/pkgx/.PKGINFO; then
    echo "the package must not have an install script" >&2
    exit 1
fi
srcdir=$(echo /tmp/pkgx/usr/src/omarchy-sl7-camera-*)
dkmsver=${srcdir##*/omarchy-sl7-camera-}
echo "dkms version: $dkmsver"

echo "::group::compile both modules against $kver (the compile verdict)"
cp -r "$srcdir" /tmp/mod
if ! make -C "/usr/lib/modules/$kver/build" M=/tmp/mod modules 2>&1 | tee /out/compile.log; then
    echo "::error title=Compile failed::vd55g or ov02c10 does not build against $kver"
    {
        echo
        echo "**Compile FAILED** against $kver. Errors:"
        echo '```'
        grep -E 'error|Error' /out/compile.log | head -n 60
        echo '```'
    } >> "${GITHUB_STEP_SUMMARY:-/dev/null}"
    exit 1
fi
echo "::endgroup::"
for m in vd55g ov02c10; do
    [[ -f /tmp/mod/$m.ko ]] || {
        echo "$m.ko was not built" >&2
        exit 1
    }
done
{
    echo
    echo "**Compile OK**: vd55g.ko and ov02c10.ko build against $kver."
    echo
    echo "Warnings:"
    echo '```'
    grep -E 'warning' /out/compile.log | head -n 40 || true
    echo '```'
} >> "${GITHUB_STEP_SUMMARY:-/dev/null}"
modinfo -F vermagic /tmp/mod/vd55g.ko
modinfo -F omarchy_sl7_camera /tmp/mod/vd55g.ko | grep -qx "$dkmsver"
modinfo -F omarchy_sl7_camera /tmp/mod/ov02c10.ko | grep -qx "$dkmsver"
# The safety revision of the IR strobe path (the contract of the bridge and
# the hook, README.md): a tag, and a read-only module parameter.
modinfo -F omarchy_sl7_ir_safety /tmp/mod/vd55g.ko | grep -qx 1
modinfo -p /tmp/mod/vd55g.ko | grep -q '^omarchy_sl7_ir_safety:'

echo "::group::pacman -U (the real DKMS hook builds and installs the modules)"
pacman -U --noconfirm "$pkg"
echo "::endgroup::"

dkms status | tee /out/dkms-status.txt
grep -E "^omarchy-sl7-camera[,/].*$kver.*installed" /out/dkms-status.txt ||
    grep -E "omarchy-sl7-camera.*$kver.*installed" /out/dkms-status.txt

for m in vd55g ov02c10; do
    path=$(modinfo -k "$kver" -n "$m")
    echo "$m -> $path"
    case $path in
        */lib/modules/"$kver"/updates/dkms/*) ;; # /lib is a link to /usr/lib
        *)
            echo "$m does not resolve under updates/dkms: $path" >&2
            exit 1
            ;;
    esac
    [[ $(modinfo -k "$kver" -F omarchy_sl7_camera "$m") == "$dkmsver" ]]
    [[ $(modinfo -k "$kver" -F vermagic "$m") == "$kver "* ]]
done

# The aliases: the private compatible only, and no ST one.
modinfo -k "$kver" -F alias vd55g | tee /out/vd55g-aliases.txt
grep -q 'omarchy-sl7,vd55g0-ir' /out/vd55g-aliases.txt
if grep -qE 'st,|acpi:' /out/vd55g-aliases.txt; then
    echo "vd55g has an ST or ACPI alias" >&2
    exit 1
fi
modinfo -k "$kver" -F firmware vd55g | tee /out/vd55g-firmware.txt
grep -qx 'vd55g0-cut1.bin' /out/vd55g-firmware.txt
grep -qx 'vd55g0-cut2.bin' /out/vd55g-firmware.txt
if grep -q 'vd55g1' /out/vd55g-firmware.txt; then
    echo "vd55g names the vd55g1 firmware, which it cannot load" >&2
    exit 1
fi
[[ $(modinfo -k "$kver" -F omarchy_sl7_ir_safety vd55g) == 1 ]]

# depmod resolves ov02c10 to ours, ahead of the kernel's.
modprobe -S "$kver" --show-depends ov02c10 | tee /out/ov02c10-resolve.txt
grep -q '/updates/dkms/ov02c10' /out/ov02c10-resolve.txt

# The firmware path is ours alone among the repository packages (informational:
# the file database is large and may be missing).
if pacman -Fy > /dev/null 2>&1; then
    pacman -F usr/lib/firmware/vd55g0-cut1.bin | tee /out/firmware-owners.txt || true
fi
test -f /usr/lib/firmware/vd55g0-cut1.bin
test -f /usr/lib/firmware/vd55g0-cut2.bin

echo "::group::pacman -R"
pacman -R --noconfirm omarchy-sl7-camera-dkms
echo "::endgroup::"
if modinfo -k "$kver" -n vd55g 2> /dev/null; then
    echo "vd55g is still installed after removal" >&2
    exit 1
fi
if [[ $(modinfo -k "$kver" -n ov02c10) == */updates/* ]]; then
    echo "our ov02c10 is still installed after removal" >&2
    exit 1
fi
if [[ -e /usr/lib/modules/$kver/updates/dkms ]]; then
    ls -R "/usr/lib/modules/$kver/updates/dkms" || true
fi
echo "ci-build: OK"
