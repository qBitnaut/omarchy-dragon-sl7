#!/bin/bash
# Fixture tests for update-uki-dtbs. Every path is a temp-dir fixture and
# Omarchy's writer is a stub that records its arguments and environment.
# Nothing on the host is read or run.
set -u

here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
script=$here/../update-uki-dtbs
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
r13=x1e80100-microsoft-romulus13.dtb
r15=x1e80100-microsoft-romulus15.dtb

failures=0
ok() { echo "ok   $1"; }
bad() {
  echo "FAIL $1" >&2
  failures=$((failures + 1))
}

# fixture: linux-sl7 7.2.14 and 7.2.15, linux-aarch64's trees in boot/qcom
setup() {
  rm -rf "$tmp/f"
  local f=$tmp/f
  mkdir -p "$f/modules/7.2.14-sl7/dtbs/qcom" "$f/modules/7.2.15-sl7/dtbs/qcom" \
    "$f/modules/7.2.0-aarch64" "$f/boot/qcom" "$f/etc"
  echo linux-sl7 >"$f/modules/7.2.14-sl7/pkgbase"
  echo linux-sl7 >"$f/modules/7.2.15-sl7/pkgbase"
  echo linux-aarch64 >"$f/modules/7.2.0-aarch64/pkgbase"
  echo old13 >"$f/modules/7.2.14-sl7/dtbs/qcom/$r13"
  echo sl7-13 >"$f/modules/7.2.15-sl7/dtbs/qcom/$r13"
  echo sl7-15 >"$f/modules/7.2.15-sl7/dtbs/qcom/$r15"
  echo alarm13 >"$f/boot/qcom/$r13"
  echo alarm15 >"$f/boot/qcom/$r15"
  printf '[UKI]\nSecureBootSigningTool=x\n' >"$f/etc/uki.conf"
  cat >"$f/writer" <<'STUB'
#!/bin/bash
d=$(dirname "$0")
printf '%s|%s|%s\n' "$*" "${OMARCHY_QUALCOMM_DTB_DIR:-}" "${OMARCHY_QUALCOMM_UKI_CONFIG:-}" >>"$d/writer.log"
exit "${STUB_RC:-0}"
STUB
  chmod +x "$f/writer"
}

run() { # mode args...
  local f=$tmp/f
  OMARCHY_SL7_MODULES_DIR=$f/modules OMARCHY_QUALCOMM_UKI_CONFIG=$f/etc/uki.conf \
    OMARCHY_SL7_BOOT_DTB_DIR=$f/boot/qcom OMARCHY_SL7_QUALCOMM_DTB_WRITER=${WRITER:-$tmp/f/writer} \
    bash "$script" "$@" >"$tmp/out" 2>&1
}

# 1. alpm mode: copies the newest linux-sl7 trees, keeps the ALARM originals,
#    runs Omarchy's writer once on boot/qcom with --install, leaves uki.conf alone.
setup
run
rc=$?
f=$tmp/f
if ((rc == 0)) && [[ $(<"$f/boot/qcom/$r13") == sl7-13 && $(<"$f/boot/qcom/$r15") == sl7-15 &&
  $(<"$f/boot/qcom/$r13.alarm-orig") == alarm13 ]]; then ok "copies linux-sl7 7.2.15's trees, keeps the ALARM originals"; else bad "copy step (rc $rc)"; fi
if [[ $(<"$f/writer.log") == "--install|$f/boot/qcom|$f/etc/uki.conf" ]]; then
  ok "runs Omarchy's writer once with --install on boot/qcom"
else bad "writer call: $(cat "$f/writer.log")"; fi
if ! grep -q 'OMARCHY QUALCOMM' "$f/etc/uki.conf"; then ok "writes no block itself when Omarchy's writer exists"; else bad "wrote a block"; fi

# 2. idempotent: a second run keeps the .alarm-orig and the copies
run
if [[ $(<"$f/boot/qcom/$r13.alarm-orig") == alarm13 && $(<"$f/boot/qcom/$r13") == sl7-13 ]]; then
  ok "second run keeps .alarm-orig"
else bad "second run changed .alarm-orig"; fi

# 3. boot hook: skips callers that build no image
setup
HOOK_CALLER=limine-install run --boot-hook
rc=$?
if ((rc == 0)) && [[ ! -e $f/writer.log && $(<"$f/boot/qcom/$r13") == alarm13 ]]; then
  ok "boot hook: limine-install is skipped"
else bad "boot hook ran for limine-install"; fi

# 4. boot hook: image build pins the writer to boot/qcom
for caller in limine-mkinitcpio-install omarchy-boot-rebuild ""; do
  setup
  HOOK_CALLER=$caller run --boot-hook
  rc=$?
  if ((rc == 0)) && [[ $(<"$f/writer.log") == "--install|$f/boot/qcom|$f/etc/uki.conf" &&
    $(<"$f/boot/qcom/$r13") == sl7-13 ]]; then
    ok "boot hook: '${caller:-no caller}' copies and pins the writer"
  else bad "boot hook '${caller:-no caller}' (rc $rc): $(cat "$f/writer.log" 2>/dev/null)"; fi
done

# 5. boot hook never fails, even when the copy cannot happen
setup
chmod 0555 "$f/boot/qcom"
HOOK_CALLER=limine-mkinitcpio-install run --boot-hook
rc=$?
chmod 0755 "$f/boot/qcom"
if ((EUID == 0)); then
  ok "boot hook failure path (skipped as root)"
elif ((rc == 0)) && [[ ! -e $f/writer.log ]]; then
  ok "boot hook: copy failure exits 0 and leaves the writer's result alone"
else bad "boot hook copy failure: rc $rc, writer $(cat "$f/writer.log" 2>/dev/null)"; fi

# 6. without linux-sl7 nothing happens (the cut-over to Omarchy's kernel)
setup
rm -rf "$f/modules/7.2.14-sl7" "$f/modules/7.2.15-sl7"
HOOK_CALLER=limine-mkinitcpio-install run --boot-hook
rc1=$?
run
rc2=$?
if ((rc1 == 0 && rc2 == 0)) && [[ ! -e $f/writer.log && $(<"$f/boot/qcom/$r13") == alarm13 ]]; then
  ok "no linux-sl7: no copy, no writer call"
else bad "no linux-sl7 path"; fi

# 7. --print changes nothing
setup
run --print
if [[ ! -e $f/writer.log && $(<"$f/boot/qcom/$r13") == alarm13 ]] && grep -q "OMARCHY_QUALCOMM_DTB_DIR=$f/boot/qcom" "$tmp/out"; then
  ok "--print is a dry run"
else bad "--print: $(cat "$tmp/out")"; fi

# 8. fallback without Omarchy's writer: the legacy block, replaced in place
setup
WRITER=$tmp/none run
WRITER=$tmp/none run
want="DeviceTreeAuto=$f/boot/qcom/$r13 $f/boot/qcom/$r15"
if [[ $(grep -c '^# BEGIN OMARCHY QUALCOMM DEVICE TREES$' "$f/etc/uki.conf") == 1 ]] &&
  grep -qx "$want" "$f/etc/uki.conf" && [[ $(grep -c '^\[UKI\]$' "$f/etc/uki.conf") == 1 ]] &&
  grep -q '^SecureBootSigningTool=x$' "$f/etc/uki.conf"; then
  ok "fallback writer: one block, one [UKI], rest kept"
else bad "fallback writer: $(cat "$f/etc/uki.conf")"; fi

# 9. usage
setup
run --bogus
if (($? == 2)); then ok "unknown option exits 2"; else bad "unknown option"; fi

if ((failures)); then
  echo "$failures case(s) failed" >&2
  exit 1
fi
echo "update-uki-dtbs: all cases passed"
