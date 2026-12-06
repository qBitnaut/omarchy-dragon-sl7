#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# Build omarchy-sl7-dtbs in the Arch Linux ARM builder container (CI only).
# Runs as root, with the package directory mounted read-only at /src and an
# output directory at /out. Builds the package into /out, then applies its
# overlay to the romulus13 of linux-omarchy-dtbs from Omarchy's stable and
# edge channels and runs check-dtbs.sh on each: the overlay must apply to the
# tree laptops have now and to the one they get next.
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

# --nodeps: linux-omarchy-dtbs and omarchy-surface-sl7 are runtime
# dependencies only; the headers are installed above.
su builder -c "PKGEXT=.pkg.tar.zst makepkg --nodeps --noconfirm --cleanbuild"
cp /home/builder/build/*.pkg.tar.zst /out/

rm -rf /tmp/pkg
mkdir /tmp/pkg
tar -C /tmp/pkg -xf /home/builder/build/omarchy-sl7-dtbs-*.pkg.tar.zst
dtbo=/tmp/pkg/usr/share/omarchy-sl7-dtbs/x1e80100-microsoft-romulus13-sl7.dtbo

# linux-omarchy-dtbs of each channel, fetched (not installed) with a pacman
# configuration of its own.
for channel in stable edge; do
    conf=/tmp/pacman-$channel.conf
    db=/tmp/db-$channel
    cache=/tmp/cache-$channel
    mkdir -p "$db" "$cache"
    sed "s|pkgs.omarchy.org/edge/|pkgs.omarchy.org/$channel/|" /etc/pacman.conf > "$conf"
    pacman --config "$conf" --dbpath "$db" -Sy --noconfirm > /dev/null
    pacman --config "$conf" --dbpath "$db" --cachedir "$cache" -Sw --noconfirm linux-omarchy-dtbs
    pkg=$(ls "$cache"/linux-omarchy-dtbs-*.pkg.tar.zst | head -n1)
    rm -rf "/tmp/base-$channel"
    mkdir "/tmp/base-$channel"
    tar -C "/tmp/base-$channel" -xf "$pkg" \
        boot/dtbs/linux-omarchy/qcom/x1e80100-microsoft-romulus13.dtb
    base=/tmp/base-$channel/boot/dtbs/linux-omarchy/qcom/x1e80100-microsoft-romulus13.dtb
    scripts/check-dtbs.sh "$dtbo" "$base" "$channel ${pkg##*/}"

    # What the overlay changes in Omarchy's romulus13, decompiled, for the
    # job summary.
    fdtoverlay -i "$base" -o "/tmp/merged-$channel.dtb" "$dtbo"
    dtc -q -I dtb -O dts -o "/tmp/base-$channel.dts" "$base"
    dtc -q -I dtb -O dts -o "/tmp/merged-$channel.dts" "/tmp/merged-$channel.dtb"
    diff -u "/tmp/base-$channel.dts" "/tmp/merged-$channel.dts" > "/out/vs-omarchy-$channel-romulus13.diff" || true
done
