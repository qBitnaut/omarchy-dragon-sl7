#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# Build omarchy-sl7-dtbs in the Arch Linux ARM builder container (CI only).
# Runs as root, with the package directory mounted read-only at /src and an
# output directory at /out. Builds the package into /out. It ships the default
# and the camera-dkms tree sets; check-dtbs.sh runs on both.
set -euxo pipefail

grep -q '^DisableSandbox' /etc/pacman.conf || sed -i '/^\[options\]/a DisableSandbox' /etc/pacman.conf

# linux-omarchy-headers comes from Omarchy's edge channel. The image carries
# Omarchy's package signing key, so the channel is verified. It goes before
# [core], as Omarchy's own builder has it.
if ! grep -q '^\[omarchy\]' /etc/pacman.conf; then
    sed -i '/^\[core\]$/i [omarchy]\nSigLevel = Required DatabaseOptional\nServer = https://pkgs.omarchy.org/edge/aarch64\n' /etc/pacman.conf
fi
pacman -Syu --noconfirm --needed base-devel dtc
pacman -S --noconfirm --needed linux-omarchy-headers
pacman -Q linux-omarchy-headers

id builder > /dev/null 2>&1 || useradd -m builder

cp -r /src /home/builder/build
chown -R builder:builder /home/builder/build
cd /home/builder/build

# The dtc of the headers is the one the package builds with.
export DTC=/usr/src/linux-omarchy/scripts/dtc/dtc

# --nodeps: the linux-omarchy and systemd-stub-omarchy runtime dependencies
# are not needed to build; the headers are installed above.
su builder -c "PKGEXT=.pkg.tar.zst makepkg --nodeps --noconfirm --cleanbuild"
cp /home/builder/build/*.pkg.tar.zst /out/

rm -rf /tmp/default
mkdir /tmp/default
tar -C /tmp/default -xf /home/builder/build/omarchy-sl7-dtbs-*.pkg.tar.zst
scripts/check-dtbs.sh /tmp/default/boot/dtbs/linux-omarchy/qcom default
# The same package carries the camera-modules variant, same file names.
scripts/check-dtbs.sh /tmp/default/boot/dtbs/omarchy-sl7-camera/qcom camera-dkms

# The 15 inch is the same in both sets but for the marker.
export DTC
for set in linux-omarchy omarchy-sl7-camera; do
    "$DTC" -q -I dtb -O dts -o "/tmp/r15-$set.dts" \
        "/tmp/default/boot/dtbs/$set/qcom/x1e80100-microsoft-romulus15.dtb"
done
{
    diff -u /tmp/r15-linux-omarchy.dts /tmp/r15-omarchy-sl7-camera.dts || true
} | { grep -E '^[-+][^-+]' || true; } |
    { grep -vE 'omarchy-sl7,dtbs-version' || true; } > /tmp/r15-extra.txt
if [[ -s /tmp/r15-extra.txt ]]; then
    cat /tmp/r15-extra.txt >&2
    echo "the romulus15 trees differ by more than the marker" >&2
    exit 1
fi

# What differs from Omarchy's own romulus13 tree, decompiled, for the job
# summary. Informational: a failure here does not fail the build.
mkdir -p /tmp/omarchy-dtbs /tmp/diff
{
    pacman -Sw --noconfirm linux-omarchy-dtbs &&
        tar -C /tmp/omarchy-dtbs -xf /var/cache/pacman/pkg/linux-omarchy-dtbs-*.pkg.tar.zst \
            boot/dtbs/linux-omarchy/qcom/x1e80100-microsoft-romulus13.dtb \
            boot/dtbs/linux-omarchy/qcom/x1e80100-microsoft-romulus15.dtb &&
        for model in romulus13 romulus15; do
            "$DTC" -q -I dtb -O dts -o "/tmp/diff/omarchy-$model.dts" \
                "/tmp/omarchy-dtbs/boot/dtbs/linux-omarchy/qcom/x1e80100-microsoft-$model.dtb"
            "$DTC" -q -I dtb -O dts -o "/tmp/diff/sl7-$model.dts" \
                "/tmp/default/boot/dtbs/linux-omarchy/qcom/x1e80100-microsoft-$model.dtb"
            diff -u "/tmp/diff/omarchy-$model.dts" "/tmp/diff/sl7-$model.dts" > "/out/vs-omarchy-$model.diff" || true
        done
} || echo "no comparison with linux-omarchy-dtbs" >&2
