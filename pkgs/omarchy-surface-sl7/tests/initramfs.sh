#!/bin/bash
# shellcheck disable=SC2034
# Fixture tests for zz-omarchy-surface-sl7.conf and the sl7-firmware hook:
# what they add with and without Omarchy's generated drop-ins
# (qualcomm-hamoa-display.conf, surface-laptop-7-initramfs.conf). Both are
# sourced against temp-dir fixtures; nothing on the host is read or run.
set -u

here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
conf=$here/../zz-omarchy-surface-sl7.conf
hook=$here/../sl7-firmware
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

mkdir -p "$tmp/both" "$tmp/none" "$tmp/display-only"
touch "$tmp/both/qualcomm-hamoa-display.conf" "$tmp/both/surface-laptop-7-initramfs.conf"
touch "$tmp/display-only/qualcomm-hamoa-display.conf"

fw=$tmp/fw
mkdir -p "$fw/qcom/x1e80100/microsoft" "$fw/updates/qcom/x1e80100/microsoft"
touch "$fw/qcom/gen70500_sqe.fw.zst" "$fw/qcom/gen70500_gmu.bin.zst"
touch "$fw/qcom/x1e80100/microsoft/qcdxkmsuc8380.mbn.xz"
touch "$fw/updates/qcom/x1e80100/microsoft/qcdxkmsuc8380.mbn"

display='msm? dispcc-x1e80100? gpucc-x1e80100? phy-qcom-edp? panel-edp? ps883x? pmic_glink? pmic_glink_altmode? qrtr? leds_qcom_lpg?'
sam='surface_aggregator? surface_aggregator_registry? surface_hid_core? surface_hid?'
ours='surface_aggregator_hub? ucsi_glink? i2c-hid-of?'

failures=0
result() { # <name> <got> <want>
  if [[ $2 == "$3" ]]; then
    echo "ok   $1"
  else
    echo "FAIL $1: got '$2', want '$3'" >&2
    failures=$((failures + 1))
  fi
}

# conf_case <name> <mkinitcpio dir> <want MODULES>
conf_case() {
  local got
  got=$(
    MODULES=(stock?)
    HOOKS=(base)
    export OMARCHY_SL7_MKINITCPIO_DIR=$2
    # shellcheck disable=SC1090
    source "$conf"
    echo "${MODULES[*]} | ${HOOKS[*]}"
  )
  result "$1" "$got" "$3 | base sl7-firmware"
}
conf_case "conf: both Omarchy files: only ours" "$tmp/both" "stock? $ours"
conf_case "conf: neither file: ours plus both fallbacks" "$tmp/none" "stock? $ours $display $sam"
conf_case "conf: display file only: ours plus the SAM fallback" "$tmp/display-only" "stock? $ours $sam"

# hook_case <name> <mkinitcpio dir> <want files>
hook_case() {
  local got
  got=$(
    add_file() { printf '%s\n' "${1#"$fw"/}"; }
    warning() { echo "WARN"; }
    export SL7_FIRMWARE_ROOT=$fw
    export OMARCHY_SL7_MKINITCPIO_DIR=$2
    # shellcheck disable=SC1090
    source "$hook"
    build
  )
  result "$1" "$(tr '\n' ' ' <<<"$got" | sed 's/ $//')" "$3"
}
hook_case "hook: display file present: zap shader only, from updates/" "$tmp/both" \
  "updates/qcom/x1e80100/microsoft/qcdxkmsuc8380.mbn"
hook_case "hook: display file missing: microcode too" "$tmp/none" \
  "qcom/gen70500_sqe.fw.zst qcom/gen70500_gmu.bin.zst updates/qcom/x1e80100/microsoft/qcdxkmsuc8380.mbn"
rm "$fw/updates/qcom/x1e80100/microsoft/qcdxkmsuc8380.mbn" "$fw/qcom/x1e80100/microsoft/qcdxkmsuc8380.mbn.xz"
hook_case "hook: no zap shader anywhere: warns" "$tmp/both" "WARN"

if ((failures)); then
  echo "$failures case(s) failed" >&2
  exit 1
fi
echo "initramfs conf and hook: all cases passed"
