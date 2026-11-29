#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# Check the Surface Laptop 7 device trees of omarchy-sl7-dtbs, as built.
# Needs dtc and fdtget (the dtc package) on PATH, or DTC and FDTGET set.
# Usage: check-dtbs.sh <dtb-dir> [default|camera-dkms]
#
# The IR emitter must never be reachable from a stock kernel, whatever the
# variant, so in every tree of every variant:
#   - there is no st,leds property (the vd55g0 driver of Omarchy's kernel
#     would take it as the strobe output), and no st,vd55g0 or st,vd55g1
#     compatible that driver could bind;
#   - the PM8550 flash LED controller (&pm8550_flash) is not enabled: the
#     emitter is lit by the sensor's own strobe pin, not by that flash;
# and on the 13.8 inch the IR sensor is described with the private
# compatible omarchy-sl7,vd55g0-ir, and with nothing else.
#
# The default variant must also leave Omarchy's camera setup as it is: CCI0
# and the CSIPHY0 endpoint are disabled, because CAMSS holds back every
# camera until all the sensors it lists have bound, and the front camera
# keeps its 19.2 MHz clock, the only one Omarchy's ov02c10 accepts. The
# camera-dkms variant enables both and clocks the front camera from 12 MHz.
set -euo pipefail

dir="${1:?usage: check-dtbs.sh <dtb-dir> [default|camera-dkms]}"
variant="${2:-default}"
dtc="${DTC:-dtc}"
fdtget="${FDTGET:-fdtget}"

case "$variant" in
    default | camera-dkms) ;;
    *)
        echo "check-dtbs: unknown variant: $variant" >&2
        exit 2
        ;;
esac

failed=0
fail() {
    echo "check-dtbs: $*" >&2
    failed=1
}

# get <dtb> <node> <property>: the value, or nothing when it is not there.
get() {
    "$fdtget" -t "${4:-s}" "$1" "$2" "$3" 2> /dev/null || true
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

ir_node=/soc@0/cci@ac15000/i2c-bus@0/camera@10
cci0=/soc@0/cci@ac15000
csiphy0_ep=/soc@0/isp@acb7000/ports/port@0/endpoint
front_cam=/soc@0/cci@ac16000/i2c-bus@1/camera@36

for model in romulus13 romulus15; do
    dtb="$dir/x1e80100-microsoft-$model.dtb"
    [[ -f $dtb ]] || {
        fail "$dtb is missing"
        continue
    }
    echo "check-dtbs: $model ($variant)"

    # The property name sits in the strings block of the blob, and the
    # compatible in the structure block, so look at the raw bytes too, not
    # only at the decompiled text.
    if grep -aq 'st,leds' "$dtb"; then
        fail "$model: the blob contains st,leds"
    fi
    if grep -aq 'st,vd55g' "$dtb"; then
        fail "$model: the blob contains an st,vd55g compatible"
    fi
    # linux-sl7 binds its QSPI SPI controllers as qcom,geni-spi-qspi (with
    # GPI protocol 4); Omarchy's kernel binds qcom,geni-qspi (with 9). These
    # trees are for Omarchy's kernel and must never carry the linux-sl7 one.
    if grep -aq 'qcom,geni-spi-qspi' "$dtb"; then
        fail "$model: the blob has the linux-sl7 QSPI compatible"
    fi
    text="$("$dtc" -q -I dtb -O dts "$dtb")"
    if grep -q 'st,leds' <<< "$text"; then
        fail "$model: st,leds in the tree"
    fi
    if grep -q 'st,vd55g' <<< "$text"; then
        fail "$model: an st,vd55g compatible in the tree"
    fi
    # The IR emitter is not the PM8550 flash: that controller (&pm8550_flash)
    # must stay disabled in every tree.
    if flash_led_enabled <<< "$text" | grep -q enabled; then
        fail "$model: the PM8550 flash LED controller (&pm8550_flash) is enabled"
    fi

    marker="$(get "$dtb" / omarchy-sl7,dtbs-version)"
    if [[ ! $marker =~ ^[0-9]+(\.[0-9]+)*-[0-9]+(\.[0-9]+)*(\+camera-dkms)?$ ]]; then
        fail "$model: bad or missing omarchy-sl7,dtbs-version: '$marker'"
    elif [[ $variant == camera-dkms && $marker != *+camera-dkms ]]; then
        fail "$model: the camera-dkms build is not marked: '$marker'"
    elif [[ $variant == default && $marker == *+camera-dkms ]]; then
        fail "$model: the default build is marked camera-dkms: '$marker'"
    fi

    pld="$(get "$dtb" /pld-power@81f30000 compatible)"
    [[ $pld == qcom,x1e80100-pld-power ]] || fail "$model: PLD node missing: '$pld'"

    # The front camera is Omarchy's node, with the privacy LED.
    [[ -n $(get "$dtb" "$front_cam" compatible) ]] || fail "$model: no front camera node"
    [[ $(get "$dtb" "$front_cam" led-names) == privacy ]] || fail "$model: front camera lost its privacy LED"

    if [[ $model == romulus15 ]]; then
        # Only the common deltas on the 15 inch.
        [[ -z $(get "$dtb" "$ir_node" compatible) ]] || fail "romulus15: has an IR camera node"
        [[ -z $(get "$dtb" /clock-12000000 clock-frequency u) ]] || fail "romulus15: has the 12 MHz clock"
        [[ $(get "$dtb" "$front_cam" assigned-clock-rates u) == 19200000 ]] ||
            fail "romulus15: the front camera is not on 19.2 MHz"
        continue
    fi

    ir="$(get "$dtb" "$ir_node" compatible)"
    [[ $ir == omarchy-sl7,vd55g0-ir ]] || fail "romulus13: IR compatible is '$ir', not the private one alone"
    [[ $(get "$dtb" "$ir_node" omarchy-sl7,strobe-gpio u) == 1 ]] || fail "romulus13: IR strobe property missing"
    [[ $(get "$dtb" "$ir_node" led-names) == privacy ]] || fail "romulus13: IR camera has no privacy LED"
    if [[ $(grep -c 'omarchy-sl7,vd55g0-ir' <<< "$text") != 1 ]]; then
        fail "romulus13: the IR compatible must appear exactly once"
    fi

    cci_status="$(get "$dtb" "$cci0" status)"
    ep_status="$(get "$dtb" "$csiphy0_ep" status)"
    rate="$(get "$dtb" "$front_cam" assigned-clock-rates u)"
    xvclk="$(get "$dtb" /clock-12000000 clock-frequency u)"
    case "$variant" in
        default)
            [[ $cci_status == disabled ]] || fail "romulus13: CCI0 is '$cci_status', not disabled"
            [[ $ep_status == disabled ]] || fail "romulus13: the CSIPHY0 endpoint is '$ep_status', not disabled"
            [[ $rate == 19200000 ]] || fail "romulus13: the front camera is not on 19.2 MHz"
            [[ -z $xvclk ]] || fail "romulus13: has the 12 MHz clock"
            ;;
        camera-dkms)
            [[ $cci_status == okay ]] || fail "romulus13: CCI0 is '$cci_status', not okay"
            [[ -z $ep_status ]] || fail "romulus13: the CSIPHY0 endpoint is '$ep_status', not enabled"
            [[ -z $rate ]] || fail "romulus13: the front camera still has an assigned clock rate"
            [[ $xvclk == 12000000 ]] || fail "romulus13: the 12 MHz clock is missing"
            ;;
    esac
done

if ((failed)); then
    exit 1
fi
echo "check-dtbs: OK ($variant)"
