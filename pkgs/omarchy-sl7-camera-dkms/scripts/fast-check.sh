#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# Fast static checks of the omarchy-sl7-camera-dkms sources: no kernel tree, no
# network, no build. ci-build.sh compiles the modules afterwards.
#   1. no trailing whitespace in the package
#   2. dkms.conf: both modules, only -omarchy kernels, only aarch64
#   3. the PKGBUILD sources, local files, b2sums and relations agree
#   4. vd55g, with sl7cam-0001 applied: the private compatible and nothing else
#      can bind it, and the ST strobe property is never read
#   4b. vd55g, with every sl7cam patch applied: the safety invariants of the
#      strobe path (committed led_mode, lock order, quench paths, fail-closed
#      boot, read-only parameters, the safety revision), and the snapshot is
#      the one PROVENANCE names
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
# 4b
# The vd55g snapshot is the one PROVENANCE names, unchanged: the safety work is
# in the sl7cam patches.
for f in vd55g.c vd55g-fw.h; do
    want="$(awk -v f="$f" '$2 == f && $1 ~ /^[0-9a-f]{16}$/ { print $1 }' "$here/PROVENANCE")"
    have="$(sha256sum "$here/$f" | cut -c1-16)"
    [[ -n $want && $have == "$want" ]] || fail "$f is not the snapshot PROVENANCE names ($have, wants '$want')"
done
# All of them, in the PKGBUILD's order. sl7cam-0002 marks ov02c10 as well, which
# is not here: apply its vd55g.c part.
tmp2="$(mktemp -d)"
trap 'rm -rf "$tmp" "$tmp2"' EXIT
mkdir -p "$tmp2/drivers/media/i2c"
cp "$here/vd55g.c" "$here/vd55g-fw.h" "$tmp2/drivers/media/i2c/"
awk '/^--- a\/drivers\/media\/i2c\/vd55g\.c$/ { p = 1 } p' "$here/sl7cam-0002-marker-module-info.patch" > "$tmp2/0002-vd55g-part.patch"
applied=1
for p in "$here/sl7cam-0001-vd55g-private-binding.patch" "$tmp2/0002-vd55g-part.patch" "$here"/sl7cam-000[3-9]-*.patch; do
    patch -d "$tmp2" -Np1 --fuzz=0 -s < "$p" || {
        fail "${p##*/} does not apply on the earlier patches"
        applied=0
        break
    }
done
if ((applied)); then
    all="$tmp2/drivers/media/i2c/vd55g.c"
    # fnbody <function>: the text of a function of the driver
    fnbody() {
        awk -v n="$1" '$0 ~ "^static .*" n "\\(" { p = 1 } p { print } p && /^}/ { exit }' "$all"
    }
    # fnlines <regexp>: the function each matching line of the driver is in
    fnlines() {
        awk -v re="$1" '/^static .*vd55g_[a-z0-9_]+\(/ { match($0, /vd55g_[a-z0-9_]+\(/); fn = substr($0, RSTART, RLENGTH - 1) } $0 ~ re { print fn }' "$all"
    }

    # F1: the caps follow the committed led_mode, never the pending led_ctrl->val.
    body="$(fnbody vd55g_ir_active)"
    grep -q 'led_mode' <<< "$body" || fail "vd55g_ir_active() does not read the committed led_mode"
    if grep -q -- '->val' <<< "$body"; then
        fail "vd55g_ir_active() reads a control value (the pending one after VIDIOC_TRY_EXT_CTRLS)"
    fi
    if grep -nE 'led_ctrl->val' "$all" | grep -vE 'led_ctrl->val = V4L2_FLASH_LED_MODE_NONE;'; then
        fail "led_ctrl->val is read outside vd55g_led_reset(): it is the pending value"
    fi
    [[ $(fnlines 'sensor->led_mode = ' | sort -u) == vd55g_set_led_mode ]] ||
        fail "sensor->led_mode is assigned outside vd55g_set_led_mode()"
    body="$(fnbody vd55g_update_gpios)"
    grep -q 'bool armed' <<< "$body" || fail "vd55g_update_gpios() lost its armed argument"
    if grep -q 'led_ctrl\|led_mode' <<< "$body"; then
        fail "vd55g_update_gpios() derives the strobe state from the control or led_mode"
    fi
    body="$(fnbody vd55g_set_led_mode)"
    grep -q 'vd55g_update_gpios(.*false' <<< "$(tr '\n' ' ' <<< "$body")" || fail "vd55g_set_led_mode() never writes the strobe pins to input"
    # F3: neither the lock nor auto exposure may undo manual exposure while armed.
    grep -q 'vd55g_ir_active' <<< "$(fnbody vd55g_lock_exposure)" || fail "vd55g_lock_exposure() does not check the strobe"
    grep -q 'vd55g_ir_active' <<< "$(fnbody vd55g_update_expo_cluster)" || fail "vd55g_update_expo_cluster() does not check the strobe"
    # Geordi 1: the handler exists before it becomes the state lock, once.
    [[ $(grep -c 'v4l2_ctrl_handler_init(' "$all") == 1 ]] || fail "v4l2_ctrl_handler_init() must be called exactly once"
    init_line="$(grep -n 'v4l2_ctrl_handler_init(&sensor->ctrl_handler' "$all" | head -n1 | cut -d: -f1)"
    lock_line="$(grep -n 'sd.state_lock = sensor->ctrl_handler.lock' "$all" | head -n1 | cut -d: -f1)"
    [[ -n $init_line && -n $lock_line ]] && ((init_line < lock_line)) ||
        fail "state_lock is assigned before v4l2_ctrl_handler_init() (it would copy a NULL lock)"
    if grep -q 'v4l2_subdev_lock_and_get_active_state' "$all"; then
        fail "init_ctrls locks the state, which is the handler lock that creating a control takes"
    fi
    # F2, Geordi 2, 3, 4: quench on stream end, failed start, suspend, shutdown.
    body="$(fnbody vd55g_disable_streams)"
    grep -q 'vd55g_update_gpios(' <<< "$body" || fail "disable_streams does not put the strobe pins to input"
    grep -q 'pm_runtime_put_sync_suspend' <<< "$body" || fail "disable_streams does not power off at once on error"
    grep -q 'vd55g_led_reset' <<< "$body" || fail "disable_streams does not reset led_mode"
    body="$(fnbody vd55g_enable_streams)"
    grep -q 'pm_runtime_put_sync_suspend' <<< "$body" || fail "enable_streams does not power off at once on error"
    grep -q 'vd55g_quench' <<< "$body" || fail "enable_streams does not quench on error"
    if grep -q 'pm_runtime_put(' <<< "$body"; then
        fail "enable_streams puts the sensor back with a delayed autosuspend on error"
    fi
    grep -q 'pm_runtime_force_suspend' <<< "$(fnbody vd55g_suspend)" || fail "no pm_runtime_force_suspend() on system suspend"
    grep -q 'pm_runtime_force_resume' <<< "$(fnbody vd55g_resume)" || fail "no pm_runtime_force_resume()"
    grep -q 'SET_SYSTEM_SLEEP_PM_OPS(vd55g_suspend, vd55g_resume)' "$all" || fail "the system sleep ops are not in vd55g_pm_ops"
    grep -qE '^\s*\.shutdown = vd55g_shutdown,' "$all" || fail "vd55g has no .shutdown"
    # F6: fail closed on a firmware patch failure.
    if grep -qE '^[[:space:]]*vd55g_load_and_apply_patch\(' "$all"; then
        fail "the result of vd55g_load_and_apply_patch() is ignored"
    fi
    # Geordi 5, 6: illuminator=0 returns before the property is read; no vd55g1 firmware.
    body="$(fnbody vd55g_parse_dt_gpios)"
    ill_line="$(grep -n 'if (!illuminator)' <<< "$body" | head -n1 | cut -d: -f1)"
    read_line="$(grep -n 'device_property_read_u32\|device_property_present' <<< "$body" | head -n1 | cut -d: -f1)"
    [[ -n $ill_line && -n $read_line ]] && ((ill_line < read_line)) ||
        fail "the illuminator=0 return is not before the strobe property is read"
    if grep -q 'MODULE_FIRMWARE("vd55g1.bin")' "$all"; then
        fail "vd55g names the vd55g1 firmware"
    fi
    # F8: no module parameter can change at run time.
    grep -qE '^module_param\(mclk_index, int, 0444\);' "$all" || fail "mclk_index is not read-only"
    grep -qE '^module_param\(mclk_hz, uint, 0444\);' "$all" || fail "mclk_hz is not read-only"
    if grep -nE 'module_param[a-z_]*\(.*(S_IWUSR|S_IWGRP|S_IWOTH|0[0-7]*[2367][0-7]?[0-7]?\))' "$all"; then
        fail "a vd55g module parameter is writable at run time"
    fi
    # The safety revision, the contract of the bridge and the hook.
    grep -qE '^#define VD55G_IR_SAFETY_REV [1-9][0-9]*$' "$all" || fail "no VD55G_IR_SAFETY_REV"
    grep -qE '^module_param\(omarchy_sl7_ir_safety, int, 0444\);' "$all" || fail "no read-only omarchy_sl7_ir_safety parameter"
    grep -qF 'MODULE_INFO(omarchy_sl7_ir_safety, __stringify(VD55G_IR_SAFETY_REV));' "$all" || fail "no omarchy_sl7_ir_safety MODULE_INFO"
    grep -q 'omarchy_sl7_ir_safety' "$here/README.md" || fail "README.md does not document omarchy_sl7_ir_safety"
fi

# The marker patch covers both modules (it is applied to ov02c10 in the build).
marker="$here/sl7cam-0002-marker-module-info.patch"
grep -qF 'MODULE_INFO(omarchy_sl7_camera' "$marker" || fail "sl7cam-0002 has no marker"
grep -qx '+++ b/drivers/media/i2c/vd55g.c' "$marker" || fail "sl7cam-0002 does not mark vd55g"
grep -qx '+++ b/drivers/media/i2c/ov02c10.c' "$marker" || fail "sl7cam-0002 does not mark ov02c10"

# 5
# The device tree package names the variant directory (omarchy-sl7-camera) and
# the modules it needs, in text only: it neither depends on nor installs this
# one. (Its directory is matched with a bracket: the dtbs fast-check forbids
# the package name in any other package, this file included.)
others="$(grep -rIl 'omarchy-sl7-camera' "$repo/pkgs" "$repo/installer" "$repo/tools" "$repo/tests" 2> /dev/null |
    grep -v "^$here/" | grep -v "^$repo/pkgs/omarchy-sl7-[d]tbs/" || true)"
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
