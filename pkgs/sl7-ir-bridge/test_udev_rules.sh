#!/bin/bash
# Static test of 72-sl7-ir-bridge-sensor.rules against fixture devices. It
# evaluates only the match keys the rule uses (SUBSYSTEM, KERNEL, ATTR{name});
# it never calls udev against the system and touches nothing outside a
# temporary directory.
set -uo pipefail

here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
rules=$here/72-sl7-ir-bridge-sensor.rules
other=$here/71-sl7-ir-bridge.rules
fail=0

bad() { echo "FAIL: $*" >&2; fail=1; }
ok() { echo "ok: $*"; }

mapfile -t lines < <(grep -Ev '^[[:space:]]*(#|$)' "$rules")
((${#lines[@]} == 1)) || bad "expected exactly one rule line, found ${#lines[@]}"
rule=${lines[0]:-}

# value of a match key, for example: val 'KERNEL' '=='
val() { sed -n "s/.*[ ,]$1$2\"\\([^\"]*\\)\".*/\\1/p" <<<", $rule" | head -n1; }
m_sub=$(val 'SUBSYSTEM' '==')
m_kern=$(val 'KERNEL' '==')
m_name=$(val 'ATTR{name}' '==')
[[ -n $m_sub && -n $m_kern && -n $m_name ]] || bad "a match key is missing"

# does the rule match a fixture device (subsystem, kernel, name attribute)?
# The values are udev globs, so the right-hand sides are deliberately unquoted.
# shellcheck disable=SC2053
matches() {
	[[ $1 == $m_sub && $2 == $m_kern && $3 == $m_name ]]
}

expect() { # want subsystem kernel name label
	local got=no
	matches "$2" "$3" "$4" && got=yes
	if [[ $got == "$1" ]]; then ok "$5: match=$got"; else bad "$5: match=$got, wanted $1"; fi
}

expect yes video4linux v4l-subdev3 'vd55g0 10-0010' 'vd55g0 subdev'
expect yes video4linux v4l-subdev0 'vd55g1 3-0010' 'vd55g1 subdev'
expect no video4linux v4l-subdev1 'ov02c10 4-0036' 'front camera subdev (ov02c10)'
expect no video4linux v4l-subdev2 'msm_csiphy0' 'CAMSS csiphy subdev'
expect no video4linux video6 'vd55g0 10-0010' 'a video node, even with the same name'
expect no video4linux video0 'msm_vfe0_rdi0' 'CAMSS video node'
expect no video4linux video42 'SL7 IR Camera' 'IR loopback'
expect no media media0 'vd55g0 10-0010' 'media node'

if grep -q 'TAG-="uaccess"' <<<"$rule"; then ok "drops uaccess"; else bad "does not drop uaccess"; fi
if grep -q 'GROUP="root"' <<<"$rule"; then ok "group root"; else bad "group is not root"; fi
if grep -q 'MODE="0600"' <<<"$rule"; then ok "mode 0600"; else bad "mode is not 0600"; fi
if grep -q 'TAG+=' <<<"$rule"; then bad "adds a tag"; else ok "adds no tag"; fi
if grep -Eq '(^|[ ,])(RUN|SYMLINK|ENV\{[^}]*\})[+:]?=' <<<"$rule"; then bad "has RUN/SYMLINK/ENV"; else ok "no RUN/SYMLINK/ENV"; fi

# ordering: after 70-uaccess.rules (adds the tag), before 73-seat-late.rules
name=$(basename "$rules")
if [[ $name > 70-uaccess.rules && $name < 73-seat-late.rules ]]; then ok "sorts between 70 and 73"; else bad "name sorts outside 70..73"; fi
if grep -Eq 'vd55g|v4l-subdev' "$other"; then bad "71 rules also touch the sensor"; else ok "71 rules do not touch the sensor"; fi

if grep -nP '[ \t\r]+$' "$rules" "$0"; then bad "trailing whitespace"; else ok "no trailing whitespace"; fi

# syntax lint when this udevadm has "verify" (parses a file; no system access)
if command -v udevadm >/dev/null 2>&1 && udevadm verify --help >/dev/null 2>&1; then
	tmp=$(mktemp -d) && trap 'rm -rf "$tmp"' EXIT
	cp "$rules" "$tmp/"
	if udevadm verify --no-style "$tmp/$name" >/dev/null 2>&1; then ok "udevadm verify"; else bad "udevadm verify"; fi
else
	echo "skip: udevadm verify not available"
fi

exit "$fail"
