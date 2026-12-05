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
run_case "stock kernel without the marker fails" \
  7.3.6-omarchy "$tmp/absent" "" "FAIL"

# ---- ir-gate block: warn-only mirror of the sl7-ir-bridge emitter gate ----
sed -n '/^# BEGIN ir-gate$/,/^# END ir-gate$/p' "$doctor" >"$tmp/gate.sh"
if [[ ! -s $tmp/gate.sh ]]; then
  echo "FAIL: ir-gate block not found in sl7-doctor" >&2
  exit 1
fi

# gate_case <name> <kernel> <flags> <rev> <want>
# flags (letters): V camera variant marker, B vd55g bound at *-0010, S sensor
# subdev present, I bridge installed, U untrusted file
gate_case() {
  local name=$1 kernel_name=$2 flags=$3 rev=$4 want=$5 got g=$tmp/g
  rm -rf "$g"
  mkdir -p "$g/sys" "$g/v4l/v4l-subdev2"
  echo ov02c10 >"$g/v4l/v4l-subdev2/name"
  if [[ $flags == *V* ]]; then printf '1.0-1+camera-dkms\0' >"$g/marker"; else printf '1.0-1\0' >"$g/marker"; fi
  [[ $flags == *B* ]] && mkdir -p "$g/sys/bus/i2c/drivers/vd55g/0-0010"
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
    warn() { echo "WARN"; }
    kernel=$kernel_name
    export OMARCHY_SL7_MODULES_DIR=$tmp/modules
    export OMARCHY_SL7_SYSFS=$g/sys
    export OMARCHY_SL7_V4L_SYSFS=$g/v4l
    export OMARCHY_SL7_DT_MARKER=$g/marker
    export SL7_IR_BRIDGE_BIN=$g/bridge
    export SL7_IR_BRIDGE_UNTRUSTED=$g/untrusted
    # shellcheck disable=SC1091
    source "$tmp/gate.sh"
  )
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

if ((failures)); then
  echo "$failures case(s) failed" >&2
  exit 1
fi
echo "sl7-doctor provenance: all cases passed"
