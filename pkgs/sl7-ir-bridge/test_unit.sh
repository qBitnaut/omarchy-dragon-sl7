#!/bin/sh
# SPDX-License-Identifier: MIT
# Guard: no sandbox directive in sl7-ir-bridge.service may hide a path the
# bridge reads at run time. pkgrel 10 shipped ProtectKernelModules=yes, which
# makes /usr/lib/modules inaccessible, so ir_trust.c could not read pkgbase and
# the gate refused linux-sl7. Usage: sh test_unit.sh [unit-file]
# Touches only temp files. Run with: make check
#
# Paths the bridge reads (keep READ_PATHS and the rules in awk in step with
# ir_trust.c, ir_emitter.c, ir_camss.c, ir_logind.c, sl7-ir-bridge.c):
#   /usr/lib/modules/<release>/pkgbase   -> ProtectKernelModules must be off
#   /sys (sysfs chain, module parameters) -> read-only is fine, hidden is not
#   /proc/<pid>/fd of other users         -> ProtectProc must be default
#   /dev/video* /dev/media* /dev/v4l-*    -> PrivateDevices must be off
#   /run/dbus/system_bus_socket (sd-bus, logind PrepareForSleep and Inhibit)
#                                         -> not hidden, AF_UNIX allowed, the
#                                            syscall filter keeps socket I/O
# Read-only (ProtectSystem=strict) is fine for the bus socket: connect() on a
# socket inode needs no writable mount. PrivateNetwork=yes is fine too: it
# only separates abstract sockets, the bus is a path socket.
set -eu

unit=${1:-sl7-ir-bridge.service}
READ_PATHS="/usr/lib/modules /sys /proc /dev /run/dbus"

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
		if (k == "RestrictAddressFamilies") {
			if (v == "none")
				bad("RestrictAddressFamilies=none blocks the system bus (AF_UNIX)")
			else if (v ~ /^~/ && (" " substr(v, 2) " ") ~ /[ \t]AF_UNIX[ \t]/)
				bad("RestrictAddressFamilies=" v " blocks the system bus (AF_UNIX)")
			else if (v !~ /^~/ && v != "" && (" " v " ") !~ /[ \t]AF_UNIX[ \t]/)
				bad("RestrictAddressFamilies=" v " does not allow the system bus (AF_UNIX)")
		}
		if (k == "SystemCallFilter" && v != "") {
			if (v ~ /^~/) {
				m = split(substr(v, 2), E, " ")
				for (e = 1; e <= m; e++)
					if (E[e] ~ /^(@network-io|socket|connect|sendmsg|recvmsg)(:.*)?$/)
						bad("SystemCallFilter=" v " denies " E[e] " (sd-bus to the system bus)")
			} else {
				allow_lists++
				if ((" " v " ") ~ /[ \t](@system-service|@network-io)[ \t]/)
					allow_net = 1
			}
		}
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
	END {
		if (allow_lists && !allow_net)
			bad("SystemCallFilter allow list has neither @system-service nor @network-io (sd-bus)")
		exit rc + 0
	}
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
mutate '/^\[Service\]/a InaccessiblePaths=/run/dbus' "InaccessiblePaths=/run/dbus"
mutate '/^\[Service\]/a InaccessiblePaths=-/run' "InaccessiblePaths=-/run"
mutate '/^\[Service\]/a TemporaryFileSystem=/run' "TemporaryFileSystem=/run"
mutate 's/^RestrictAddressFamilies=.*/RestrictAddressFamilies=AF_INET AF_INET6/' "RestrictAddressFamilies without AF_UNIX"
mutate 's/^RestrictAddressFamilies=.*/RestrictAddressFamilies=~AF_UNIX/' "RestrictAddressFamilies=~AF_UNIX"
mutate 's/^RestrictAddressFamilies=.*/RestrictAddressFamilies=none/' "RestrictAddressFamilies=none"
mutate '/^\[Service\]/a SystemCallFilter=~@network-io' "SystemCallFilter=~@network-io"
mutate '/^\[Service\]/a SystemCallFilter=~connect' "SystemCallFilter=~connect"
mutate 's/^SystemCallFilter=@system-service$/SystemCallFilter=@basic-io @file-system @io-event/' "SystemCallFilter allow list without socket I/O"

# Unrelated settings must not trip it.
ok() { # <sed expression> <description>
	sed "$1" "$unit" > "$tmp/ok.service"
	if ! check_unit "$tmp/ok.service" > /dev/null; then
		echo "test_unit: FAIL: guard rejected $2" >&2
		fail=1
	fi
}
ok '/^\[Service\]/a InaccessiblePaths=/home' "InaccessiblePaths=/home"
ok '/^\[Service\]/a InaccessiblePaths=/run/user' "InaccessiblePaths=/run/user"
ok 's/^RestrictAddressFamilies=.*/RestrictAddressFamilies=AF_UNIX AF_NETLINK/' "RestrictAddressFamilies=AF_UNIX AF_NETLINK"
ok '/^\[Service\]/a SystemCallFilter=~@clock' "SystemCallFilter=~@clock"

# The shipped unit must keep these lines: the bridge needs AF_UNIX and socket
# I/O for the system bus (sleep protection, ir_logind.c).
for want in 'RestrictAddressFamilies=AF_UNIX' 'SystemCallFilter=@system-service'; do
	if ! grep -qx "$want" "$unit"; then
		echo "test_unit: FAIL: $unit lacks $want" >&2
		fail=1
	fi
done

[ "$fail" -eq 0 ] && echo "test_unit: all checks passed"
exit "$fail"
