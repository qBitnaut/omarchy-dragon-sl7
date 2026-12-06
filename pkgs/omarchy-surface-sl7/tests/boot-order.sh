#!/bin/bash
# shellcheck disable=SC2034
# Fixture tests for the default kernel: set-boot-order (the scriptlet's package
# default), omarchy-surface-sl7-kernel (the switch) and sl7-doctor's boot-order
# block. limine-mkinitcpio and limine-entry-tool are stubs that model the menu
# order from BOOT_ORDER; nothing on the host is read or run.
set -u

here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
setbo=$here/../set-boot-order
switch=$here/../omarchy-surface-sl7-kernel
doctor=$here/../sl7-doctor
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

failures=0
ok() { echo "ok   $1"; }
bad() {
  echo "FAIL $1" >&2
  failures=$((failures + 1))
}
# expect <name> <got> <want>
expect() {
  if [[ $2 == "$3" ]]; then ok "$1"; else bad "$1: got '$2', want '$3'"; fi
}

# ---- set-boot-order -------------------------------------------------------
conf=$tmp/limine
sbo() { OMARCHY_SL7_LIMINE_DEFAULT=$conf bash "$setbo" >/dev/null; }
boot_order_line() { grep '^BOOT_ORDER=' "$conf" | tr '\n' '|'; }

rm -f "$conf"
sbo
[[ ! -e $conf ]] && ok "set-boot-order: no file, nothing created" || bad "set-boot-order created $conf"

printf 'ESP_PATH="/boot"\nBOOT_ORDER="linux-omarchy, linux-omarchy-*, *, *fallback, Snapshots"\nKERNEL_CMDLINE[default]+="root=x"\n' >"$conf"
sbo
expect "set-boot-order: first run puts linux-sl7 first" "$(boot_order_line)" 'BOOT_ORDER="linux-sl7, linux-omarchy, linux-omarchy-*, *, *fallback, Snapshots"|'
expect "set-boot-order: other lines kept" "$(grep -c 'ESP_PATH\|KERNEL_CMDLINE' "$conf")" 2
sbo
expect "set-boot-order: idempotent" "$(boot_order_line)" 'BOOT_ORDER="linux-sl7, linux-omarchy, linux-omarchy-*, *, *fallback, Snapshots"|'

printf 'BOOT_ORDER="linux-omarchy, linux-sl7, *, *fallback, Snapshots"\n' >"$conf"
sbo
expect "set-boot-order: a chosen linux-omarchy first survives the upgrade" "$(boot_order_line)" 'BOOT_ORDER="linux-omarchy, linux-sl7, *, *fallback, Snapshots"|'

printf "BOOT_ORDER='linux-omarchy, linux-sl7, *'\n" >"$conf"
sbo
expect "set-boot-order: single quotes, linux-sl7 named: untouched" "$(boot_order_line)" "BOOT_ORDER='linux-omarchy, linux-sl7, *'|"

printf 'ESP_PATH="/boot"\n' >"$conf"
sbo
expect "set-boot-order: no BOOT_ORDER: the default is written" "$(boot_order_line)" 'BOOT_ORDER="linux-sl7, *, *fallback, Snapshots"|'

printf 'BOOT_ORDER="linux-omarchy, *"\n' >"$conf"
sbo
expect "set-boot-order: linux-omarchy alone gets linux-sl7 in front" "$(boot_order_line)" 'BOOT_ORDER="linux-sl7, linux-omarchy, *"|'

# ---- omarchy-surface-sl7-kernel -------------------------------------------
mods=$tmp/modules
dropins=$tmp/dropins
mkdir -p "$mods/7.3.6-29-omarchy" "$mods/7.3.7-33-sl7-ARCH" "$mods/7.3.7-1-aarch64-ARCH" "$dropins" \
  "$tmp/omdtb" "$tmp/state" "$tmp/bin"
echo linux-omarchy >"$mods/7.3.6-29-omarchy/pkgbase"
echo linux-sl7 >"$mods/7.3.7-33-sl7-ARCH/pkgbase"
echo linux-aarch64 >"$mods/7.3.7-1-aarch64-ARCH/pkgbase"
touch "$mods/7.3.6-29-omarchy/v4l2loopback.ko.zst"
touch "$tmp/omdtb/x1e80100-microsoft-romulus13.dtb" "$tmp/ov.dtbo"
mkdir -p "$tmp/ovdir"
touch "$tmp/ovdir/x1e80100-microsoft-romulus13.dtb"
printf 'BOOT_ORDER="linux-t2, linux-omarchy, linux-omarchy-*, *, *fallback, Snapshots"\n' >"$dropins/omarchy-defaults.conf"
printf 'KERNEL_CMDLINE[default]+=" iommu.passthrough=0"\n' >"$dropins/omarchy-surface-sl7-iommu.conf"
printf 'DeviceTreeAuto=/boot/dtbs/qcom/x1e80100-microsoft-romulus13.dtb\n' >"$tmp/uki.conf"

# limine-mkinitcpio <kernel>: logs the call; the menu then leads with the first
# installed kernel BOOT_ORDER names, as limine-entry-tool would write it. STUB_FAIL
# makes it fail, STUB_NOREORDER leaves the menu as it was, STUB_LATE_FAIL fails
# after the menu was reordered (a post hook can).
cat >"$tmp/bin/limine-mkinitcpio" <<'STUB'
#!/bin/bash
echo "$*" >>"$STUB_STATE/mkinitcpio.log"
[[ -z ${STUB_FAIL:-} ]] || exit 1
[[ -z ${STUB_NOREORDER:-} ]] || exit 0
order=$(sed -nE 's/^BOOT_ORDER="([^"]*)"$/\1/p' "$OMARCHY_SL7_LIMINE_DEFAULT" | tail -n 1)
IFS=', ' read -ra pats <<<"$order"
for p in "${pats[@]}"; do
  for k in linux-omarchy linux-sl7 linux-aarch64; do
    # shellcheck disable=SC2053
    if [[ $k == $p ]]; then
      echo "$k" >"$STUB_STATE/menu-first"
      # a late failure: the first call only, after the menu was reordered
      if [[ -n ${STUB_LATE_FAIL:-} && ! -e $STUB_STATE/late-failed ]]; then
        touch "$STUB_STATE/late-failed"
        exit 1
      fi
      exit 0
    fi
  done
done
STUB
cat >"$tmp/bin/limine-entry-tool" <<'STUB'
#!/bin/bash
first=$(cat "$STUB_STATE/menu-first" 2>/dev/null)
echo "Omarchy"
for k in linux-omarchy linux-sl7 linux-aarch64; do
  [[ $k == "$first" ]] && echo "├─ $k"
done
for k in linux-omarchy linux-sl7 linux-aarch64; do
  [[ $k == "$first" ]] || echo "├─ $k"
done
STUB
chmod +x "$tmp/bin/"*

sw() { # <args...>: run the switch against the fixtures; output in $out, status in $rc
  out=$(
    STUB_STATE=$tmp/state OMARCHY_SL7_LIMINE_DEFAULT=$conf OMARCHY_SL7_LIMINE_DROP_INS=$dropins \
      OMARCHY_SL7_LIMINE_SHARE=$tmp/none OMARCHY_SL7_LIMINE_ETC_CONF=$tmp/none.conf \
      OMARCHY_SL7_MODULES_DIR=$mods OMARCHY_QUALCOMM_UKI_CONFIG=$tmp/uki.conf \
      OMARCHY_SL7_OMARCHY_DTB_DIR=$tmp/omdtb OMARCHY_SL7_OMARCHY_UKI_CONFIG=$tmp/none-om.conf \
      OMARCHY_SL7_DT_OVERLAY=${OVERLAY:-$tmp/ov.dtbo} OMARCHY_SL7_OVERLAID_DTB_DIR=$tmp/ovdir \
      OMARCHY_SL7_LIMINE_MKINITCPIO=$tmp/bin/limine-mkinitcpio OMARCHY_SL7_LIMINE_ENTRY_TOOL=$tmp/bin/limine-entry-tool \
      OMARCHY_SL7_BOOT_BACKEND=$tmp/none-backend OMARCHY_SL7_KERNEL_LOCK=$tmp/lock OMARCHY_SL7_KERNEL_NOROOT=1 \
      bash "$switch" "$@" 2>&1
  )
  rc=$?
}
calls() { [[ -r $tmp/state/mkinitcpio.log ]] && tr '\n' ' ' <"$tmp/state/mkinitcpio.log" | sed 's/ $//'; return 0; }
reset_log() { rm -f "$tmp/state/mkinitcpio.log"; }

printf 'ESP_PATH="/boot"\nBOOT_ORDER="linux-sl7, linux-omarchy, linux-omarchy-*, *, *fallback, Snapshots"\nKERNEL_CMDLINE[default]+="root=x"' >"$conf"
echo linux-sl7 >"$tmp/state/menu-first"

sw status
if [[ $rc == 0 && $out == *"Default kernel:       linux-sl7 (7.3.7-33-sl7-ARCH)"* ]]; then ok "status: linux-sl7 is the default"; else bad "status: $out"; fi

sw linux-omarchy --dry-run
expect "dry run: rc" "$rc" 0
expect "dry run: nothing written" "$(boot_order_line)" 'BOOT_ORDER="linux-sl7, linux-omarchy, linux-omarchy-*, *, *fallback, Snapshots"|'
[[ ! -e $tmp/state/mkinitcpio.log ]] && ok "dry run: nothing rebuilt" || bad "dry run rebuilt"

reset_log
sw linux-omarchy
expect "linux-omarchy: rc" "$rc" 0
expect "linux-omarchy first, linux-sl7 second, then the rest" "$(boot_order_line)" 'BOOT_ORDER="linux-omarchy, linux-sl7, linux-omarchy-*, *, *fallback, Snapshots"|'
expect "linux-omarchy: the chosen kernel's image is rebuilt" "$(calls)" "linux-omarchy"
expect "linux-omarchy: other settings kept, one BOOT_ORDER" "$(grep -c 'ESP_PATH\|KERNEL_CMDLINE\|^BOOT_ORDER' "$conf")" 3
[[ $out != *WARNING* ]] && ok "linux-omarchy: no warnings with v4l2loopback present" || bad "unexpected warnings: $out"

reset_log
sw linux-omarchy
expect "linux-omarchy again: nothing to do" "$rc|$(calls)" "0|"

sbo
expect "an upgrade's set-boot-order keeps the switch" "$(boot_order_line)" 'BOOT_ORDER="linux-omarchy, linux-sl7, linux-omarchy-*, *, *fallback, Snapshots"|'

sw status
if [[ $out == *"Default kernel:       linux-omarchy (7.3.6-29-omarchy)"* ]]; then ok "status: linux-omarchy is the default"; else bad "status: $out"; fi

reset_log
sw linux-sl7
expect "back to linux-sl7: rc" "$rc" 0
expect "back to linux-sl7: order" "$(boot_order_line)" 'BOOT_ORDER="linux-sl7, linux-omarchy, linux-omarchy-*, *, *fallback, Snapshots"|'
expect "back to linux-sl7: rebuilt" "$(calls)" "linux-sl7"

# BOOT_ORDER only in a drop-in (no assignment in /etc/default/limine yet).
printf 'ESP_PATH="/boot"\n' >"$conf"
echo linux-aarch64 >"$tmp/state/menu-first"
reset_log
sw linux-omarchy
expect "drop-in order is kept after the two kernels" "$(boot_order_line)" 'BOOT_ORDER="linux-omarchy, linux-sl7, linux-t2, linux-omarchy-*, *, *fallback, Snapshots"|'

# An order without "*": it is added, so the rescue kernel still gets an entry.
printf 'BOOT_ORDER="linux-sl7"\n' >"$conf"
echo linux-sl7 >"$tmp/state/menu-first"
sw linux-omarchy
expect 'no "*" in the order: one is added' "$(boot_order_line)" 'BOOT_ORDER="linux-omarchy, linux-sl7, *"|'
printf 'BOOT_ORDER="linux-sl7, *fallback, Snapshots"\n' >"$conf"
echo linux-sl7 >"$tmp/state/menu-first"
sw linux-omarchy
expect 'no "*": it goes before *fallback' "$(boot_order_line)" 'BOOT_ORDER="linux-omarchy, linux-sl7, *, *fallback, Snapshots"|'

# Failures roll back.
start='BOOT_ORDER="linux-sl7, linux-omarchy, *"'
printf '%s\nESP_PATH="/boot"\n' "$start" >"$conf"
echo linux-sl7 >"$tmp/state/menu-first"
reset_log
STUB_FAIL=1 sw linux-omarchy
expect "failed rebuild: rc" "$rc" 1
expect "failed rebuild: file restored" "$(cat "$conf")" "$(printf '%s\nESP_PATH="/boot"' "$start")"
expect "failed rebuild before any change: only the attempt" "$(calls)" "linux-omarchy"
reset_log
rm -f "$tmp/state/late-failed"
STUB_LATE_FAIL=1 sw linux-omarchy
expect "failed late: rc" "$rc" 1
expect "failed late: file restored" "$(cat "$conf")" "$(printf '%s\nESP_PATH="/boot"' "$start")"
expect "failed late: the old first kernel is rebuilt" "$(calls)" "linux-omarchy linux-sl7"
reset_log
STUB_NOREORDER=1 sw linux-omarchy
expect "target not first in the menu: rc" "$rc" 1
expect "target not first in the menu: file restored" "$(cat "$conf")" "$(printf '%s\nESP_PATH="/boot"' "$start")"

# Checks.
reset_log
mv "$tmp/omdtb/x1e80100-microsoft-romulus13.dtb" "$tmp/omdtb/x.bak"
sw linux-omarchy
expect "no linux-omarchy-dtbs: refused" "$rc|$(calls)" "1|"
[[ $out == *"linux-omarchy-dtbs"* ]] && ok "no linux-omarchy-dtbs: says why" || bad "no linux-omarchy-dtbs: $out"
expect "no linux-omarchy-dtbs: file untouched" "$(boot_order_line)" 'BOOT_ORDER="linux-sl7, linux-omarchy, *"|'
sw linux-omarchy --force
expect "--force goes on" "$rc|$(boot_order_line)" '0|BOOT_ORDER="linux-omarchy, linux-sl7, *"|'
mv "$tmp/omdtb/x.bak" "$tmp/omdtb/x1e80100-microsoft-romulus13.dtb"

printf '%s\n' "$start" >"$conf"
echo linux-sl7 >"$tmp/state/menu-first"
mv "$mods/7.3.6-29-omarchy/v4l2loopback.ko.zst" "$tmp/v4l2.bak"
sw linux-omarchy
expect "no v4l2loopback: warns, still switches" "$rc|$(boot_order_line)" '0|BOOT_ORDER="linux-omarchy, linux-sl7, *"|'
[[ $out == *"WARNING: no v4l2loopback module"* ]] && ok "no v4l2loopback: warning names it" || bad "no v4l2loopback: $out"
mv "$tmp/v4l2.bak" "$mods/7.3.6-29-omarchy/v4l2loopback.ko.zst"

printf '%s\n' "$start" >"$conf"
echo linux-sl7 >"$tmp/state/menu-first"
OVERLAY=$tmp/none.dtbo sw linux-omarchy
[[ $rc == 0 && $out == *"WARNING: omarchy-sl7-dtbs is not installed"* ]] && ok "no omarchy-sl7-dtbs: warns (no IR camera)" || bad "no omarchy-sl7-dtbs: $rc $out"
rm -f "$tmp/ovdir/x1e80100-microsoft-romulus13.dtb"
printf '%s\n' "$start" >"$conf"
echo linux-sl7 >"$tmp/state/menu-first"
sw linux-omarchy
[[ $rc == 0 && $out == *"WARNING: omarchy-sl7-dtbs is installed but its overlaid romulus13"* ]] && ok "overlay not applied: warns" || bad "overlay not applied: $rc $out"
touch "$tmp/ovdir/x1e80100-microsoft-romulus13.dtb"

printf '%s\n' "$start" >"$conf"
echo linux-sl7 >"$tmp/state/menu-first"
mv "$dropins/omarchy-surface-sl7-iommu.conf" "$tmp/iommu.bak"
sw linux-omarchy
expect "no iommu.passthrough=0 for linux-omarchy: refused" "$rc" 1
sw linux-sl7
expect "no iommu.passthrough=0 does not matter for linux-sl7" "$rc" 0
mv "$tmp/iommu.bak" "$dropins/omarchy-surface-sl7-iommu.conf"

printf 'DeviceTreeAuto=/x/other.dtb\n' >"$tmp/uki.conf"
sw linux-sl7 --dry-run
expect "uki.conf without romulus13: refused" "$rc" 1
printf 'DeviceTreeAuto=/boot/dtbs/qcom/x1e80100-microsoft-romulus13.dtb\n' >"$tmp/uki.conf"

rm -rf "$mods/7.3.7-33-sl7-ARCH"
sw linux-sl7
expect "linux-sl7 not installed: refused" "$rc" 1
sw linux-omarchy --dry-run
[[ $rc == 0 && $out == *"WARNING: linux-sl7 is not installed"* ]] && ok "no second kernel: warns" || bad "no second kernel: $rc $out"

sw bogus
expect "unknown argument: usage, rc 2" "$rc" 2

# ---- sl7-doctor boot-order block ------------------------------------------
sed -n '/^# BEGIN boot-order$/,/^# END boot-order$/p' "$doctor" >"$tmp/block.sh"
if [[ ! -s $tmp/block.sh ]]; then
  bad "boot-order block not found in sl7-doctor"
else
  dmods=$tmp/dmods
  rm -rf "$dmods"
  mkdir -p "$dmods/a" "$dmods/b" "$dmods/c" "$tmp/dnone"
  echo linux-sl7 >"$dmods/a/pkgbase"
  echo linux-omarchy >"$dmods/b/pkgbase"
  echo linux-aarch64 >"$dmods/c/pkgbase"
  touch "$dmods/b/v4l2loopback.ko.zst"
  touch "$tmp/omdtb/x1e80100-microsoft-romulus13.dtb"
  printf '#!/bin/sh\n' >"$tmp/ir-bridge"
  chmod +x "$tmp/ir-bridge"
  # doc_case <name> <BOOT_ORDER or ""> <running kernel dir> <want, one word per line>
  doc_case() {
    local name=$1 order=$2 running=$3 want=$4 got
    if [[ -n $order ]]; then printf 'BOOT_ORDER="%s"\n' "$order" >"$tmp/dlimine"; else : >"$tmp/dlimine"; fi
    got=$(
      pass() { echo "PASS"; }
      fail() { echo "FAIL"; }
      warn() { echo "WARN"; }
      limine_default=$tmp/dlimine
      kernel=$running
      export OMARCHY_SL7_MODULES_DIR=$dmods OMARCHY_SL7_LIMINE_SHARE=$tmp/dnone \
        OMARCHY_SL7_LIMINE_ETC_CONF=$tmp/dnone.conf OMARCHY_SL7_LIMINE_DROP_INS=$tmp/dnone \
        OMARCHY_SL7_OMARCHY_DTB_DIR=$tmp/omdtb SL7_IR_BRIDGE_BIN=$tmp/ir-bridge
      # shellcheck disable=SC1091
      source "$tmp/block.sh"
    )
    got=$(sed -E 's/^(PASS|WARN|FAIL).*/\1/; s/^INFO.*/INFO/' <<<"$got" | tr '\n' ' ' | sed 's/ $//')
    expect "doctor: $name" "$got" "$want"
  }
  doc_case "linux-sl7 first, linux-omarchy second: PASS" \
    "linux-sl7, linux-omarchy, linux-omarchy-*, *, *fallback, Snapshots" a "PASS"
  doc_case "linux-omarchy first, linux-sl7 second: PASS" \
    "linux-omarchy, linux-sl7, linux-omarchy-*, *, *fallback, Snapshots" b "PASS"
  doc_case "default differs from the running kernel: PASS and INFO" \
    "linux-omarchy, linux-sl7, *, *fallback, Snapshots" a "PASS INFO"
  doc_case "linux-omarchy left to the wildcard: WARN" \
    "linux-sl7, *, *fallback, Snapshots" a "WARN"
  doc_case "rescue kernel named first: WARN" \
    "linux-aarch64, linux-sl7, linux-omarchy, *" a "WARN"
  doc_case "wildcard first: WARN" "*, *fallback, Snapshots" a "WARN"
  doc_case "no assignment anywhere: WARN" "" a "WARN"
  doc_case "linux-t2 (not installed) before the kernels: PASS" \
    "linux-t2, linux-omarchy, linux-sl7, *" b "PASS"
  rm -f "$dmods/b/v4l2loopback.ko.zst"
  doc_case "linux-omarchy first without v4l2loopback: PASS then WARN" \
    "linux-omarchy, linux-sl7, *" b "PASS WARN"
  doc_case "linux-sl7 first without v4l2loopback on linux-omarchy: PASS" \
    "linux-sl7, linux-omarchy, *" a "PASS"
  touch "$dmods/b/v4l2loopback.ko.zst"
  rm -f "$tmp/omdtb/x1e80100-microsoft-romulus13.dtb"
  doc_case "linux-omarchy first without linux-omarchy-dtbs: PASS then WARN" \
    "linux-omarchy, linux-sl7, *" b "PASS WARN"
  rm -rf "$dmods/b"
  doc_case "linux-omarchy not installed: linux-sl7 first is PASS" \
    "linux-omarchy, linux-sl7, *" a "PASS"
fi

if ((failures)); then
  echo "$failures case(s) failed" >&2
  exit 1
fi
echo "boot order: all cases passed"
