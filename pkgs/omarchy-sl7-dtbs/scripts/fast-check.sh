#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# Fast static checks of the omarchy-sl7-dtbs sources: no kernel tree, no
# network, no build. check-dtbs.sh checks the built overlay afterwards.
#   1. no trailing whitespace in the package
#   2. the overlay sets st,leds once, to 1, on the vd55g0 node, and never
#      enables the PM8550 flash (&pm8550_flash)
#   3. the overlay keeps the version placeholder the PKGBUILD fills in, and
#      its b2sum in the PKGBUILD is current
#   4. the PKGBUILD neither provides nor conflicts with linux-sl7 or
#      linux-omarchy-dtbs (it installs next to both), and ships no install
#      script
#   4b. check-dtbs.sh still checks that &pm8550_flash stays disabled
#   5. no other package refers to this one (bar the allowed readers and an
#      optdepends), so nothing installs it by itself
# Usage: fast-check.sh
set -euo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
repo="$(cd "$here/../.." && pwd)"
dtso="$here/x1e80100-microsoft-romulus13-sl7.dtso"
failed=0
fail() {
    echo "fast-check: $*" >&2
    failed=1
}

if grep -rIn '[[:space:]]$' "$here"; then
    fail "trailing whitespace found"
fi

# An assignment of the property, not a comment naming it.
leds="$(grep -cE '^[[:space:]]*st,leds[[:space:]]*=' "$dtso" || true)"
[[ $leds == 1 ]] || fail "the overlay must set st,leds exactly once (found $leds)"
grep -qE '^[[:space:]]*st,leds = <1>;' "$dtso" || fail "the overlay's st,leds is not <1>"
grep -qE '^[[:space:]]*compatible = "st,vd55g0";' "$dtso" || fail "the overlay has no st,vd55g0 node"
if grep -qE 'pm8550_flash|qcom,spmi-flash-led' "$dtso"; then
    fail "the overlay touches the PM8550 flash"
fi

grep -q '"@SL7_DTBS_VERSION@"' "$dtso" || fail "the overlay lost the @SL7_DTBS_VERSION@ placeholder"
sum="$(b2sum "$dtso" | cut -d' ' -f1)"
grep -qF "b2sums=('$sum')" "$here/PKGBUILD" || fail "the PKGBUILD b2sum of ${dtso##*/} is not $sum"

if grep -qE '^(conflicts|provides|replaces)=\(.*\b(linux-sl7|linux-omarchy-dtbs)\b' "$here/PKGBUILD"; then
    fail "the PKGBUILD provides, replaces or conflicts with linux-sl7 or linux-omarchy-dtbs"
fi
if grep -qE '^install=' "$here/PKGBUILD"; then
    fail "the package must not have an install script"
fi

# The built-tree check keeps the PM8550 flash (the retired emitter path) disabled.
grep -q 'qcom,spmi-flash-led' "$here/scripts/check-dtbs.sh" || fail "check-dtbs.sh no longer checks that &pm8550_flash stays disabled"

# Opt-in only: no existing package may depend on or provide it,
# and no installer or bootstrap script may install it. These files only name
# it: sl7-doctor and its test (which package owns a device tree, whether the
# overlay is installed), update-uki-dtbs and its test (where the overlay is
# and what to say about it), omarchy-surface-sl7's optdepends (a hint pacman
# prints, never an install) and the READMEs.
allowed=(
    "$repo/pkgs/omarchy-surface-sl7/PKGBUILD"
    "$repo/pkgs/omarchy-surface-sl7/.SRCINFO"
    "$repo/pkgs/omarchy-surface-sl7/sl7-doctor"
    "$repo/pkgs/omarchy-surface-sl7/tests/doctor-provenance.sh"
    "$repo/pkgs/omarchy-surface-sl7/update-uki-dtbs"
    "$repo/pkgs/omarchy-surface-sl7/tests/update-uki-dtbs.sh"
    "$repo/pkgs/omarchy-surface-sl7/README.md"
    "$repo/pkgs/sl7-ir-bridge/README.md"
)
others="$(grep -rIl 'omarchy-sl7-dtbs' "$repo/pkgs" "$repo/installer" "$repo/tools" 2> /dev/null |
    grep -v "^$here/" | grep -vxF "$(printf '%s\n' "${allowed[@]}")" || true)"
if [[ -n $others ]]; then
    echo "$others" >&2
    fail "other files refer to omarchy-sl7-dtbs (it must stay opt-in; allowed readers are listed in fast-check.sh)"
fi

if ((failed)); then
    exit 1
fi
echo "fast-check: OK"
