#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# Check the omarchy-sl7-dtbs overlay, as built, against a linux-omarchy-dtbs
# romulus13: apply it as update-uki-dtbs does (fdtoverlay) and check the
# merged tree. Needs dtc, fdtoverlay and fdtget (the dtc package) on PATH, or
# DTC, FDTOVERLAY and FDTGET set.
# Usage: check-dtbs.sh <overlay.dtbo> <romulus13.dtb> [label]
#
# The merged tree must have:
#   - the IR sensor at CCI0 master 0, 0x10, for linux-omarchy's vd55g0 and
#     nothing else (compatible st,vd55g0 alone), with st,leds = <1> (the
#     strobe the driver limits), reset, rails and the camera indicator as its
#     privacy LED: the same node, the same phandle, as the front camera's;
#   - its rails pinned at 1.2 V, 1.8 V and 1.8 V (VANA never 2.8 V);
#   - CCI0 enabled and the CSIPHY0 endpoint linked to the sensor;
#   - the front camera on its own 12 MHz oscillator with the 250 MHz link;
#   - the PM8550 flash LED controller (&pm8550_flash) still disabled: the
#     emitter is lit by the sensor's strobe pin, not by that flash;
#   - Omarchy's QSPI binding (qcom,geni-qspi), never linux-sl7's
#     (qcom,geni-spi-qspi);
#   - the omarchy-sl7,dtbs-version marker;
# and, decompiled, differ from the base tree by nothing but additions and the
# few properties the overlay is meant to change.
set -euo pipefail

dtbo="${1:?usage: check-dtbs.sh <overlay.dtbo> <romulus13.dtb> [label]}"
base="${2:?usage: check-dtbs.sh <overlay.dtbo> <romulus13.dtb> [label]}"
label="${3:-${base##*/}}"
dtc="${DTC:-dtc}"
fdtoverlay="${FDTOVERLAY:-fdtoverlay}"
fdtget="${FDTGET:-fdtget}"

failed=0
fail() {
    echo "check-dtbs ($label): $*" >&2
    failed=1
}

work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
merged="$work/merged.dtb"

if ! "$fdtoverlay" -i "$base" -o "$merged" "$dtbo"; then
    echo "check-dtbs ($label): the overlay does not apply to $base" >&2
    exit 1
fi

# get <node> <property> [type]: the value, or nothing when it is not there.
get() {
    "$fdtget" -t "${3:-s}" "$merged" "$1" "$2" 2> /dev/null || true
}

# flash_led_enabled: reads decompiled device tree text, prints "enabled" for
# every node whose compatible names the Qualcomm SPMI flash LED controller
# (qcom,spmi-flash-led, which &pm8550_flash is) and whose status is okay or
# absent. A node nested in another does not hide it: the nodes are tracked by
# depth.
flash_led_enabled() {
    awk '
        /\{[[:space:]]*$/ { d++; flash[d] = 0; status[d] = "okay"; next }
        /compatible = .*"qcom,spmi-flash-led"/ { flash[d] = 1 }
        /status = / { status[d] = ($0 ~ /"okay"/ || $0 ~ /"ok"/) ? "okay" : "off" }
        /^[[:space:]]*\};/ {
            if (flash[d] && status[d] == "okay") print "enabled"
            d--
        }
    '
}

ir=/soc@0/cci@ac15000/i2c-bus@0/camera@10
cci0=/soc@0/cci@ac15000
csiphy0_ep=/soc@0/isp@acb7000/ports/port@0/endpoint
front=/soc@0/cci@ac16000/i2c-bus@1/camera@36
ind=/leds/led-camera-indicator
regs=/soc@0/rsc@17500000/regulators-8

text="$("$dtc" -q -I dtb -O dts "$merged")"
base_text="$("$dtc" -q -I dtb -O dts "$base")"

# The IR sensor.
[[ $(get "$ir" compatible) == st,vd55g0 ]] || fail "IR sensor compatible is '$(get "$ir" compatible)', not st,vd55g0 alone"
[[ $(get "$ir" reg x) == 10 ]] || fail "IR sensor is not at 0x10"
[[ $(get "$ir" st,leds u) == 1 ]] || fail "IR sensor st,leds is '$(get "$ir" st,leds u)', not 1"
[[ $(grep -c 'st,leds' <<< "$text") == 1 ]] || fail "st,leds must appear exactly once (on the IR sensor)"
[[ $(grep -c '"st,vd55g' <<< "$text") == 1 ]] || fail "an st,vd55g compatible must appear exactly once (the IR sensor)"
[[ $(get "$ir" led-names) == privacy ]] || fail "IR sensor has no privacy LED"
led="$(get "$ind" phandle x)"
[[ -n $led && $(get "$ir" leds x) == "$led" ]] || fail "IR sensor LED is not the camera indicator ($(get "$ir" leds x) vs $led)"
[[ $(get "$front" leds x) == "$led" ]] || fail "the front camera lost the camera indicator"
[[ $(get "$front" led-names) == privacy ]] || fail "the front camera lost its privacy LED"
[[ -n $(get "$ir" reset-gpios x) ]] || fail "IR sensor has no reset GPIO"
[[ $(get "$ir" assigned-clock-rates u) == 19200000 ]] || fail "IR sensor MCLK is not 19.2 MHz"
[[ $(get "$ir/port/endpoint" link-frequencies x) == "0 17f60880" ]] ||
    fail "IR link frequency is not 402 MHz: '$(get "$ir/port/endpoint" link-frequencies x)'"

# The rails, pinned, and the supplies pointing at them.
for rail in "ldo2 1200000 VCORE" "ldo4 1800000 VDDIO" "ldo6 1800000 VANA"; do
    read -r node uv supply <<< "$rail"
    [[ $(get "$regs/$node" regulator-min-microvolt u) == "$uv" &&
        $(get "$regs/$node" regulator-max-microvolt u) == "$uv" ]] ||
        fail "$node is not pinned at $uv uV"
    [[ -n $(get "$regs/$node" phandle x) && $(get "$ir" "$supply-supply" x) == "$(get "$regs/$node" phandle x)" ]] ||
        fail "$supply-supply is not $node"
done

# CCI0 and CSIPHY0.
[[ $(get "$cci0" status) == okay ]] || fail "CCI0 is '$(get "$cci0" status)', not okay"
[[ -z $(get "$csiphy0_ep" status) ]] || fail "the CSIPHY0 endpoint is '$(get "$csiphy0_ep" status)'"
[[ $(get "$csiphy0_ep" remote-endpoint x) == "$(get "$ir/port/endpoint" phandle x)" ]] ||
    fail "the CSIPHY0 endpoint does not link to the IR sensor"
[[ $(get "$ir/port/endpoint" remote-endpoint x) == "$(get "$csiphy0_ep" phandle x)" ]] ||
    fail "the IR sensor endpoint does not link to CSIPHY0"

# The front camera.
xvclk="$(get /clock-12000000 phandle x)"
[[ $(get /clock-12000000 clock-frequency u) == 12000000 ]] || fail "no 12 MHz oscillator"
[[ -n $xvclk && $(get "$front" clocks x) == "$xvclk" ]] || fail "the front camera is not on the 12 MHz oscillator"
[[ $(get "$front" assigned-clock-rates u) == 12000000 ]] || fail "the front camera clock rate is not 12 MHz"
[[ $(get "$front/port/endpoint" link-frequencies x) == "0 ee6b280" ]] ||
    fail "the front camera link is not 250 MHz: '$(get "$front/port/endpoint" link-frequencies x)'"

# The flash, QSPI and the marker.
if flash_led_enabled <<< "$text" | grep -q enabled; then
    fail "the PM8550 flash LED controller (&pm8550_flash) is enabled"
fi
if grep -aq 'qcom,geni-spi-qspi' "$merged"; then
    fail "the linux-sl7 QSPI compatible is in the tree"
fi
[[ $(grep -c '"qcom,geni-qspi"' <<< "$text") == "$(grep -c '"qcom,geni-qspi"' <<< "$base_text")" ]] ||
    fail "the qcom,geni-qspi nodes changed"
marker="$(get / omarchy-sl7,dtbs-version)"
[[ $marker =~ ^[0-9]+(\.[0-9]+)*-[0-9]+(\.[0-9]+)*$ ]] || fail "bad or missing omarchy-sl7,dtbs-version: '$marker'"

# Nothing of the base tree goes but what the overlay replaces: the front
# camera's clock and link, CCI0's status, the clock rate of CCI0 master 0,
# and the camera indicator's node line, which gains the overlay's label.
printf '%s\n' "$base_text" > "$work/base.dts"
printf '%s\n' "$text" > "$work/merged.dts"
removed="$(diff "$work/base.dts" "$work/merged.dts" | sed -n 's/^< //p' |
    grep -vE '^[[:space:]]*(clocks|assigned-clocks|assigned-clock-rates|link-frequencies|status|clock-frequency) = ' |
    grep -vE '^[[:space:]]*(\};)?$' | grep -vxE '[[:space:]]*led-camera-indicator \{' || true)"
if [[ -n $removed ]]; then
    printf '%s\n' "$removed" >&2
    fail "the overlay removes or changes more of Omarchy's tree than it should"
fi

if ((failed)); then
    exit 1
fi
echo "check-dtbs ($label): OK, marker $marker"
