#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# Fast static checks of the omarchy-sl7-dtbs sources: no kernel tree, no
# network, no build. check-dtbs.sh checks the built trees afterwards.
#   1. no trailing whitespace in the package
#   2. none of our patches adds an st,leds property
#   3. the sl7-*.patch files and the PKGBUILD's sources agree
#   4. the PKGBUILD conflicts with linux-sl7 and linux-omarchy-dtbs
#   4b. check-dtbs.sh still checks that &pm8550_flash stays disabled
#   5. no other package refers to this one (bar the two allowed readers), so
#      nothing installs it by itself
# Usage: fast-check.sh
set -euo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
repo="$(cd "$here/../.." && pwd)"
failed=0
fail() {
    echo "fast-check: $*" >&2
    failed=1
}

if grep -rIn '[[:space:]]$' "$here"; then
    fail "trailing whitespace found"
fi

# An added line that assigns the property. Comments may name it.
if grep -nE '^\+[[:space:]]*st,leds[[:space:]]*=' "$here"/sl7-*.patch; then
    fail "a patch adds st,leds"
fi

# makepkg finds a local source by its file name in the package directory, so
# the patches sit next to the PKGBUILD.
for p in "$here"/sl7-*.patch; do
    name="${p##*/}"
    grep -qE "^  $name\$" "$here/PKGBUILD" || fail "$name is not in the PKGBUILD sources"
done
while IFS= read -r name; do
    [[ -f $here/$name ]] || fail "the PKGBUILD names $name, which is not there"
done < <(grep -oE '^  sl7-[0-9]{4}-[^[:space:]]+\.patch$' "$here/PKGBUILD" | sed 's|^  ||')

# The built-tree check keeps the PM8550 flash (the retired emitter path) disabled.
grep -q 'qcom,spmi-flash-led' "$here/scripts/check-dtbs.sh" || fail "check-dtbs.sh no longer checks that &pm8550_flash stays disabled"

grep -qE '^conflicts=\(.*\blinux-sl7\b' "$here/PKGBUILD" || fail "PKGBUILD does not conflict with linux-sl7"
grep -qE '^conflicts=\(.*\blinux-omarchy-dtbs\b' "$here/PKGBUILD" || fail "PKGBUILD does not conflict with linux-omarchy-dtbs"

# Opt-in only: no existing package may depend on, recommend or provide it,
# and no installer or bootstrap script may install it. Two files only read
# the name, to report which package owns a device tree: sl7-doctor, and the
# test that feeds it a fake pacman.
allowed=(
    "$repo/pkgs/omarchy-surface-sl7/sl7-doctor"
    "$repo/pkgs/omarchy-surface-sl7/tests/doctor-provenance.sh"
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
