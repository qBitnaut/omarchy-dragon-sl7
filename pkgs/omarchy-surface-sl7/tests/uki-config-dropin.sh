#!/bin/bash
# Fixture tests for zz-omarchy-sl7-uki-config.conf, the mkinitcpio drop-in that
# gives linux-omarchy's UKI its own ukify configuration. The drop-in is sourced
# the way mkinitcpio sources it (KERNELVERSION set, _optukiconfig possibly set)
# against temp-dir fixtures. Nothing on the host is read or run.
set -u

here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
dropin=$here/../zz-omarchy-sl7-uki-config.conf
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

mkdir -p "$tmp/modules/7.3.6-29-omarchy" "$tmp/modules/7.3.7-33-sl7-ARCH" "$tmp/modules/7.3.7-1-aarch64-ARCH"
echo linux-omarchy >"$tmp/modules/7.3.6-29-omarchy/pkgbase"
echo linux-sl7 >"$tmp/modules/7.3.7-33-sl7-ARCH/pkgbase"
echo linux-aarch64 >"$tmp/modules/7.3.7-1-aarch64-ARCH/pkgbase"
conf=$tmp/uki-linux-omarchy.conf

failures=0
# dropin_case <name> <KERNELVERSION or -unset-> <_optukiconfig before> <want after>
dropin_case() {
  local name=$1 got
  got=$(
    OMARCHY_SL7_MODULES_DIR=$tmp/modules OMARCHY_SL7_OMARCHY_UKI_CONFIG=$conf \
      bash -u -c '
        _optukiconfig=$2
        [[ $1 == -unset- ]] || KERNELVERSION=$1
        # shellcheck disable=SC1090
        source "$3"
        printf "%s|%s|%s" "$_optukiconfig" "${_sl7_uki_config-gone}" "${_sl7_pkgbase-gone}"
      ' _ "$2" "$3" "$dropin" 2>/dev/null
  )
  if [[ $got == "$4|gone|gone" ]]; then
    echo "ok   $name"
  else
    echo "FAIL $name: got '$got', want '$4|gone|gone'" >&2
    failures=$((failures + 1))
  fi
}

: >"$conf"
dropin_case "linux-omarchy gets the copy" 7.3.6-29-omarchy "" "$conf"
dropin_case "linux-sl7 keeps uki.conf" 7.3.7-33-sl7-ARCH "" ""
dropin_case "linux-aarch64 keeps uki.conf" 7.3.7-1-aarch64-ARCH "" ""
dropin_case "an explicit --ukiconfig is left alone" 7.3.6-29-omarchy /explicit.conf /explicit.conf
dropin_case "KERNELVERSION none" none "" ""
dropin_case "KERNELVERSION unset (not a build run)" -unset- "" ""
dropin_case "a kernel without a module tree" 7.3.9-1-omarchy "" ""
rm -f "$conf"
dropin_case "no copy (linux-omarchy alone, or no linux-sl7): uki.conf" 7.3.6-29-omarchy "" ""

if ((failures)); then
  echo "$failures case(s) failed" >&2
  exit 1
fi
echo "uki-config drop-in: all cases passed"
