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

# stat shim: prints the fixture's canned "<octal mode> <owner>", or fails
cat >"$tmp/stat-shim" <<'SHIM'
#!/bin/bash
cat "$(dirname "$0")/g/statout" 2>/dev/null
SHIM
chmod +x "$tmp/stat-shim"

# gate_case <name> <kernel> <flags> <rev> <statout> <want>
# flags (letters): V camera variant marker, B vd55g bound at *-0010, R udev rule
# 72 installed, S sensor subdev present, I bridge installed, U untrusted file
gate_case() {
  local name=$1 kernel_name=$2 flags=$3 rev=$4 statout=$5 want=$6 got g=$tmp/g
  rm -rf "$g"
  mkdir -p "$g/sys" "$g/v4l/v4l-subdev2" "$g/rules" "$g/dev"
  echo ov02c10 >"$g/v4l/v4l-subdev2/name"
  if [[ $flags == *V* ]]; then printf '1.0-1+camera-dkms\0' >"$g/marker"; else printf '1.0-1\0' >"$g/marker"; fi
  [[ $flags == *B* ]] && mkdir -p "$g/sys/bus/i2c/drivers/vd55g/0-0010"
  if [[ -n $rev ]]; then
    mkdir -p "$g/sys/module/vd55g/parameters"
    printf '%s\n' "$rev" >"$g/sys/module/vd55g/parameters/omarchy_sl7_ir_safety"
  fi
  [[ $flags == *R* ]] && : >"$g/rules/72-sl7-ir-bridge-sensor.rules"
  if [[ $flags == *S* ]]; then
    mkdir -p "$g/v4l/v4l-subdev3"
    echo "vd55g0 0-0010" >"$g/v4l/v4l-subdev3/name"
  fi
  if [[ $flags == *I* ]]; then
    printf '#!/bin/sh\n' >"$g/bridge"
    chmod +x "$g/bridge"
  fi
  [[ $flags == *U* ]] && printf 'since=1\nreason=sensor bound to driver "vd55g0", not vd55g\n' >"$g/untrusted"
  [[ -n $statout ]] && echo "$statout" >"$g/statout"
  got=$(
    pass() { echo "PASS"; }
    fail() { echo "FAIL"; }
    warn() { echo "WARN"; }
    kernel=$kernel_name
    export OMARCHY_SL7_MODULES_DIR=$tmp/modules
    export OMARCHY_SL7_SYSFS=$g/sys
    export OMARCHY_SL7_V4L_SYSFS=$g/v4l
    export OMARCHY_SL7_DT_MARKER=$g/marker
    export OMARCHY_SL7_UDEV_RULES=$g/rules
    export OMARCHY_SL7_DEV=$g/dev
    export OMARCHY_SL7_STAT=$tmp/stat-shim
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

ok600="600 root"
gate_case "ir gate: linux-sl7 is not checked (INFO only)" 7.2.15-sl7 IRSU "" "" "INFO"
gate_case "ir gate: linux-sl7 with no revision, no rule: still INFO only" 7.2.15-sl7 VBS "" "" "INFO"
gate_case "ir gate: variant, bound, revision 1, rule, 0600 node: all PASS" 7.3.6-omarchy VBRSI 1 "$ok600" "PASS PASS PASS"
gate_case "ir gate: revision 2 passes" 7.3.6-omarchy VBRSI 2 "$ok600" "PASS PASS PASS"
gate_case "ir gate: bound but no revision parameter: WARN" 7.3.6-omarchy VBRSI "" "$ok600" "WARN PASS PASS"
gate_case "ir gate: revision 0: WARN" 7.3.6-omarchy VBRSI 0 "$ok600" "WARN PASS PASS"
gate_case "ir gate: revision not an integer: WARN" 7.3.6-omarchy VBRSI abc "$ok600" "WARN PASS PASS"
gate_case "ir gate: variant active, vd55g not bound: WARN" 7.3.6-omarchy VRSI "" "$ok600" "WARN PASS PASS"
gate_case "ir gate: no variant, sensor present, not bound: WARN" 7.3.6-omarchy RSI "" "$ok600" "WARN PASS PASS"
gate_case "ir gate: rule 72 missing: WARN" 7.3.6-omarchy VBSI 1 "$ok600" "PASS WARN PASS"
gate_case "ir gate: node mode 0660: WARN" 7.3.6-omarchy VBRSI 1 "660 root" "PASS PASS WARN"
gate_case "ir gate: node owned by a user: WARN" 7.3.6-omarchy VBRSI 1 "600 chris" "PASS PASS WARN"
gate_case "ir gate: node not statable: WARN" 7.3.6-omarchy VBRSI 1 "" "PASS PASS WARN"
gate_case "ir gate: refused-session file: extra WARN" 7.3.6-omarchy VBRSIU 1 "$ok600" "PASS PASS PASS WARN"
gate_case "ir gate: no variant, no sensor, bridge installed: only the rule" 7.3.6-omarchy RI "" "" "PASS"
gate_case "ir gate: nothing relevant, no bridge: silent" 7.3.6-omarchy "" "" "" ""
gate_case "ir gate: variant, bound, no bridge: driver check only" 7.3.6-omarchy VB 1 "" "PASS"

if ((failures)); then
  echo "$failures case(s) failed" >&2
  exit 1
fi
echo "sl7-doctor provenance: all cases passed"
