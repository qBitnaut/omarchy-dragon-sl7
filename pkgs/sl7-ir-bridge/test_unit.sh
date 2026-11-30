#!/bin/sh
# SPDX-License-Identifier: MIT
# Guard: no sandbox directive in sl7-ir-bridge.service may hide a path the
# bridge reads at run time. pkgrel 10 shipped ProtectKernelModules=yes, which
# makes /usr/lib/modules inaccessible, so ir_trust.c could not read pkgbase and
# the gate refused linux-sl7. Usage: sh test_unit.sh [unit-file]
# Touches only temp files. Run with: make check
#
# Paths the bridge reads (keep READ_PATHS and the rules in awk in step with
# ir_trust.c, ir_emitter.c, ir_camss.c, sl7-ir-bridge.c):
#   /usr/lib/modules/<release>/pkgbase   -> ProtectKernelModules must be off
#   /sys (sysfs chain, module parameters) -> read-only is fine, hidden is not
#   /proc/<pid>/fd of other users         -> ProtectProc must be default
#   /dev/video* /dev/media* /dev/v4l-*    -> PrivateDevices must be off
set -eu

unit=${1:-sl7-ir-bridge.service}
READ_PATHS="/usr/lib/modules /sys /proc /dev"

# Print every violation in <file>; exit status 1 when there is any.
check_unit() {
	awk -v paths="$READ_PATHS" '
	BEGIN { n = split(paths, P, " ") }
	/^[ \t]*[#;]/ { next }
	/^\[/ { sect = $0; next }
	sect != "[Service]" { next }
	{
		i = index($0, "=")
		if (!i) next
		k = substr($0, 1, i - 1); v = substr($0, i + 1)
		gsub(/^[ \t]+|[ \t]+$/, "", k); gsub(/^[ \t]+|[ \t]+$/, "", v)
		if (k == "ProtectKernelModules" && v ~ /^(yes|true|on|1)$/)
			bad("ProtectKernelModules=" v " hides /usr/lib/modules (pkgbase)")
		if (k == "ProtectProc" && v != "default" && v != "")
			bad("ProtectProc=" v " hides other users processes (/proc/<pid>/fd scan)")
		if (k == "PrivateDevices" && v ~ /^(yes|true|on|1)$/)
			bad("PrivateDevices=" v " hides the /dev video and media nodes")
		if (k == "InaccessiblePaths" || k == "TemporaryFileSystem") {
			m = split(v, E, " ")
			for (e = 1; e <= m; e++) {
				path = E[e]; sub(/^[-+]/, "", path); sub(/:.*$/, "", path)
				sub(/\/+$/, "", path); if (path == "") path = "/"
				for (j = 1; j <= n; j++)
					if (path == "/" || path == P[j] || index(P[j] "/", path "/") == 1)
						bad(k "=" E[e] " hides " P[j])
			}
		}
	}
	function bad(msg) { print "unit violation: " msg; rc = 1 }
	END { exit rc + 0 }
	' "$1"
}

fail=0
if check_unit "$unit"; then
	echo "test_unit: $unit hides no path the bridge reads"
else
	echo "test_unit: FAIL: $unit" >&2
	fail=1
fi

# Self-test with mutated copies: each mutation must be caught, so the guard
# itself cannot rot into always passing.
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
n=0
mutate() { # <sed expression> <description>
	n=$((n + 1))
	sed "$1" "$unit" > "$tmp/m$n.service"
	if check_unit "$tmp/m$n.service" > /dev/null; then
		echo "test_unit: FAIL: guard missed: $2" >&2
		fail=1
	fi
}
mutate 's/^ProtectKernelModules=.*/ProtectKernelModules=yes/' "ProtectKernelModules=yes"
mutate 's/^ProtectProc=.*/ProtectProc=invisible/' "ProtectProc=invisible"
mutate '/^\[Service\]/a PrivateDevices=yes' "PrivateDevices=yes"
mutate '/^\[Service\]/a InaccessiblePaths=/usr/lib/modules' "InaccessiblePaths=/usr/lib/modules"
mutate '/^\[Service\]/a InaccessiblePaths=-/sys' "InaccessiblePaths=-/sys"
mutate '/^\[Service\]/a TemporaryFileSystem=/usr:ro' "TemporaryFileSystem=/usr"
mutate '/^\[Service\]/a InaccessiblePaths=/usr/lib' "InaccessiblePaths=/usr/lib"

# An unrelated path must not trip it.
sed '/^\[Service\]/a InaccessiblePaths=/home' "$unit" > "$tmp/ok.service"
if ! check_unit "$tmp/ok.service" > /dev/null; then
	echo "test_unit: FAIL: guard rejected InaccessiblePaths=/home" >&2
	fail=1
fi

[ "$fail" -eq 0 ] && echo "test_unit: all checks passed"
exit "$fail"
