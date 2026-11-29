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
printf 'omarchy-sl7-dtbs 1.0-1\0' >"$tmp/marker"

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

if ((failures)); then
  echo "$failures case(s) failed" >&2
  exit 1
fi
echo "sl7-doctor provenance: all cases passed"
