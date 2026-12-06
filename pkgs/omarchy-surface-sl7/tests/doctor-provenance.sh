#!/bin/bash
# shellcheck disable=SC2034
# Fixture tests for the sl7-doctor device-tree provenance block. The block is
# extracted from sl7-doctor and evaluated against temp-dir fixtures with stub
# pass/fail/warn and a pacman shim. Nothing on the host is read or run.
set -u

here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
doctor=$here/../sl7-doctor
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

sed -n '/^# BEGIN dt-provenance$/,/^# END dt-provenance$/p' "$doctor" >"$tmp/block.sh"
if [[ ! -s $tmp/block.sh ]]; then
  echo "FAIL: dt-provenance block not found in sl7-doctor" >&2
  exit 1
fi

mkdir -p "$tmp/modules/7.2.15-sl7" "$tmp/modules/7.3.6-omarchy"
echo linux-sl7 >"$tmp/modules/7.2.15-sl7/pkgbase"
echo linux-omarchy >"$tmp/modules/7.3.6-omarchy/pkgbase"
printf '1.0-1\0' >"$tmp/marker"

cat >"$tmp/pacman" <<'SHIM'
#!/bin/bash
# pacman -Qoq <file>: trees under /ours/ belong to omarchy-sl7-dtbs, trees under
# /stock/ to linux-omarchy-dtbs, anything else is unowned.
if [[ $1 == -Qi ]]; then
  echo "Install Reason  : $(cat "$(dirname "$0")/reason")"
  exit 0
fi
case $2 in
  /ours/*) echo omarchy-sl7-dtbs ;;
  /stock/*) echo linux-omarchy-dtbs ;;
  *) exit 1 ;;
esac
SHIM
chmod +x "$tmp/pacman"

echo "Explicitly installed" >"$tmp/reason"

failures=0
# run_case <name> <kernel> <marker path> <uki.conf body> <expected result lines>
run_case() {
  local name=$1 kernel_name=$2 marker=$3 uki=$4 want=$5 got
  printf '%s' "$uki" >"$tmp/uki.conf"
  got=$(
    pass() { echo "PASS"; }
    fail() { echo "FAIL"; }
    warn() { echo "WARN"; }
    kernel=$kernel_name
    uki_config=$tmp/uki.conf
    export OMARCHY_SL7_MODULES_DIR=$tmp/modules
    export OMARCHY_SL7_DT_MARKER=$marker
    export OMARCHY_SL7_PACMAN=$tmp/pacman
    export OMARCHY_SL7_OMARCHY_UKI_CONFIG=$tmp/om-copy.conf
    export OMARCHY_SL7_OVERLAID_DTB_DIR=/overlaid
    # shellcheck disable=SC1091
    source "$tmp/block.sh"
  )
  got=$(tr '\n' ' ' <<<"$got" | sed 's/ $//')
  if [[ $got == "$want" ]]; then
    echo "ok   $name"
  else
    echo "FAIL $name: got '$got', want '$want'" >&2
    failures=$((failures + 1))
  fi
}

run_case "linux-sl7 passes without a marker and skips the ownership check" \
  7.2.15-sl7 "$tmp/absent" "DeviceTree=/stock/x1e80100-microsoft-romulus13.dtb
" "PASS"
echo "Installed as a dependency for another package" >"$tmp/reason"
run_case "linux-sl7 installed only as a dependency: PASS then WARN" \
  7.2.15-sl7 "$tmp/absent" "" "PASS WARN"
echo "Explicitly installed" >"$tmp/reason"
run_case "stock kernel, marker, our tree: PASS only" \
  7.3.6-omarchy "$tmp/marker" "DeviceTreeAuto=/ours/x1e80100-microsoft-romulus13.dtb /ours/x1e80100-crd.dtb
" "PASS"
run_case "stock kernel, marker, DeviceTree= owned by another package: PASS then WARN" \
  7.3.6-omarchy "$tmp/marker" "DeviceTree=/stock/x1e80100-microsoft-romulus13.dtb
" "PASS WARN"
run_case "stock kernel, marker, romulus13 in DeviceTreeAuto= unowned: PASS then WARN" \
  7.3.6-omarchy "$tmp/marker" "DeviceTreeAuto=/boot/x1e80100-microsoft-romulus13.dtb
" "PASS WARN"
run_case "kernel trial: linux-omarchy without the marker, linux-sl7 installed: WARN" \
  7.3.6-omarchy "$tmp/absent" "" "WARN"
printf 'DeviceTreeAuto=/overlaid/x1e80100-microsoft-romulus13.dtb /overlaid/x1e80100-microsoft-romulus15.dtb\n' >"$tmp/om-copy.conf"
run_case "trial with the overlay: the linux-omarchy copy is checked, overlaid trees are expected: PASS" \
  7.3.6-omarchy "$tmp/marker" "DeviceTreeAuto=/boot/x1e80100-microsoft-romulus13.dtb
" "PASS"
printf 'DeviceTreeAuto=/boot/x1e80100-microsoft-romulus13.dtb\n' >"$tmp/om-copy.conf"
run_case "trial with the overlay: an unowned tree outside the overlaid directory in the copy: PASS then WARN" \
  7.3.6-omarchy "$tmp/marker" "DeviceTreeAuto=/ours/x1e80100-microsoft-romulus13.dtb
" "PASS WARN"
rm -f "$tmp/om-copy.conf"
mv "$tmp/modules/7.2.15-sl7" "$tmp/sl7-away"
run_case "stock kernel without the marker and without linux-sl7 fails" \
  7.3.6-omarchy "$tmp/absent" "" "FAIL"
run_case "after the cut-over: marker, uki.conf names the overlaid trees: PASS" \
  7.3.6-omarchy "$tmp/marker" "DeviceTree=/overlaid/x1e80100-microsoft-romulus13.dtb
DeviceTreeAuto=/overlaid/x1e80100-microsoft-romulus13.dtb /overlaid/x1e80100-microsoft-romulus15.dtb
" "PASS"
printf 'DeviceTreeAuto=/overlaid/x1e80100-microsoft-romulus13.dtb\n' >"$tmp/om-copy.conf"
run_case "after the cut-over: a stale copy is not what is checked: PASS then WARN" \
  7.3.6-omarchy "$tmp/marker" "DeviceTreeAuto=/boot/x1e80100-microsoft-romulus13.dtb
" "PASS WARN"
rm -f "$tmp/om-copy.conf"
mv "$tmp/sl7-away" "$tmp/modules/7.2.15-sl7"
run_case "unknown kernel without the marker fails" \
  7.3.6-other "$tmp/absent" "" "FAIL"

# ---- ir-gate block: warn-only mirror of the sl7-ir-bridge emitter gate ----
sed -n '/^# BEGIN ir-gate$/,/^# END ir-gate$/p' "$doctor" >"$tmp/gate.sh"
if [[ ! -s $tmp/gate.sh ]]; then
  echo "FAIL: ir-gate block not found in sl7-doctor" >&2
  exit 1
fi

# gate_case <name> <kernel> <flags> <rev> <want>
# flags (letters): V camera variant marker, B vd55g bound at *-0010, S sensor
# subdev present, I bridge installed, U untrusted file, O the running tree has
# the IR sensor of omarchy-sl7-dtbs' overlay (st,vd55g0), Z vd55g0 bound at
# *-0010 with the srcversion in $GATE_SRC (none when empty)
gate_case() {
  local name=$1 kernel_name=$2 flags=$3 rev=$4 want=$5 got g=$tmp/g
  rm -rf "$g"
  mkdir -p "$g/sys" "$g/v4l/v4l-subdev2"
  echo ov02c10 >"$g/v4l/v4l-subdev2/name"
  if [[ $flags == *V* ]]; then printf '1.0-1+camera-dkms\0' >"$g/marker"; else printf '1.0-1\0' >"$g/marker"; fi
  [[ $flags == *B* ]] && mkdir -p "$g/sys/bus/i2c/drivers/vd55g/0-0010"
  if [[ $flags == *O* ]]; then
    mkdir -p "$g/dt/soc@0/cci@ac15000/i2c-bus@0/camera@10"
    printf 'st,vd55g0\0' >"$g/dt/soc@0/cci@ac15000/i2c-bus@0/camera@10/compatible"
  fi
  if [[ $flags == *Z* ]]; then
    mkdir -p "$g/sys/bus/i2c/drivers/vd55g0/0-0010" "$g/sys/module/vd55g0"
    [[ -n ${GATE_SRC:-} ]] && printf '%s\n' "$GATE_SRC" >"$g/sys/module/vd55g0/srcversion"
  fi
  if [[ -n $rev ]]; then
    mkdir -p "$g/sys/module/vd55g/parameters"
    printf '%s\n' "$rev" >"$g/sys/module/vd55g/parameters/omarchy_sl7_ir_safety"
  fi
  if [[ $flags == *S* ]]; then
    mkdir -p "$g/v4l/v4l-subdev3"
    echo "vd55g0 0-0010" >"$g/v4l/v4l-subdev3/name"
  fi
  if [[ $flags == *I* ]]; then
    printf '#!/bin/sh\n' >"$g/bridge"
    chmod +x "$g/bridge"
  fi
  [[ $flags == *U* ]] && printf 'since=1\nreason=sensor bound to driver "vd55g0", not vd55g\n' >"$g/untrusted"
  got=$(
    pass() { echo "PASS"; }
    fail() { echo "FAIL"; }
    warn() { echo "WARN $*"; }
    kernel=$kernel_name
    export OMARCHY_SL7_MODULES_DIR=$tmp/modules
    export OMARCHY_SL7_SYSFS=$g/sys
    export OMARCHY_SL7_V4L_SYSFS=$g/v4l
    export OMARCHY_SL7_DT_MARKER=$g/marker
    export SL7_IR_BRIDGE_BIN=$g/bridge
    export SL7_IR_BRIDGE_UNTRUSTED=$g/untrusted
    export OMARCHY_SL7_DT_BASE=$g/dt
    # shellcheck disable=SC1091
    source "$tmp/gate.sh"
  )
  gate_out=$got
  got=$(awk '{print $1}' <<<"$got" | tr '\n' ' ' | sed 's/ $//')
  if [[ $got == "$want" ]]; then
    echo "ok   $name"
  else
    echo "FAIL $name: got '$got', want '$want'" >&2
    failures=$((failures + 1))
  fi
}

gate_case "ir gate: linux-sl7 is not checked (INFO only)" 7.2.15-sl7 ISU "" "INFO"
gate_case "ir gate: linux-sl7 with no revision: still INFO only" 7.2.15-sl7 VBS "" "INFO"
gate_case "ir gate: variant, bound, revision 1: PASS" 7.3.6-omarchy VBSI 1 "PASS"
gate_case "ir gate: revision 2 passes" 7.3.6-omarchy VBSI 2 "PASS"
gate_case "ir gate: bound but no revision parameter: WARN" 7.3.6-omarchy VBSI "" "WARN"
gate_case "ir gate: revision 0: WARN" 7.3.6-omarchy VBSI 0 "WARN"
gate_case "ir gate: revision not an integer: WARN" 7.3.6-omarchy VBSI abc "WARN"
gate_case "ir gate: variant active, vd55g not bound: WARN" 7.3.6-omarchy VSI "" "WARN"
gate_case "ir gate: no variant, sensor present, not bound: WARN" 7.3.6-omarchy SI "" "WARN"
gate_case "ir gate: refused-session file: extra WARN" 7.3.6-omarchy VBSIU 1 "PASS WARN"
gate_case "ir gate: refused-session file without the bridge: ignored" 7.3.6-omarchy VBSU 1 "PASS"
gate_case "ir gate: no variant, no sensor, bridge installed: silent" 7.3.6-omarchy I "" ""
gate_case "ir gate: nothing relevant: silent" 7.3.6-omarchy "" "" ""
gate_case "ir gate: variant, bound, no bridge: driver check only" 7.3.6-omarchy VB 1 "PASS"
GATE_SRC=D8D774DA3503A5F69364596
gate_case "ir gate: overlay tree, vd55g0 at the reviewed source: PASS" 7.3.6-29-omarchy OZSI "" "PASS"
gate_case "ir gate: vd55g0 at the reviewed source, refused-session file: extra WARN" 7.3.6-29-omarchy OZSIU "" "PASS WARN"
gate_case "ir gate: linux-sl7 with the overlay flags: INFO only" 7.2.15-sl7 OZSI "" "INFO"
GATE_SRC=0123456789ABCDEF0123456
gate_case "ir gate: vd55g0 at another source: WARN" 7.3.6-29-omarchy OZSI "" "WARN"
if [[ $gate_out == *"IR emitter limits unverified"* ]]; then
  echo "ok   ir gate: unreviewed vd55g0 under the overlay says the emitter limits are unverified"
else
  echo "FAIL ir gate: unreviewed vd55g0 under the overlay: $gate_out" >&2
  failures=$((failures + 1))
fi
gate_case "ir gate: vd55g0 at another source, no overlay: WARN" 7.3.6-29-omarchy ZSI "" "WARN"
if [[ $gate_out != *"IR emitter limits unverified"* && $gate_out == *"not a source sl7-ir-bridge trusts"* ]]; then
  echo "ok   ir gate: unreviewed vd55g0 without the overlay keeps the bridge wording"
else
  echo "FAIL ir gate: unreviewed vd55g0 without the overlay: $gate_out" >&2
  failures=$((failures + 1))
fi
GATE_SRC=
gate_case "ir gate: vd55g0 without a srcversion: WARN" 7.3.6-29-omarchy OZSI "" "WARN"
gate_case "ir gate: overlay tree, nothing bound, no sensor: WARN" 7.3.6-29-omarchy OI "" "WARN"
gate_case "ir gate: the DKMS revision does not make vd55g0 trusted" 7.3.6-29-omarchy OZSI 1 "WARN"
# Stock trees have no marker and no IR node: nothing on stderr (a missing
# file read once printed "No such file or directory").
gate_err=$(
  pass() { :; }
  fail() { :; }
  warn() { :; }
  kernel=7.3.6-29-omarchy
  export OMARCHY_SL7_MODULES_DIR=$tmp/modules OMARCHY_SL7_SYSFS=$tmp/nosys OMARCHY_SL7_V4L_SYSFS=$tmp/nov4l \
    OMARCHY_SL7_DT_MARKER=$tmp/absent OMARCHY_SL7_DT_BASE=$tmp/nodt SL7_IR_BRIDGE_BIN=$tmp/absent
  # shellcheck disable=SC1091
  source "$tmp/gate.sh" 2>&1 >/dev/null
)
if [[ -z $gate_err ]]; then
  echo "ok   ir gate: no marker, no IR node: nothing on stderr"
else
  echo "FAIL ir gate: stderr with no marker: $gate_err" >&2
  failures=$((failures + 1))
fi
# One list of reviewed vd55g0 sources: sl7-ir-bridge's (which lights the
# emitter), the doctor's, and update-uki-dtbs' (which applies the overlay that
# wires the emitter to the strobe only for kernels with one of them).
bridge_h=$here/../../sl7-ir-bridge/ir_trust.h
if [[ -f $bridge_h ]]; then
  want_src=$(sed -n 's/^#define IR_VD55G0_TRUSTED_SRCVERSIONS "\(.*\)"$/\1/p' "$bridge_h")
  got_src=$(sed -n 's/^ig_vd55g0_trusted="\(.*\)"$/\1/p' "$doctor")
  uud_src=$(sed -n 's/^vd55g0_reviewed_srcversions="\(.*\)"$/\1/p' "$here/../update-uki-dtbs")
  if [[ -n $want_src && $got_src == "$want_src" && $uud_src == "$want_src" ]]; then
    echo "ok   ir gate: the doctor's and update-uki-dtbs' reviewed vd55g0 sources are sl7-ir-bridge's"
  else
    echo "FAIL ir gate: doctor lists '$got_src', update-uki-dtbs '$uud_src', sl7-ir-bridge '$want_src'" >&2
    failures=$((failures + 1))
  fi
else
  echo "FAIL ir gate: $bridge_h not found" >&2
  failures=$((failures + 1))
fi

# ---- boot-backend block: Limine required (Omarchy 4.6 omarchy-boot-backend) ----
sed -n '/^# BEGIN boot-backend$/,/^# END boot-backend$/p' "$doctor" >"$tmp/boot.sh"
if [[ ! -s $tmp/boot.sh ]]; then
  echo "FAIL: boot-backend block not found in sl7-doctor" >&2
  exit 1
fi
cat >"$tmp/boot-backend" <<'SHIM'
#!/bin/bash
d=$(dirname "$0")
if [[ ${1:-} == --managed ]]; then cat "$d/managed"; else cat "$d/backend"; fi
SHIM
chmod +x "$tmp/boot-backend"

# boot_case <name> <backend> <managed> <want>
boot_case() {
  local name=$1 want=$4 got
  printf '%s\n' "$2" >"$tmp/backend"
  printf '%b' "$3" >"$tmp/managed"
  got=$(
    pass() { echo "PASS"; }
    fail() { echo "FAIL $1"; }
    warn() { echo "WARN"; }
    export OMARCHY_SL7_BOOT_BACKEND=$tmp/boot-backend
    # shellcheck disable=SC1091
    source "$tmp/boot.sh"
  )
  got=$(awk '{print $1}' <<<"$got" | tr '\n' ' ' | sed 's/ $//')
  if [[ $got == "$want" ]]; then
    echo "ok   $name"
  else
    echo "FAIL $name: got '$got', want '$want'" >&2
    failures=$((failures + 1))
  fi
}

boot_case "boot: limine passes" limine 'limine\n' "PASS"
boot_case "boot: limine with systemd-boot staged fails" limine 'limine\nsystemd-boot\n' "FAIL"
boot_case "boot: systemd-boot fails" systemd-boot 'systemd-boot\n' "FAIL"
boot_case "boot: none fails" none '' "FAIL"
bootmsg=$(
  pass() { :; }
  fail() { echo "$1"; }
  printf 'systemd-boot\n' >"$tmp/backend"
  export OMARCHY_SL7_BOOT_BACKEND=$tmp/boot-backend
  # shellcheck disable=SC1091
  source "$tmp/boot.sh"
)
if [[ $bootmsg == *"Setup > Security > Secure Boot"* ]]; then
  echo "ok   boot: systemd-boot message says not to use Secure Boot"
else
  echo "FAIL boot: systemd-boot message lacks the Secure Boot warning: $bootmsg" >&2
  failures=$((failures + 1))
fi
boot_case_fallback() { # <name> <limine.conf path> <want>
  local name=$1 want=$3 got
  got=$(
    pass() { echo "PASS"; }
    fail() { echo "FAIL"; }
    export OMARCHY_SL7_BOOT_BACKEND=$tmp/no-such-backend
    export OMARCHY_SL7_LIMINE_CONF=$2
    # shellcheck disable=SC1091
    source "$tmp/boot.sh"
  )
  got=$(awk '{print $1}' <<<"$got" | tr '\n' ' ' | sed 's/ $//')
  if [[ $got == "$want" ]]; then
    echo "ok   $name"
  else
    echo "FAIL $name: got '$got', want '$want'" >&2
    failures=$((failures + 1))
  fi
}
: >"$tmp/limine.conf"
boot_case_fallback "boot: no omarchy-boot-backend, limine.conf present passes" "$tmp/limine.conf" "PASS"

# ---- refresh-hook block: the per-user omarchy refresh pacman hook ----
sed -n '/^# BEGIN refresh-hook$/,/^# END refresh-hook$/p' "$doctor" >"$tmp/hook.sh"
if [[ ! -s $tmp/hook.sh ]]; then
  echo "FAIL: refresh-hook block not found in sl7-doctor" >&2
  exit 1
fi
# hook_case <name> <user> <hook file> <want>
hook_case() {
  local name=$1 want=$4 got
  got=$(
    pass() { echo "PASS"; }
    fail() { echo "FAIL"; }
    warn() { echo "WARN $1"; }
    doctor_user=$2
    user_hook=$3
    # shellcheck disable=SC1091
    source "$tmp/hook.sh"
  )
  # shellcheck disable=SC2053 # $want is a glob on purpose
  if [[ $got == $want ]]; then
    echo "ok   $name"
  else
    echo "FAIL $name: got '$got', want '$want'" >&2
    failures=$((failures + 1))
  fi
}
: >"$tmp/user-hook"
hook_case "hook: present for the desktop user passes" chris "$tmp/user-hook" "PASS"
hook_case "hook: root without a desktop user is INFO, not WARN" root "$tmp/absent" "INFO *"
hook_case "hook: missing for the desktop user warns with the command" chris "$tmp/absent" "WARN *omarchy-sl7-repo-ensure --user-hook*"

# ---- uki-dtbs block: the UKI's romulus13 must be linux-sl7's while it is installed ----
sed -n '/^# BEGIN uki-dtbs$/,/^# END uki-dtbs$/p' "$doctor" >"$tmp/ukidtbs.sh"
if [[ ! -s $tmp/ukidtbs.sh ]]; then
  echo "FAIL: uki-dtbs block not found in sl7-doctor" >&2
  exit 1
fi
u=$tmp/u
mkdir -p "$u/sl7mods/7.2.14-sl7/dtbs/qcom" "$u/sl7mods/7.2.15-sl7/dtbs/qcom" "$u/nomods/7.3.6-omarchy" \
  "$u/boot/qcom" "$u/boot/linux-omarchy/qcom"
echo linux-sl7 >"$u/sl7mods/7.2.14-sl7/pkgbase"
echo linux-sl7 >"$u/sl7mods/7.2.15-sl7/pkgbase"
echo linux-omarchy >"$u/nomods/7.3.6-omarchy/pkgbase"
echo old-sl7 >"$u/sl7mods/7.2.14-sl7/dtbs/qcom/x1e80100-microsoft-romulus13.dtb"
echo sl7 >"$u/sl7mods/7.2.15-sl7/dtbs/qcom/x1e80100-microsoft-romulus13.dtb"
echo sl7 >"$u/boot/qcom/x1e80100-microsoft-romulus13.dtb"
echo stock >"$u/boot/linux-omarchy/qcom/x1e80100-microsoft-romulus13.dtb"
uki_block_of() { # <DeviceTree= value or ""> <DeviceTreeAuto= value>
  printf '[UKI]\nSecureBootSigningTool=x\n# BEGIN OMARCHY QUALCOMM DEVICE TREES\n[UKI]\n'
  [[ -n $1 ]] && printf 'DeviceTree=%s\n' "$1"
  printf 'DeviceTreeAuto=%s\n# END OMARCHY QUALCOMM DEVICE TREES\n' "$2"
}
# dtbs_case <name> <modules dir> <uki.conf body> <want>
dtbs_case() {
  local name=$1 want=$4 got
  printf '%s' "$3" >"$tmp/uki.conf"
  got=$(
    pass() { echo "PASS"; }
    fail() { echo "FAIL"; }
    warn() { echo "WARN"; }
    uki_config=$tmp/uki.conf
    export OMARCHY_SL7_MODULES_DIR=$2
    export OMARCHY_SL7_BOOT_DTB_DIR=$u/boot/qcom
    # shellcheck disable=SC1091
    source "$tmp/ukidtbs.sh"
  )
  got=$(tr '\n' ' ' <<<"$got" | sed 's/ $//')
  if [[ $got == "$want" ]]; then
    echo "ok   $name"
  else
    echo "FAIL $name: got '$got', want '$want'" >&2
    failures=$((failures + 1))
  fi
}
r13=x1e80100-microsoft-romulus13.dtb
dtbs_case "uki-dtbs: linux-sl7, block lists linux-sl7's copy: PASS" "$u/sl7mods" \
  "$(uki_block_of "$u/boot/qcom/$r13" "$u/boot/qcom/x1e80100-crd.dtb $u/boot/qcom/$r13")" "PASS"
dtbs_case "uki-dtbs: linux-sl7, no DeviceTree= line: PASS" "$u/sl7mods" \
  "$(uki_block_of "" "$u/boot/qcom/$r13")" "PASS"
dtbs_case "uki-dtbs: linux-sl7, block lists linux-omarchy's tree: FAIL" "$u/sl7mods" \
  "$(uki_block_of "$u/boot/linux-omarchy/qcom/$r13" "$u/boot/linux-omarchy/qcom/$r13")" "FAIL"
dtbs_case "uki-dtbs: linux-sl7, DeviceTree= outside linux-sl7's dir: FAIL" "$u/sl7mods" \
  "$(uki_block_of "$u/boot/linux-omarchy/qcom/$r13" "$u/boot/qcom/$r13")" "FAIL"
echo alarm >"$u/boot/qcom/$r13"
dtbs_case "uki-dtbs: linux-sl7, the listed file is not linux-sl7's: FAIL" "$u/sl7mods" \
  "$(uki_block_of "" "$u/boot/qcom/$r13")" "FAIL"
echo sl7 >"$u/boot/qcom/$r13"
dtbs_case "uki-dtbs: block without romulus13: FAIL" "$u/sl7mods" \
  "$(uki_block_of "" "$u/boot/qcom/x1e80100-crd.dtb")" "FAIL"
dtbs_case "uki-dtbs: romulus13 only outside the block: FAIL" "$u/sl7mods" \
  "DeviceTreeAuto=$u/boot/qcom/$r13
" "FAIL"
dtbs_case "uki-dtbs: no linux-sl7, block lists romulus13: PASS" "$u/nomods" \
  "$(uki_block_of "" "$u/boot/linux-omarchy/qcom/$r13")" "PASS"
dtbs_case "uki-dtbs: no linux-sl7, no block: FAIL" "$u/nomods" "" "FAIL"

# ---- kernel-trial block: each UKI carries its own kernel's romulus13 ----
sed -n '/^# BEGIN kernel-trial$/,/^# END kernel-trial$/p' "$doctor" >"$tmp/trial.sh"
if [[ ! -s $tmp/trial.sh ]]; then
  echo "FAIL: kernel-trial block not found in sl7-doctor" >&2
  exit 1
fi
k=$tmp/k
mkdir -p "$k/mods/7.3.7-33-sl7-ARCH" "$k/mods/7.3.6-29-omarchy" "$k/boot/EFI/Linux" "$k/sl7" "$k/om" \
  "$k/etc" "$k/dt/soc@0/spi@a" "$k/dt/soc@0/spi@b"
echo linux-sl7 >"$k/mods/7.3.7-33-sl7-ARCH/pkgbase"
echo linux-omarchy >"$k/mods/7.3.6-29-omarchy/pkgbase"
echo sl7-tree >"$k/sl7/$r13"
echo omarchy-tree >"$k/om/$r13"
# mkpe <out> <name=file>...: a minimal PE image with one section per argument.
mkpe() {
  python3 - "$@" <<'PY'
import struct
import sys

out, specs = sys.argv[1], sys.argv[2:]
secs = []
for spec in specs:
    name, path = spec.split("=", 1)
    with open(path, "rb") as f:
        secs.append((name.encode(), f.read()))
pe = 0x40
table = pe + 24
data_at = table + 40 * len(secs)
head = bytearray(b"MZ" + b"\0" * (pe - 2))
struct.pack_into("<I", head, 0x3C, pe)
head += b"PE\0\0" + struct.pack("<HHIIIHH", 0xAA64, len(secs), 0, 0, 0, 0, 0)
body = b""
for name, blob in secs:
    raw = blob + b"\0" * (-len(blob) % 512)
    head += struct.pack("<8sIIIIIIHHI", name, len(blob), 0, len(raw), data_at + len(body), 0, 0, 0, 0, 0)
    body += raw
with open(out, "wb") as f:
    f.write(bytes(head) + body)
PY
}
mkpe "$k/boot/EFI/Linux/mid_linux-sl7.efi" ".dtb=$k/sl7/$r13" ".dtbauto=$k/sl7/$r13"
printf 'DeviceTreeAuto=%s %s\n' "$k/om/$r13" "$k/om/x1e80100-microsoft-romulus15.dtb" >"$k/etc/om.conf"
# trial_case <name> <running kernel> <want>
trial_case() {
  local name=$1 want=$3 got
  got=$(
    pass() { echo "PASS"; }
    fail() { echo "FAIL"; }
    warn() { echo "WARN"; }
    kernel=$2
    export OMARCHY_SL7_MODULES_DIR=$k/mods OMARCHY_SL7_BOOT_ROOT=$k/boot \
      OMARCHY_SL7_BOOT_DTB_DIR=$k/sl7 OMARCHY_SL7_OMARCHY_DTB_DIR=$k/om \
      OMARCHY_SL7_OMARCHY_UKI_CONFIG=$k/etc/om.conf OMARCHY_SL7_PROC_CMDLINE=$k/cmdline \
      OMARCHY_SL7_DT_BASE=$k/dt OMARCHY_SL7_DT_OVERLAY=$k/overlay.dtbo OMARCHY_SL7_OVERLAID_DTB_DIR=$k/ov
    uki_config=$k/etc/uki.conf
    # shellcheck disable=SC1091
    source "$tmp/trial.sh"
  )
  got=$(awk '{print $1}' <<<"$got" | tr '\n' ' ' | sed 's/ $//')
  if [[ $got == "$want" ]]; then
    echo "ok   $name"
  else
    echo "FAIL $name: got '$got', want '$want'" >&2
    failures=$((failures + 1))
  fi
}
mkpe "$k/boot/EFI/Linux/mid_linux-omarchy.efi" ".dtb=$k/om/$r13" ".dtbauto=$k/sl7/$r13" ".dtbauto=$k/om/$r13"
trial_case "kernel-trial: on linux-sl7, both UKIs carry their own trees, the copy lists linux-omarchy's" \
  7.3.7-33-sl7-ARCH "INFO PASS PASS PASS"
mkpe "$k/boot/EFI/Linux/mid_linux-omarchy.efi" ".dtbauto=$k/om/$r13"
trial_case "kernel-trial: a UKI with the tree only in .dtbauto passes" 7.3.7-33-sl7-ARCH "INFO PASS PASS PASS"
mkpe "$k/boot/EFI/Linux/mid_linux-omarchy.efi" ".dtb=$k/sl7/$r13" ".dtbauto=$k/sl7/$r13"
trial_case "kernel-trial: linux-omarchy UKI with linux-sl7's tree warns" 7.3.7-33-sl7-ARCH "INFO PASS WARN PASS"
mkpe "$k/boot/EFI/Linux/mid_linux-omarchy.efi" ".dtb=$k/sl7/$r13" ".dtbauto=$k/om/$r13"
trial_case "kernel-trial: a .dtb that is not linux-omarchy's warns" 7.3.7-33-sl7-ARCH "INFO PASS WARN PASS"
mkpe "$k/boot/EFI/Linux/mid_linux-omarchy.efi" ".dtb=$k/om/$r13" ".dtbauto=$k/om/$r13"
mv "$k/etc/om.conf" "$k/etc/om.away"
trial_case "kernel-trial: the linux-omarchy copy of uki.conf missing warns" 7.3.7-33-sl7-ARCH "INFO PASS PASS WARN"
mv "$k/etc/om.away" "$k/etc/om.conf"
echo "root=/dev/x iommu.passthrough=0 quiet" >"$k/cmdline"
printf 'qcom,geni-qspi\0' >"$k/dt/soc@0/spi@a/compatible"
trial_case "kernel-trial: on linux-omarchy with iommu.passthrough=0 and its own QSPI binding" \
  7.3.6-29-omarchy "INFO PASS PASS PASS PASS PASS"
echo "root=/dev/x quiet" >"$k/cmdline"
printf 'qcom,geni-spi-qspi\0' >"$k/dt/soc@0/spi@b/compatible"
trial_case "kernel-trial: linux-omarchy without iommu.passthrough=0 on linux-sl7's tree warns twice" \
  7.3.6-29-omarchy "INFO PASS PASS PASS WARN WARN"
rm -f "$k/dt/soc@0/spi@a/compatible" "$k/dt/soc@0/spi@b/compatible"
rm -f "$k/boot/EFI/Linux/mid_linux-omarchy.efi"
trial_case "kernel-trial: no linux-omarchy UKI warns, no QSPI node is INFO" \
  7.3.6-29-omarchy "INFO PASS WARN PASS WARN INFO"
mv "$k/boot" "$k/boot.away"
trial_case "kernel-trial: an ESP this user cannot read is INFO, not WARN" \
  7.3.7-33-sl7-ARCH "INFO INFO INFO PASS"
mv "$k/boot.away" "$k/boot"
# With omarchy-sl7-dtbs: linux-omarchy's UKI and the copy must have the
# overlaid romulus13.
mkdir -p "$k/ov"
echo overlay >"$k/overlay.dtbo"
echo overlaid-tree >"$k/ov/$r13"
mkpe "$k/boot/EFI/Linux/mid_linux-omarchy.efi" ".dtb=$k/ov/$r13" ".dtbauto=$k/ov/$r13"
printf 'DeviceTreeAuto=%s %s\n' "$k/ov/$r13" "$k/ov/x1e80100-microsoft-romulus15.dtb" >"$k/etc/om.conf"
trial_case "kernel-trial: overlay: the linux-omarchy UKI and the copy carry the overlaid tree" \
  7.3.7-33-sl7-ARCH "INFO INFO PASS PASS PASS"
mkpe "$k/boot/EFI/Linux/mid_linux-omarchy.efi" ".dtb=$k/om/$r13" ".dtbauto=$k/om/$r13"
printf 'DeviceTreeAuto=%s\n' "$k/om/$r13" >"$k/etc/om.conf"
trial_case "kernel-trial: overlay installed, UKI and copy still on the stock tree: two WARN" \
  7.3.7-33-sl7-ARCH "INFO INFO PASS WARN WARN"
rm -f "$k/ov/$r13"
trial_case "kernel-trial: overlay installed but not applied: WARN, the stock tree is what is expected" \
  7.3.7-33-sl7-ARCH "INFO WARN PASS PASS PASS"
# After the cut-over (no linux-sl7): uki.conf itself names the overlaid tree.
echo overlaid-tree >"$k/ov/$r13"
mv "$k/mods/7.3.7-33-sl7-ARCH" "$k/sl7-away"
mkpe "$k/boot/EFI/Linux/mid_linux-omarchy.efi" ".dtb=$k/ov/$r13" ".dtbauto=$k/ov/$r13"
printf '[UKI]\nDeviceTreeAuto=%s\n' "$k/ov/$r13" >"$k/etc/uki.conf"
echo "root=/dev/x iommu.passthrough=0 quiet" >"$k/cmdline"
printf 'qcom,geni-qspi\0' >"$k/dt/soc@0/spi@a/compatible"
trial_case "kernel-trial: after the cut-over, the overlay in uki.conf and the UKI" \
  7.3.6-29-omarchy "INFO INFO PASS PASS PASS PASS"
printf '[UKI]\nDeviceTreeAuto=%s\n' "$k/om/$r13" >"$k/etc/uki.conf"
trial_case "kernel-trial: after the cut-over, uki.conf without the overlay warns" \
  7.3.6-29-omarchy "INFO INFO PASS WARN PASS PASS"
rm -rf "$k/ov" "$k/overlay.dtbo"
trial_case "kernel-trial: after the cut-over without omarchy-sl7-dtbs: running checks only" \
  7.3.6-29-omarchy "INFO PASS PASS"
rm -f "$k/dt/soc@0/spi@a/compatible"
mv "$k/sl7-away" "$k/mods/7.3.7-33-sl7-ARCH"
rm -rf "$k/mods/7.3.6-29-omarchy"
trial_case "kernel-trial: without linux-omarchy the block is silent" 7.3.7-33-sl7-ARCH ""

# ---- hibernation block: INFO, plus WARN when configured on linux-sl7 ----
sed -n '/^# BEGIN hibernation$/,/^# END hibernation$/p' "$doctor" >"$tmp/hib.sh"
if [[ ! -s $tmp/hib.sh ]]; then
  echo "FAIL: hibernation block not found in sl7-doctor" >&2
  exit 1
fi
h=$tmp/h
mkdir -p "$h"
printf 'Filename\tType\tSize\tUsed\tPriority\n/swap/swapfile                          file\t\t15832060\t0\t-2\n' >"$h/swaps-file"
printf 'Filename\tType\tSize\tUsed\tPriority\n/dev/zram0                              partition\t8000000\t0\t100\n' >"$h/swaps-zram"
echo "root=/dev/mapper/root rw resume=/dev/mapper/root resume_offset=1867407 quiet" >"$h/cmdline-resume"
echo "root=/dev/mapper/root rw quiet" >"$h/cmdline-plain"
cat >"$h/systemctl" <<'SHIM'
#!/bin/bash
cat "$(dirname "$0")/unit-state"
[[ $(cat "$(dirname "$0")/unit-state") == enabled ]]
SHIM
chmod +x "$h/systemctl"
# hib_case <name> <kernel> <swaps> <cmdline> <unit state> <want glob>
hib_case() {
  local name=$1 want=$6 got
  printf '%s\n' "$5" >"$h/unit-state"
  got=$(
    pass() { echo "PASS"; }
    fail() { echo "FAIL"; }
    warn() { echo "WARN $1"; }
    kernel=$2
    export OMARCHY_SL7_MODULES_DIR=$tmp/modules
    export OMARCHY_SL7_PROC_SWAPS=$3
    export OMARCHY_SL7_PROC_CMDLINE=$4
    export OMARCHY_SL7_SYSTEMCTL=$h/systemctl
    # shellcheck disable=SC1091
    source "$tmp/hib.sh"
  )
  got=$(tr '\n' '|' <<<"$got")
  # shellcheck disable=SC2053 # $want is a glob on purpose
  if [[ $got == $want ]]; then
    echo "ok   $name"
  else
    echo "FAIL $name: got '$got', want '$want'" >&2
    failures=$((failures + 1))
  fi
}
hib_case "hibernation: configured on linux-sl7: INFO then WARN" 7.2.15-sl7 "$h/swaps-file" "$h/cmdline-resume" enabled \
  "INFO  hibernation: configured (swap file /swap/swapfile 15.1G; resume=/dev/mapper/root resume_offset=1867407; *)|WARN hibernation is configured but untested on linux-sl7*|"
hib_case "hibernation: configured on another kernel: INFO only" 7.3.6-omarchy "$h/swaps-file" "$h/cmdline-resume" enabled \
  "INFO  hibernation: configured*|"
hib_case "hibernation: no resume=: not configured" 7.2.15-sl7 "$h/swaps-file" "$h/cmdline-plain" enabled \
  "INFO  hibernation: not configured (swap file: /swap/swapfile 15.1G; resume=: none; *enabled)|"
hib_case "hibernation: zram only, unit disabled: not configured" 7.2.15-sl7 "$h/swaps-zram" "$h/cmdline-resume" disabled \
  "INFO  hibernation: not configured (swap file: none; *service: disabled)|"

# ---- initrd block: SAM modules, also from a UKI's .initrd section ----
sed -n '/^# BEGIN initrd$/,/^# END initrd$/p' "$doctor" >"$tmp/initrd.sh"
if [[ ! -s $tmp/initrd.sh ]]; then
  echo "FAIL: initrd block not found in sl7-doctor" >&2
  exit 1
fi
# make_uki <out> <initrd text>: a minimal PE with .linux and .initrd sections
make_uki() {
  python3 - "$1" "$2" <<'PY'
import struct
import sys

payloads = [(b".linux", b"KERNEL" * 10), (b".initrd", sys.argv[2].encode())]
pe = 0x80
opt = 0xF0
table = pe + 24 + opt
raw = table + 40 * len(payloads)
data = bytearray(raw)
data[0:2] = b"MZ"
struct.pack_into("<I", data, 0x3C, pe)
data[pe:pe + 4] = b"PE\0\0"
struct.pack_into("<HH", data, pe + 4, 0xAA64, len(payloads))
struct.pack_into("<H", data, pe + 20, opt)
for i, (name, body) in enumerate(payloads):
    entry = table + 40 * i
    data[entry:entry + 8] = name.ljust(8, b"\0")
    struct.pack_into("<IIII", data, entry + 8, len(body), 0x1000 * (i + 1), len(body) + 7, len(data))
    data += body + b"\0" * 7
open(sys.argv[1], "wb").write(data)
PY
}
# initrd_case <name> <boot root> <want>
initrd_case() {
  local name=$1 want=$3 got
  got=$(
    pass() { echo "PASS"; }
    fail() { echo "FAIL"; }
    warn() { echo "WARN"; }
    lsinitcpio() { tr -d '\0' <"$1"; }
    export OMARCHY_SL7_BOOT_ROOT=$2
    # shellcheck disable=SC1091
    source "$tmp/initrd.sh"
  )
  got=$(awk '{print $1}' <<<"$got" | tr '\n' ' ' | sed 's/ $//')
  if [[ $got == "$want" ]]; then
    echo "ok   $name"
  else
    echo "FAIL $name: got '$got', want '$want'" >&2
    failures=$((failures + 1))
  fi
}
b=$tmp/b
mkdir -p "$b/good/EFI/Linux" "$b/bad/EFI/Linux" "$b/notpe/EFI/Linux" "$b/img" "$b/none"
make_uki "$b/good/EFI/Linux/0123_linux-sl7.efi" "usr/lib/modules/x/surface_aggregator.ko.zst
usr/lib/modules/x/surface_hid.ko.zst"
make_uki "$b/bad/EFI/Linux/0123_linux-sl7.efi" "usr/lib/modules/x/msm.ko.zst"
echo "not a PE file" >"$b/notpe/EFI/Linux/0123_linux-sl7.efi"
printf 'surface_aggregator.ko\nsurface_hid.ko\n' >"$b/img/initramfs-linux-sl7.img"
initrd_case "initrd: UKI whose .initrd has the SAM modules: PASS" "$b/good" "PASS"
initrd_case "initrd: UKI whose .initrd lacks them: FAIL" "$b/bad" "FAIL"
initrd_case "initrd: UKI that is not a PE file: INFO" "$b/notpe" "INFO"
initrd_case "initrd: separate image: PASS" "$b/img" "PASS"
initrd_case "initrd: nothing found: silent" "$b/none" ""
if ((EUID != 0)); then
  chmod 000 "$b/good/EFI/Linux/0123_linux-sl7.efi"
  initrd_case "initrd: UKI not readable as this user: INFO" "$b/good" "INFO"
  chmod 644 "$b/good/EFI/Linux/0123_linux-sl7.efi"
fi

# ---- stock-initramfs block: Omarchy's generated drop-ins we rely on ----
sed -n '/^# BEGIN stock-initramfs$/,/^# END stock-initramfs$/p' "$doctor" >"$tmp/stock.sh"
if [[ ! -s $tmp/stock.sh ]]; then
  echo "FAIL: stock-initramfs block not found in sl7-doctor" >&2
  exit 1
fi
# The two files exactly as Omarchy 4.6 writes them on romulus13
# (install/hardware/qualcomm/hamoa-display.sh, microsoft/surface-laptop-7.sh).
k=$tmp/k
mkdir -p "$k/stock" "$k/missing" "$k/edited" "$k/none"
cat >"$k/stock/qualcomm-hamoa-display.conf" <<'CONF'
MODULES+=(msm? dispcc_x1e80100? gpucc_x1e80100? gpucc_x1p42100? phy_qcom_edp?
  panel_edp? panel_samsung_atna33xc20? pwm_bl? leds_qcom_lpg? qcom_pbs?
  phy_qcom_qmp_combo? qrtr? qcom_pd_mapper? pmic_glink? pmic_glink_altmode?
  ps883x? gpio_sbu_mux? phy_nxp_ptn3222? display_connector? simple_bridge?)

# The Adreno X1-85's and X1-45's microcode, requested once when the display
# driver loads early. The board-signed zap shader is included by
# qcom-firmware-extract. Search like the kernel does: each suffix in every
# directory, then the next.
for firmware in qcom/gen70500_sqe.fw qcom/gen70500_gmu.bin qcom/gen71500_sqe.fw qcom/gen71500_gmu.bin; do
  for suffix in '' .zst .xz; do
    for directory in "${OMARCHY_QUALCOMM_FIRMWARE_ROOT:-/usr/lib/firmware}/updates" \
      "${OMARCHY_QUALCOMM_FIRMWARE_ROOT:-/usr/lib/firmware}"; do
      if [[ -f $directory/$firmware$suffix ]]; then
        FILES+=("$directory/$firmware$suffix")
        break 2
      fi
    done
  done
done
unset firmware directory suffix
CONF
cat >"$k/stock/surface-laptop-7-initramfs.conf" <<'CONF'
MODULES+=(surface_aggregator? surface_aggregator_registry? surface_hid_core?
  surface_hid?)
CONF
cp "$k/stock/surface-laptop-7-initramfs.conf" "$k/missing/"
# A hand edit that dropped the panel and left msm only in a comment.
sed -e 's/panel_edp? //' -e 's/^MODULES+=(msm? /# msm\nMODULES+=(/' \
  "$k/stock/qualcomm-hamoa-display.conf" >"$k/edited/qualcomm-hamoa-display.conf"
cp "$k/stock/surface-laptop-7-initramfs.conf" "$k/edited/"
# stock_case <name> <mkinitcpio dir> <want>
stock_case() {
  local name=$1 want=$3 got
  got=$(
    pass() { echo "PASS"; }
    fail() { echo "FAIL $1"; }
    warn() { echo "WARN"; }
    mkinitcpio_dir=$2
    # shellcheck disable=SC1091
    source "$tmp/stock.sh"
  )
  got=$(tr '\n' '|' <<<"$got")
  # shellcheck disable=SC2053 # $want is a glob on purpose
  if [[ $got == $want ]]; then
    echo "ok   $name"
  else
    echo "FAIL $name: got '$got', want '$want'" >&2
    failures=$((failures + 1))
  fi
}
stock_case "stock-initramfs: both files as Omarchy writes them: PASS PASS" "$k/stock" "PASS|PASS|"
stock_case "stock-initramfs: display file missing: WARN (fallback) then PASS" "$k/missing" "WARN|PASS|"
stock_case "stock-initramfs: neither file: WARN WARN" "$k/none" "WARN|WARN|"
stock_case "stock-initramfs: hand-edited display file: FAIL naming msm and panel-edp" "$k/edited" \
  "FAIL */qualcomm-hamoa-display.conf lacks msm panel-edp (*|PASS|"

# ---- addresses block: Wi-Fi/Bluetooth from microsoft-surface-snapdragon-addresses ----
sed -n '/^# BEGIN addresses$/,/^# END addresses$/p' "$doctor" >"$tmp/addr.sh"
if [[ ! -s $tmp/addr.sh ]]; then
  echo "FAIL: addresses block not found in sl7-doctor" >&2
  exit 1
fi
a=$tmp/a
mkdir -p "$a/efi" "$a/noefi" "$a/etc" "$a/etc-override" "$a/net/wlan0/wireless" "$a/net/wlan0/device" "$a/drivers/ath12k_wifi7_pci" "$a/bin"
touch "$a/rules"
ln -s "$a/drivers/ath12k_wifi7_pci" "$a/net/wlan0/device/driver"
# efivarfs: four attribute bytes, then the address 60:45:BD:12:34:58 (base+2).
printf '\x07\x00\x00\x00\x60\x45\xbd\x12\x34\x58' >"$a/efi/MacAddressEmulationAddress-b7f95555-4ea5-4786-b088-78ba350a1b56"
printf 'SURFACE_WIFI_ADDRESS="02:11:22:33:44:55"\n' >"$a/etc-override/surface-wifi-address.conf"
cat >"$a/bin/bluetoothctl" <<'SHIM'
#!/bin/bash
[[ -s $(dirname "$0")/bt ]] && printf 'Controller %s (public)\n\tName: x\n' "$(cat "$(dirname "$0")/bt")"
exit 0
SHIM
cat >"$a/bin/journalctl" <<'SHIM'
#!/bin/bash
cat "$(dirname "$0")/journal" 2>/dev/null
exit 0
SHIM
chmod +x "$a/bin/bluetoothctl" "$a/bin/journalctl"
# addr_case <name> <efivars> <etc> <wlan0 address> <bt address> <journal> <want glob>
addr_case() {
  local name=$1 want=$7 got
  printf '%s\n' "$4" >"$a/net/wlan0/address"
  printf '%s' "$5" >"$a/bin/bt"
  printf '%s' "$6" >"$a/bin/journal"
  got=$(
    pass() { echo "PASS $1"; }
    fail() { echo "FAIL $1"; }
    warn() { echo "WARN $1"; }
    export OMARCHY_SL7_EFIVARS=$2 OMARCHY_SL7_ETC=$3 OMARCHY_SL7_NET_DIR=$a/net
    export OMARCHY_SL7_BLUETOOTHCTL=$a/bin/bluetoothctl OMARCHY_SL7_JOURNALCTL=$a/bin/journalctl
    export OMARCHY_SL7_ADDR_RULES=$a/rules
    # shellcheck disable=SC1091
    source "$tmp/addr.sh"
  )
  got=$(tr '\n' '|' <<<"$got")
  # shellcheck disable=SC2053 # $want is a glob on purpose
  if [[ $got == $want ]]; then
    echo "ok   $name"
  else
    echo "FAIL $name: got '$got', want '$want'" >&2
    failures=$((failures + 1))
  fi
}
addr_case "addresses: Wi-Fi base-2 and Bluetooth base-1 in use: PASS PASS" "$a/efi" "$a/etc" \
  60:45:bd:12:34:56 60:45:bd:12:34:57 "" \
  "PASS Wi-Fi wlan0 uses its factory address 60:45:BD:12:34:56|PASS Bluetooth controller uses its factory address 60:45:BD:12:34:57|"
addr_case "addresses: NetworkManager cloned address, journal shows the factory one: PASS" "$a/efi" "$a/etc" \
  7a:11:22:33:44:55 60:45:BD:12:34:57 "Set wlan0 address to 60:45:BD:12:34:56 from the firmware address variable minus two
" "PASS Wi-Fi wlan0 was given 60:45:BD:12:34:56 this boot*|PASS Bluetooth*|"
addr_case "addresses: ath12k placeholder and wrong Bluetooth address: FAIL FAIL" "$a/efi" "$a/etc" \
  00:03:7f:01:02:03 60:45:BD:12:34:58 "" \
  "FAIL Wi-Fi wlan0 is 00:03:7F:01:02:03, not 60:45:BD:12:34:56*|FAIL Bluetooth controller is 60:45:BD:12:34:58, not 60:45:BD:12:34:57*|"
addr_case "addresses: no Bluetooth controller: FAIL" "$a/efi" "$a/etc" \
  60:45:bd:12:34:56 "" "" "PASS*|FAIL no Bluetooth controller*|"
addr_case "addresses: Wi-Fi override in /etc wins" "$a/efi" "$a/etc-override" \
  02:11:22:33:44:55 60:45:BD:12:34:57 "" "PASS Wi-Fi wlan0 uses its factory address 02:11:22:33:44:55|PASS*|"
addr_case "addresses: no UEFI variable: WARN, nothing compared" "$a/noefi" "$a/etc" \
  60:45:bd:12:34:56 60:45:BD:12:34:57 "" "WARN UEFI variable MacAddressEmulationAddress not found*|"
rm "$a/rules"
addr_case "addresses: package missing: FAIL" "$a/efi" "$a/etc" \
  60:45:bd:12:34:56 60:45:BD:12:34:57 "" "FAIL microsoft-surface-snapdragon-addresses not installed*|"

# ---- scriptlet: /etc/default/sl7-mac ETH_MAC override carried over ----
inst=$here/../omarchy-surface-sl7.install
m=$tmp/m
# mac_case <name> <sl7-mac file body or ""> <want wifi conf> <want bt conf>
mac_case() {
  local name=$1 got
  rm -rf "$m"
  mkdir -p "$m/default" "$m/systemd/system/sysinit.target.wants"
  ln -s /dev/null "$m/systemd/system/sysinit.target.wants/sl7-wifi-mac.service"
  [[ -z $2 ]] || printf '%s\n' "$2" >"$m/default/sl7-mac"
  (
    export OMARCHY_SL7_ETC=$m
    # shellcheck disable=SC1090
    source "$inst"
    _sl7_mac_migrate >/dev/null 2>&1
  )
  got="$(sed -n 's/^SURFACE_WIFI_ADDRESS=//p' "$m/surface-wifi-address.conf" 2>/dev/null)/$(sed -n 's/^SURFACE_BLUETOOTH_PUBLIC_ADDRESS=//p' "$m/surface-bluetooth-address.conf" 2>/dev/null)"
  [[ ! -e $m/systemd/system/sysinit.target.wants/sl7-wifi-mac.service && ! -L $m/systemd/system/sysinit.target.wants/sl7-wifi-mac.service ]] || got+=" (enable link left)"
  if [[ $got == "$3/$4" ]]; then
    echo "ok   $name"
  else
    echo "FAIL $name: got '$got', want '$3/$4'" >&2
    failures=$((failures + 1))
  fi
}
mac_case "scriptlet: no sl7-mac override: nothing written" "" "" ""
mac_case "scriptlet: ETH_MAC override: Wi-Fi -2, Bluetooth -1" 'ETH_MAC="60:45:bd:12:35:00"' \
  60:45:BD:12:34:FE 60:45:BD:12:34:FF
mac_case "scriptlet: malformed ETH_MAC: nothing written" 'ETH_MAC=60:45:bd' "" ""

if ((failures)); then
  echo "$failures case(s) failed" >&2
  exit 1
fi
echo "sl7-doctor provenance: all cases passed"
