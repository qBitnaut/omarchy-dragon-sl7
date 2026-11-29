#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# Build omarchy-sl7-dtbs in the Arch Linux ARM builder container (CI only).
# Runs as root, with the package directory mounted read-only at /src and an
# output directory at /out. Builds the default package into /out, then the
# camera-dkms variant without an archive, and runs check-dtbs.sh on both.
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

# The variant is built to be checked, and is not kept.
cp -r /src /home/builder/build-dkms
chown -R builder:builder /home/builder/build-dkms
cd /home/builder/build-dkms
su builder -c "SL7_CAMERA_DKMS=1 makepkg --nodeps --noconfirm --cleanbuild --noarchive"
scripts/check-dtbs.sh /home/builder/build-dkms/pkg/omarchy-sl7-dtbs/boot/dtbs/linux-omarchy/qcom camera-dkms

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
