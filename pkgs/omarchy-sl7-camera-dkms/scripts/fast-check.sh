#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# Fast static checks of the omarchy-sl7-camera-dkms sources: no kernel tree, no
# network, no build. ci-build.sh compiles the modules afterwards.
#   1. no trailing whitespace in the package
#   2. dkms.conf: both modules, only -omarchy kernels, only aarch64
#   3. the PKGBUILD sources, local files, b2sums and relations agree
#   4. vd55g, with sl7cam-0001 applied: the private compatible and nothing else
#      can bind it, and the ST strobe property is never read
#   5. nothing else in the repository depends on, recommends or installs this
#      package, and the package ships no hook, script or unit
# Usage: fast-check.sh
set -euo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
repo="$(cd "$here/../.." && pwd)"
failed=0
fail() {
    echo "fast-check: $*" >&2
    failed=1
}

# 1
if grep -rIn '[[:space:]]$' "$here"; then
    fail "trailing whitespace found"
fi

# 2
conf="$here/dkms.conf"
for want in \
    'PACKAGE_NAME="omarchy-sl7-camera"' \
    'PACKAGE_VERSION="@VERSION@"' \
    'BUILT_MODULE_NAME[0]="vd55g"' \
    'BUILT_MODULE_NAME[1]="ov02c10"' \
    'DEST_MODULE_LOCATION[0]="/updates/dkms"' \
    'DEST_MODULE_LOCATION[1]="/updates/dkms"' \
    'BUILD_EXCLUSIVE_KERNEL="-omarchy$"' \
    'BUILD_EXCLUSIVE_ARCH="^aarch64$"' \
    'AUTOINSTALL="yes"'; do
    grep -qxF "$want" "$conf" || fail "dkms.conf lacks: $want"
done
grep -qE '^obj-m := vd55g\.o ov02c10\.o$' "$here/Makefile" || fail "Makefile does not build exactly vd55g and ov02c10"
grep -qF 'OMARCHY_SL7_CAMERA_VERSION=\"@VERSION@\"' "$here/Makefile" || fail "Makefile does not pass the version"

# 3
pkgbuild="$here/PKGBUILD"
grep -qE '^depends=\(.*\bdkms\b' "$pkgbuild" || fail "PKGBUILD does not depend on dkms"
grep -qE '^depends=\(.*\blinux-omarchy-headers\b' "$pkgbuild" || fail "PKGBUILD does not depend on linux-omarchy-headers"
grep -qE '^conflicts=\(.*\blinux-sl7\b' "$pkgbuild" || fail "PKGBUILD does not conflict with linux-sl7"
if grep -qE '^install=' "$pkgbuild"; then
    fail "the package must not have an install script"
fi
# Local sources: the lines of source=() that are plain file names.
mapfile -t sources < <(sed -n '/^source=(/,/^)/p' "$pkgbuild" | sed '1d;$d' | sed 's/^[[:space:]]*//')
nsrc=${#sources[@]}
nsum=$(sed -n '/^b2sums=(/,/)$/p' "$pkgbuild" | grep -cE "'[0-9a-f]{128}'" || true)
((nsrc == nsum)) || fail "source has $nsrc entries and b2sums has $nsum"
for s in "${sources[@]}"; do
    case $s in
        \"*) ;; # fetched, pinned by its b2sum
        *) [[ -f $here/$s ]] || fail "the PKGBUILD names $s, which is not there" ;;
    esac
done
for f in "$here"/*.patch; do
    name="${f##*/}"
    grep -qF "$name" "$pkgbuild" || fail "$name is not in the PKGBUILD"
done

# 4
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
mkdir -p "$tmp/drivers/media/i2c"
cp "$here/vd55g.c" "$here/vd55g-fw.h" "$tmp/drivers/media/i2c/"
patch -d "$tmp" -Np1 --fuzz=0 -s < "$here/sl7cam-0001-vd55g-private-binding.patch" || fail "sl7cam-0001 does not apply to the snapshot"
src="$tmp/drivers/media/i2c/vd55g.c"
compats="$(grep -oE '\.compatible = "[^"]*"' "$src" || true)"
[[ $compats == '.compatible = "omarchy-sl7,vd55g0-ir"' ]] || fail "vd55g binds more than the private compatible: $compats"
if grep -nE '"(st,vd55g|st,vd65g)|"st,leds"|acpi_match_table|SMO55F0' "$src"; then
    fail "vd55g names an ST compatible, st,leds or an ACPI id"
fi
grep -q '"omarchy-sl7,strobe-gpio"' "$src" || fail "vd55g does not read omarchy-sl7,strobe-gpio"
grep -q 'module_param(illuminator, bool' "$src" || fail "vd55g lost the illuminator parameter"
# The timing caps of the Windows strobe patch, the safety control of the emitter.
grep -q 'IR strobe timing limits' "$src" || fail "vd55g lost the Windows strobe timing limits"
# The marker patch covers both modules (it is applied to ov02c10 in the build).
marker="$here/sl7cam-0002-marker-module-info.patch"
grep -qF 'MODULE_INFO(omarchy_sl7_camera' "$marker" || fail "sl7cam-0002 has no marker"
grep -qx '+++ b/drivers/media/i2c/vd55g.c' "$marker" || fail "sl7cam-0002 does not mark vd55g"
grep -qx '+++ b/drivers/media/i2c/ov02c10.c' "$marker" || fail "sl7cam-0002 does not mark ov02c10"

# 5
others="$(grep -rIl 'omarchy-sl7-camera' "$repo/pkgs" "$repo/installer" "$repo/tools" "$repo/tests" 2> /dev/null |
    grep -v "^$here/" || true)"
if [[ -n $others ]]; then
    echo "$others" >&2
    fail "other files refer to omarchy-sl7-camera (it must stay opt-in)"
fi
if grep -nE '/etc/boot|libalpm|systemd|uki\.conf|\.hook' "$pkgbuild"; then
    fail "the PKGBUILD installs a hook, unit or boot file; the modules-only package must not"
fi

if ((failed)); then
    exit 1
fi
echo "fast-check: OK"
