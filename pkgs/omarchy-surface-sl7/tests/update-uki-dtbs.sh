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
# Records its call. With STUB_WRITE=1 it also replaces the block in the given
# configuration with one listing the romulus trees of the given directory, as
# Omarchy's writer does.
d=$(dirname "$0")
printf '%s|%s|%s\n' "$*" "${OMARCHY_QUALCOMM_DTB_DIR:-}" "${OMARCHY_QUALCOMM_UKI_CONFIG:-}" >>"$d/writer.log"
if [[ -n ${STUB_WRITE:-} ]]; then
  c=$OMARCHY_QUALCOMM_UKI_CONFIG
  awk '$0 == "# BEGIN OMARCHY QUALCOMM DEVICE TREES" { m = 1; next }
    m && $0 == "# END OMARCHY QUALCOMM DEVICE TREES" { m = 0; next } !m' "$c" >"$c.stub"
  printf '%s\n' "# BEGIN OMARCHY QUALCOMM DEVICE TREES" "[UKI]" \
    "DeviceTreeAuto=$OMARCHY_QUALCOMM_DTB_DIR/x1e80100-microsoft-romulus13.dtb $OMARCHY_QUALCOMM_DTB_DIR/x1e80100-microsoft-romulus15.dtb" \
    "# END OMARCHY QUALCOMM DEVICE TREES" >>"$c.stub"
  mv "$c.stub" "$c"
fi
exit "${STUB_RC:-0}"
STUB
  chmod +x "$f/writer"
}

# linux-omarchy 7.3.6-29 and its trees from linux-omarchy-dtbs, next to linux-sl7
add_omarchy() {
  local f=$tmp/f
  mkdir -p "$f/modules/7.3.6-29-omarchy" "$f/boot/linux-omarchy/qcom"
  echo linux-omarchy >"$f/modules/7.3.6-29-omarchy/pkgbase"
  echo om13 >"$f/boot/linux-omarchy/qcom/$r13"
  echo om15 >"$f/boot/linux-omarchy/qcom/$r15"
  vd55g0 7.3.6-29-omarchy D8D774DA3503A5F69364596
}

# vd55g0 <kver> <srcversion>: the kernel's vd55g0 module; the modinfo stub
# prints the file as its srcversion.
vd55g0() {
  local d=$tmp/f/modules/$1/kernel/drivers/media/i2c
  mkdir -p "$d"
  printf '%s\n' "$2" >"$d/vd55g0.ko.zst"
}
cat >"$tmp/modinfo" <<'STUB'
#!/bin/bash
[[ $1 == -F && $2 == srcversion && -f $3 ]] && cat "$3"
STUB
chmod +x "$tmp/modinfo"

run() { # mode args...
  local f=$tmp/f
  OMARCHY_SL7_MODULES_DIR=$f/modules OMARCHY_QUALCOMM_UKI_CONFIG=$f/etc/uki.conf \
    OMARCHY_SL7_BOOT_DTB_DIR=$f/boot/qcom OMARCHY_SL7_QUALCOMM_DTB_WRITER=${WRITER:-$tmp/f/writer} \
    OMARCHY_SL7_OMARCHY_DTB_DIR=$f/boot/linux-omarchy/qcom \
    OMARCHY_SL7_OMARCHY_UKI_CONFIG=$f/etc/sl7/uki-linux-omarchy.conf \
    OMARCHY_SL7_DT_OVERLAY=$f/overlay/romulus13-sl7.dtbo \
    OMARCHY_SL7_FDTOVERLAY=${FDTOVERLAY:-fdtoverlay} OMARCHY_SL7_FDTGET=${FDTGET:-fdtget} \
    OMARCHY_SL7_MODINFO=$tmp/modinfo OMARCHY_SL7_OVERLAID_DTB_DIR=${OVD:-$f/var/dtbs/linux-omarchy/qcom} \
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

# 10. linux-omarchy next to linux-sl7: uki.conf keeps linux-sl7's trees, and a
#     copy of it names linux-omarchy's for linux-omarchy's UKI.
oc=$f/etc/sl7/uki-linux-omarchy.conf
hdr="# Generated by omarchy-surface-sl7 (update-uki-dtbs) for linux-omarchy's UKI; do not edit."
setup
add_omarchy
STUB_WRITE=1 HOOK_CALLER=limine-mkinitcpio-install run --boot-hook
rc=$?
if ((rc == 0)) && [[ $(sed -n 1p "$f/writer.log") == "--install|$f/boot/qcom|$f/etc/uki.conf" &&
  $(sed -n 2p "$f/writer.log") == "--install|$f/boot/linux-omarchy/qcom|$oc."* ]]; then
  ok "trial: the writer runs on uki.conf, then on a copy with linux-omarchy's trees"
else bad "trial writer calls (rc $rc): $(cat "$f/writer.log" 2>/dev/null)"; fi
if grep -qx "DeviceTreeAuto=$f/boot/qcom/$r13 $f/boot/qcom/$r15" "$f/etc/uki.conf" &&
  ! grep -q linux-omarchy "$f/etc/uki.conf"; then
  ok "trial: uki.conf keeps linux-sl7's trees"
else bad "trial: uki.conf: $(cat "$f/etc/uki.conf")"; fi
if [[ -f $oc && $(sed -n 1p "$oc") == "$hdr" ]] && grep -q '^SecureBootSigningTool=x$' "$oc" &&
  grep -qx "DeviceTreeAuto=$f/boot/linux-omarchy/qcom/$r13 $f/boot/linux-omarchy/qcom/$r15" "$oc" &&
  ! grep -q "$f/boot/qcom/" "$oc" && [[ $(grep -c '^# BEGIN OMARCHY QUALCOMM DEVICE TREES$' "$oc") == 1 ]]; then
  ok "trial: the copy has our header, the rest of uki.conf, and only linux-omarchy's trees"
else bad "trial: copy: $(cat "$oc" 2>/dev/null)"; fi
if [[ -z $(find "$f/etc/sl7" -name 'uki-linux-omarchy.conf.*') ]]; then
  ok "trial: no temp file left behind"
else bad "trial: temp files left: $(ls "$f/etc/sl7")"; fi

# 11. idempotent: a second run keeps the copy and reports no change
cp "$oc" "$tmp/oc.before"
STUB_WRITE=1 run
rc=$?
if ((rc == 0)) && cmp -s "$oc" "$tmp/oc.before" && ! grep -q "linux-omarchy's UKI gets" "$tmp/out" &&
  [[ $(grep -c "^$hdr\$" "$oc") == 1 ]]; then
  ok "trial: a second run changes nothing"
else bad "trial second run (rc $rc): $(cat "$tmp/out")"; fi

# 12. linux-omarchy removed: the copy goes, uki.conf stays
rm -rf "$f/modules/7.3.6-29-omarchy"
STUB_WRITE=1 HOOK_CALLER=limine-mkinitcpio-install run --boot-hook
rc=$?
if ((rc == 0)) && [[ ! -e $oc ]] && grep -qx "DeviceTreeAuto=$f/boot/qcom/$r13 $f/boot/qcom/$r15" "$f/etc/uki.conf"; then
  ok "trial: without linux-omarchy the copy is removed"
else bad "trial removal (rc $rc): $(cat "$tmp/out")"; fi

# 13. a block that does not name linux-omarchy's romulus13 is not installed
setup
add_omarchy
run
rc1=$?
HOOK_CALLER=limine-mkinitcpio-install run --boot-hook
rc2=$?
if ((rc1 == 1 && rc2 == 0)) && [[ ! -e $oc ]] && [[ -z $(find "$f/etc" -name 'uki-linux-omarchy.conf*') ]] &&
  grep -q "does not list" "$tmp/out"; then
  ok "trial: a copy without linux-omarchy's romulus13 is refused (alpm exits 1, hook 0)"
else bad "trial refusal (rc $rc1/$rc2): $(cat "$tmp/out")"; fi

# 14. linux-omarchy without its trees: no copy, a warning
setup
add_omarchy
rm -f "$f/boot/linux-omarchy/qcom/$r13"
STUB_WRITE=1 run
rc=$?
if ((rc == 0)) && [[ ! -e $oc ]] && grep -q "is missing (linux-omarchy-dtbs?)" "$tmp/out" &&
  [[ $(wc -l <"$f/writer.log") == 1 ]]; then
  ok "trial: linux-omarchy without linux-omarchy-dtbs gets no copy and a warning"
else bad "trial without dtbs (rc $rc): $(cat "$tmp/out")"; fi

# 15. no linux-sl7: a copy of ours is removed, a file of someone else's is kept
setup
add_omarchy
rm -rf "$f/modules/7.2.14-sl7" "$f/modules/7.2.15-sl7"
mkdir -p "$f/etc/sl7"
printf '%s\n[UKI]\n' "$hdr" >"$oc"
HOOK_CALLER=limine-mkinitcpio-install run --boot-hook
rc=$?
if ((rc == 0)) && [[ ! -e $oc && ! -e $f/writer.log ]]; then
  ok "no linux-sl7: our copy is removed, the writer is not run"
else bad "no linux-sl7 with a copy (rc $rc)"; fi
printf '[UKI]\n# hand-written\n' >"$oc"
run
if [[ -f $oc ]]; then ok "no linux-sl7: a file without our header is kept"; else bad "removed a foreign file"; fi

# 16. fallback without Omarchy's writer: both blocks written by us
setup
add_omarchy
WRITER=$tmp/none run
rc=$?
if ((rc == 0)) && grep -qx "DeviceTreeAuto=$f/boot/linux-omarchy/qcom/$r13 $f/boot/linux-omarchy/qcom/$r15" "$oc" &&
  grep -qx "DeviceTreeAuto=$f/boot/qcom/$r13 $f/boot/qcom/$r15" "$f/etc/uki.conf" &&
  [[ $(grep -c '^\[UKI\]$' "$oc") == 1 ]]; then
  ok "fallback writer: uki.conf and the linux-omarchy copy each name their own trees"
else bad "fallback writer trial (rc $rc): $(cat "$oc" 2>/dev/null)"; fi

# 17. --print mentions the copy and writes nothing
setup
add_omarchy
run --print
if [[ ! -e $oc && ! -e $f/writer.log ]] && grep -q "write $oc" "$tmp/out"; then
  ok "--print: names the linux-omarchy copy, writes nothing"
else bad "--print trial: $(cat "$tmp/out")"; fi

# Overlay cases (omarchy-sl7-dtbs): real dtc, fdtoverlay and fdtget on a small
# fixture tree with the paths and labels the overlay and the checks use.
if ! command -v dtc >/dev/null 2>&1 || ! command -v fdtoverlay >/dev/null 2>&1 ||
  ! command -v fdtget >/dev/null 2>&1; then
  if [[ -n ${SL7_REQUIRE_DTC:-} ]]; then
    bad "overlay cases need dtc, fdtoverlay and fdtget (the dtc package)"
  else
    echo "skip overlay cases: dtc, fdtoverlay or fdtget not found"
  fi
else
  mkdir -p "$tmp/dt"
  cat >"$tmp/dt/base.dts" <<'DTS'
/dts-v1/;
/ {
	compatible = "microsoft,romulus13", "qcom,x1e80100";
	leds {
		ind: led-camera-indicator {
			label = "white:camera-indicator";
		};
	};
	soc@0 {
		cci@ac15000 {
			cci0_i2c0: i2c-bus@0 {
				#address-cells = <1>;
				#size-cells = <0>;
			};
		};
		cci@ac16000 {
			i2c-bus@1 {
				camera@36 {
					leds = <&ind>;
				};
			};
		};
	};
};
DTS
  # overlay <name> <compatible> [extra fragment]
  overlay() {
    cat >"$tmp/dt/$1.dtso" <<DTS
/dts-v1/;
/plugin/;
&{/} {
	omarchy-sl7,dtbs-version = "7.3-106.1";
};
&{/leds} {
	sl7_led: led-camera-indicator {
	};
};
&cci0_i2c0 {
	camera@10 {
		compatible = "$2";
		reg = <0x10>;
		leds = <&sl7_led>;
	};
};
${3:-}
DTS
    dtc -q -@ -I dts -O dtb -o "$tmp/dt/$1.dtbo" "$tmp/dt/$1.dtso"
  }
  dtc -q -@ -I dts -O dtb -o "$tmp/dt/base.dtb" "$tmp/dt/base.dts"
  overlay good st,vd55g0
  overlay wrongcompat st,vd55g1
  overlay unknownlabel st,vd55g0 '&no_such_label { x = <1>; };'
  ir=/soc@0/cci@ac15000/i2c-bus@0/camera@10
  ovd=$tmp/f/var/dtbs/linux-omarchy/qcom

  # use_overlay <name>: linux-omarchy-dtbs' romulus13 is the fixture tree, and
  # omarchy-sl7-dtbs' overlay is <name>.
  use_overlay() {
    cp "$tmp/dt/base.dtb" "$tmp/f/boot/linux-omarchy/qcom/$r13"
    mkdir -p "$tmp/f/overlay"
    cp "$tmp/dt/$1.dtbo" "$tmp/f/overlay/romulus13-sl7.dtbo"
  }

  # fdtoverlay before dtc 1.7.1 gives a node the overlay labels the overlay's
  # phandle (update-uki-dtbs refuses the result, case 22b): the merge cases
  # need a newer one.
  fdtoverlay -i "$tmp/dt/base.dtb" -o "$tmp/dt/probe.dtb" "$tmp/dt/good.dtbo"
  if [[ $(fdtget -t x "$tmp/dt/probe.dtb" /leds/led-camera-indicator phandle) != \
    "$(fdtget -t x "$tmp/dt/probe.dtb" /soc@0/cci@ac16000/i2c-bus@1/camera@36 leds)" ]]; then
    if [[ -n ${SL7_REQUIRE_DTC:-} ]]; then
      bad "overlay cases need fdtoverlay from dtc 1.7.1 or later ($(dtc --version 2>&1 | head -n 1))"
    else
      echo "skip overlay cases: fdtoverlay renumbers labelled nodes ($(dtc --version 2>&1 | head -n 1))"
    fi
  else
    # 18. trial with the overlay: the copy names the overlaid trees, the
    #     overlaid romulus13 has the IR sensor with the shared LED, romulus15 is
    #     Omarchy's, uki.conf keeps linux-sl7's.
    setup
    add_omarchy
    use_overlay good
    STUB_WRITE=1 HOOK_CALLER=limine-mkinitcpio-install run --boot-hook
    rc=$?
    if ((rc == 0)) && [[ $(sed -n 2p "$f/writer.log") == "--install|$ovd|$oc."* ]] &&
      grep -qx "DeviceTreeAuto=$ovd/$r13 $ovd/$r15" "$oc" &&
      grep -qx "DeviceTreeAuto=$f/boot/qcom/$r13 $f/boot/qcom/$r15" "$f/etc/uki.conf"; then
      ok "overlay: the linux-omarchy copy names the overlaid trees, uki.conf linux-sl7's"
    else bad "overlay trial (rc $rc): $(cat "$tmp/out") $(cat "$f/writer.log" 2>/dev/null)"; fi
    if [[ $(fdtget -t s "$ovd/$r13" "$ir" compatible 2>/dev/null) == st,vd55g0 &&
      $(fdtget -t x "$ovd/$r13" "$ir" leds) == "$(fdtget -t x "$ovd/$r13" /leds/led-camera-indicator phandle)" &&
      $(fdtget -t x "$ovd/$r13" /soc@0/cci@ac16000/i2c-bus@1/camera@36 leds) == "$(fdtget -t x "$ovd/$r13" /leds/led-camera-indicator phandle)" &&
      $(<"$ovd/$r15") == om15 ]] && cmp -s "$tmp/dt/base.dtb" "$f/boot/linux-omarchy/qcom/$r13"; then
      ok "overlay: romulus13 merged (IR sensor, one shared LED), romulus15 copied, the stock tree untouched"
    else bad "overlay: merged trees"; fi

    # 19. a second run changes nothing and says nothing about the trees
    cp "$oc" "$tmp/oc.before"
    STUB_WRITE=1 HOOK_CALLER=limine-mkinitcpio-install run --boot-hook
    rc=$?
    if ((rc == 0)) && cmp -s "$oc" "$tmp/oc.before" && ! grep -q 'overlay' "$tmp/out"; then
      ok "overlay: a second run is quiet"
    else bad "overlay second run (rc $rc): $(cat "$tmp/out")"; fi

    # 20. the overlay package removed: the overlaid trees go, the copy names
    #     linux-omarchy-dtbs' trees again
    rm -f "$f/overlay/romulus13-sl7.dtbo"
    STUB_WRITE=1 HOOK_CALLER=limine-mkinitcpio-install run --boot-hook
    rc=$?
    if ((rc == 0)) && [[ ! -e $ovd ]] &&
      grep -qx "DeviceTreeAuto=$f/boot/linux-omarchy/qcom/$r13 $f/boot/linux-omarchy/qcom/$r15" "$oc"; then
      ok "overlay: without omarchy-sl7-dtbs the overlaid trees are removed and the stock ones used"
    else bad "overlay removal (rc $rc): $(cat "$tmp/out")"; fi

    # 21. an overlay that does not apply, or a merged tree that does not check
    #     out, is not used: the stock trees, a message, no overlaid directory
    for case in unknownlabel wrongcompat; do
      setup
      add_omarchy
      use_overlay good
      STUB_WRITE=1 run
      use_overlay "$case"
      STUB_WRITE=1 HOOK_CALLER=limine-mkinitcpio-install run --boot-hook
      rc=$?
      if ((rc == 0)) && [[ ! -e $ovd ]] &&
        grep -qx "DeviceTreeAuto=$f/boot/linux-omarchy/qcom/$r13 $f/boot/linux-omarchy/qcom/$r15" "$oc" &&
        grep -q "keeps Omarchy's stock trees" "$tmp/out"; then
        ok "overlay: $case is refused, linux-omarchy keeps the stock trees"
      else bad "overlay $case (rc $rc): $(cat "$tmp/out")"; fi
    done

    # 22. no fdtoverlay: the stock trees, a message
    setup
    add_omarchy
    use_overlay good
    FDTOVERLAY=$tmp/no-such-fdtoverlay STUB_WRITE=1 run
    rc=$?
    if ((rc == 0)) && [[ ! -e $ovd ]] && grep -q "fdtoverlay or fdtget not found" "$tmp/out" &&
      grep -qx "DeviceTreeAuto=$f/boot/linux-omarchy/qcom/$r13 $f/boot/linux-omarchy/qcom/$r15" "$oc"; then
      ok "overlay: without fdtoverlay linux-omarchy keeps the stock trees"
    else bad "overlay without fdtoverlay (rc $rc): $(cat "$tmp/out")"; fi

    # 22b. an fdtoverlay that renumbers the indicator (dtc before 1.7.1): the
    #      front camera would point at nothing, so the stock trees are used
    if command -v fdtput >/dev/null 2>&1; then
      setup
      add_omarchy
      use_overlay good
      cat >"$tmp/old-fdtoverlay" <<'STUB'
#!/bin/bash
fdtoverlay "$@" || exit
while (($#)); do [[ $1 == -o ]] && out=$2; shift; done
fdtput -t x "$out" /leds/led-camera-indicator phandle 7777
fdtput -t x "$out" /soc@0/cci@ac15000/i2c-bus@0/camera@10 leds 7777
STUB
      chmod +x "$tmp/old-fdtoverlay"
      FDTOVERLAY=$tmp/old-fdtoverlay STUB_WRITE=1 run
      rc=$?
      if ((rc == 0)) && [[ ! -e $ovd ]] && grep -q "keeps Omarchy's stock trees" "$tmp/out"; then
        ok "overlay: a renumbered camera indicator is refused, linux-omarchy keeps the stock trees"
      else bad "overlay renumbered indicator (rc $rc): $(cat "$tmp/out")"; fi
    fi

    # 22c. linux-omarchy's vd55g0 is not a reviewed source (no strobe
    #      limits): the overlay, which wires the emitter to the strobe, is not
    #      applied; the same with a second linux-omarchy that has no vd55g0
    om_stock="DeviceTreeAuto=$f/boot/linux-omarchy/qcom/$r13 $f/boot/linux-omarchy/qcom/$r15"
    setup
    add_omarchy
    use_overlay good
    vd55g0 7.3.6-29-omarchy D2D26B6FD3F6128A7A97734
    STUB_WRITE=1 HOOK_CALLER=limine-mkinitcpio-install run --boot-hook
    rc=$?
    if ((rc == 0)) && [[ ! -e $ovd ]] && grep -qx "$om_stock" "$oc" &&
      grep -q "srcversion D2D26B6FD3F6128A7A97734) is not a source whose IR strobe limits were reviewed" "$tmp/out"; then
      ok "overlay: an unreviewed vd55g0 gets the stock trees"
    else bad "overlay unreviewed vd55g0 (rc $rc): $(cat "$tmp/out")"; fi
    run --print
    if grep -q "not applying .*not a source whose IR strobe limits were reviewed" "$tmp/out" &&
      ! grep -q "^apply " "$tmp/out"; then
      ok "--print: an unreviewed vd55g0 is named, no overlay"
    else bad "--print unreviewed vd55g0: $(cat "$tmp/out")"; fi
    setup
    add_omarchy
    use_overlay good
    mkdir -p "$f/modules/7.3.7-1-omarchy"
    echo linux-omarchy >"$f/modules/7.3.7-1-omarchy/pkgbase"
    STUB_WRITE=1 run
    rc=$?
    if ((rc == 0)) && [[ ! -e $ovd ]] && grep -qx "$om_stock" "$oc" &&
      grep -q "linux-omarchy 7.3.7-1-omarchy has no vd55g0 module" "$tmp/out"; then
      ok "overlay: one linux-omarchy without vd55g0 keeps every linux-omarchy UKI on the stock trees"
    else bad "overlay second kernel without vd55g0 (rc $rc): $(cat "$tmp/out")"; fi
    # ... and after the cut-over uki.conf is left to Omarchy's writer
    rm -rf "$f/modules/7.2.14-sl7" "$f/modules/7.2.15-sl7"
    rm -f "$f/writer.log"
    STUB_WRITE=1 run
    rc=$?
    if ((rc == 0)) && [[ ! -e $ovd && ! -e $f/writer.log ]]; then
      ok "cut-over: an unreviewed vd55g0 leaves uki.conf to Omarchy"
    else bad "cut-over unreviewed vd55g0 (rc $rc): $(cat "$tmp/out")"; fi

    # 22d. no temporary directory: the stock trees, nothing written to /
    setup
    add_omarchy
    use_overlay good
    TMPDIR=$tmp/no-such-dir STUB_WRITE=1 run
    rc=$?
    if ((rc == 0)) && [[ ! -e $ovd ]] && grep -qx "$om_stock" "$oc" &&
      grep -q "no temporary directory for the overlay" "$tmp/out"; then
      ok "overlay: a failed mktemp gets the stock trees"
    else bad "overlay mktemp failure (rc $rc): $(cat "$tmp/out")"; fi

    # 22e. the overlaid directory cannot be made (a file is in the way): the
    #      stock trees
    setup
    add_omarchy
    use_overlay good
    mkdir -p "$f/var/dtbs/linux-omarchy"
    echo not-a-dir >"$ovd"
    STUB_WRITE=1 HOOK_CALLER=limine-mkinitcpio-install run --boot-hook
    rc=$?
    if ((rc == 0)) && [[ -f $ovd ]] && grep -qx "$om_stock" "$oc" &&
      grep -q "could not write the overlaid trees" "$tmp/out"; then
      ok "overlay: an overlaid directory that cannot be made gets the stock trees"
    else bad "overlay mkdir failure (rc $rc): $(cat "$tmp/out")"; fi

    # 22f. what lands in the overlaid directory is not what was checked (here
    #      a directory where romulus13 goes, which install writes into): the
    #      stock trees, and the partial result is removed
    setup
    add_omarchy
    use_overlay good
    mkdir -p "$ovd/$r13"
    STUB_WRITE=1 run
    rc=$?
    if ((rc == 0)) && [[ ! -e $ovd/$r13 && ! -e $ovd/$r15 ]] && grep -qx "$om_stock" "$oc" &&
      grep -q "could not write the overlaid trees" "$tmp/out"; then
      ok "overlay: a written tree that differs from the checked one gets the stock trees"
    else bad "overlay partial write (rc $rc): $(cat "$tmp/out")"; fi

    # 23. after the cut-over (no linux-sl7): uki.conf names the overlaid trees,
    #     no copy is written
    setup
    add_omarchy
    use_overlay good
    rm -rf "$f/modules/7.2.14-sl7" "$f/modules/7.2.15-sl7"
    STUB_WRITE=1 HOOK_CALLER=limine-mkinitcpio-install run --boot-hook
    rc=$?
    if ((rc == 0)) && [[ $(<"$f/writer.log") == "--install|$ovd|$f/etc/uki.conf" && ! -e $oc ]] &&
      grep -qx "DeviceTreeAuto=$ovd/$r13 $ovd/$r15" "$f/etc/uki.conf" &&
      [[ $(fdtget -t s "$ovd/$r13" "$ir" compatible 2>/dev/null) == st,vd55g0 ]]; then
      ok "cut-over: uki.conf names the overlaid trees"
    else bad "cut-over with overlay (rc $rc): $(cat "$tmp/out") $(cat "$f/writer.log" 2>/dev/null)"; fi

    # 24. after the cut-over, the overlay removed: the overlaid trees go and the
    #     writer is not run (Omarchy's own, before us, named its stock trees)
    rm -f "$f/writer.log" "$f/overlay/romulus13-sl7.dtbo"
    STUB_WRITE=1 HOOK_CALLER=limine-mkinitcpio-install run --boot-hook
    rc=$?
    if ((rc == 0)) && [[ ! -e $ovd && ! -e $f/writer.log ]]; then
      ok "cut-over: without omarchy-sl7-dtbs nothing is written and the overlaid trees go"
    else bad "cut-over overlay removal (rc $rc): $(cat "$tmp/out")"; fi

    # 25. after the cut-over, an overlay that does not apply: uki.conf is left
    #     to Omarchy's writer
    setup
    add_omarchy
    use_overlay unknownlabel
    rm -rf "$f/modules/7.2.14-sl7" "$f/modules/7.2.15-sl7"
    STUB_WRITE=1 run
    rc=$?
    if ((rc == 0)) && [[ ! -e $ovd && ! -e $f/writer.log ]] && grep -q "keeps Omarchy's stock trees" "$tmp/out"; then
      ok "cut-over: an overlay that does not apply leaves uki.conf to Omarchy"
    else bad "cut-over bad overlay (rc $rc): $(cat "$tmp/out")"; fi

    # 26. --print names the overlay steps and writes nothing
    setup
    add_omarchy
    use_overlay good
    run --print
    if [[ ! -e $ovd && ! -e $oc && ! -e $f/writer.log ]] && grep -q "apply $f/overlay/romulus13-sl7.dtbo" "$tmp/out" &&
      grep -q "block for $ovd" "$tmp/out"; then
      ok "--print: names the overlay, writes nothing"
    else bad "--print overlay: $(cat "$tmp/out")"; fi
    rm -rf "$f/modules/7.2.14-sl7" "$f/modules/7.2.15-sl7"
    run --print
    if [[ ! -e $ovd && ! -e $f/writer.log ]] && grep -q "write the device tree block in $f/etc/uki.conf for $ovd" "$tmp/out"; then
      ok "--print after the cut-over: names the overlay, writes nothing"
    else bad "--print cut-over overlay: $(cat "$tmp/out")"; fi
  fi
fi

if ((failures)); then
  echo "$failures case(s) failed" >&2
  exit 1
fi
echo "update-uki-dtbs: all cases passed"
