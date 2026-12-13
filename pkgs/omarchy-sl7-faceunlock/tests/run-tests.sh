#!/bin/bash
# Fixture tests for omarchy-sl7-faceunlock. No real PAM, no sudo, no camera.
# Usage: tests/run-tests.sh   (set SL7_TEST_NATE_REPO to a local clone of
# nate8199/omarchy-plugin-howdy-face at e5e5402 to run the lock-plugin tests
# offline; otherwise it is cloned from GitHub, or the tests are skipped).
# SL7_REQUIRE_LOCK_TESTS=1 (set in CI) turns a skipped lock block into a failure.

ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
LIB=$ROOT/lib
APP=$ROOT/omarchy-sl7-faceunlock
pass=0
fail=0
skip=0

ok_() { pass=$((pass + 1)); printf 'PASS %s\n' "$1"; }
bad_() { fail=$((fail + 1)); printf 'FAIL %s\n' "$1"; }
check() { # name, command...
  local name=$1
  shift
  if "$@" >/dev/null 2>&1; then ok_ "$name"; else bad_ "$name"; fi
}
check_not() {
  local name=$1
  shift
  if "$@" >/dev/null 2>&1; then bad_ "$name"; else ok_ "$name"; fi
}

T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT

# --- fixtures -------------------------------------------------------------------
fresh_env() {
  rm -rf "$T/env"
  mkdir -p "$T/env/pam" "$T/env/vendor" "$T/env/state"
  cat >"$T/env/pam/sudo" <<'PAM'
#%PAM-1.0
auth		include		system-auth
account		include		system-auth
session		include		system-auth
session		optional	pam_systemd.so class=none
PAM
  cat >"$T/env/vendor/polkit-1" <<'PAM'
#%PAM-1.0
auth		include		system-auth
account		include		system-auth
password	include		system-auth
session		include		system-auth
PAM
  : >"$T/env/pam_howdy.so"
  : >"$T/env/pam_faillock.so"
  printf '[core]\ndisabled = false\nabort_if_ssh = true\n[video]\ndevice_path =\ndark_threshold = 75.0\ntimeout = 4\n' >"$T/env/config.ini"
  cp "$T/env/pam/sudo" "$T/env/sudo.orig"
  export SL7_PAM_DIR=$T/env/pam SL7_VENDOR_PAM_DIR=$T/env/vendor SL7_STATE_DIR=$T/env/state
  export SL7_PAM_MODULE=$T/env/pam_howdy.so SL7_FAILLOCK_MODULE=$T/env/pam_faillock.so SL7_LID_GATE=$LIB/lid-closed
  export SL7_ASSUME_ROOT=1 SL7_NO_SYSTEMCTL=1 SL7_DROPIN_DIR=$T/env/dropin SL7_DROPIN_VENDOR=$T/env/none
  export SL7_HOWDY_BIN=$ROOT/tests/fake-howdy FAKE_HOWDY_DIR=$T/env/howdy SL7_HOWDY_CONFIG=$T/env/config.ini
  export SL7_USER=tester SL7_MENU_FILE=$T/env/menu.jsonc XDG_STATE_HOME=$T/env/xdg SL7_BRIDGE_UNIT=none.service
  export SL7_CAMERA=$T/env/camera SL7_PLUGIN_DIR=$T/env/plugins SL7_BRIDGE_BUSY_FILE=$T/env/no-ebusy SL7_BRIDGE_FOREIGN_FILE=$T/env/no-foreign
}
H=$LIB/root-helper

# --- static ---------------------------------------------------------------------
check "no trailing whitespace" bash -c "! grep -rIn '[[:space:]]\$' '$ROOT' --exclude-dir=.git"
if command -v shellcheck >/dev/null; then
  check "shellcheck -S warning" shellcheck -S warning -x "$APP" "$LIB"/*.sh "$H" "$LIB/lid-closed" "$ROOT/omarchy-sl7-lock-settings" "$ROOT/tests/run-tests.sh" "$ROOT/tests/fake-howdy"
fi

# --- lid gate -------------------------------------------------------------------
check "lid gate: closed" env SL7_LID_STATE=closed "$LIB/lid-closed"
check_not "lid gate: open" env SL7_LID_STATE=open "$LIB/lid-closed"

# --- camera guard (same gate) -----------------------------------------------------
# Stand-in busctl: sleeps 10 s ("exec" so timeout kills the sleep itself), or says
# the lid is open. SL7_LID_STATE is unset here, so the real lookup path runs.
G=$T/gate
mkdir -p "$G/sys-ok/class/video4linux/v4l-subdev0" "$G/sys-other/class/video4linux/v4l-subdev0" "$G/sys-none"
echo "vd55g1 2-0010" >"$G/sys-ok/class/video4linux/v4l-subdev0/name"
echo "ov01a10 1-0036" >"$G/sys-other/class/video4linux/v4l-subdev0/name"
printf '#!/bin/bash\nexec sleep 10\n' >"$G/busctl-sleep"
printf '#!/bin/bash\necho "b false"\n' >"$G/busctl-open"
chmod +x "$G/busctl-sleep" "$G/busctl-open"
touch "$G/camera"
printf '[video]\n; device_path = /nope\ndevice_path = %s/cfg-camera\n' "$G" >"$G/config-cfg.ini"
printf '[video]\ndevice_path=%s/camera\n' "$G" >"$G/config-ok.ini"
gate() { # sysfs-root busctl [VAR=value...]
  local sys=$1 bus=$2
  shift 2
  env -u SL7_LID_STATE SL7_CAMERA="$G/missing" SL7_HOWDY_CONFIG="$G/none.ini" \
    SL7_SYSFS_ROOT="$sys" SL7_BUSCTL="$bus" "$@" "$LIB/lid-closed"
}
check "camera guard: device missing skips face" gate "$G/sys-ok" "$G/busctl-open"
check "camera guard: configured device_path missing skips face" gate "$G/sys-ok" "$G/busctl-open" SL7_HOWDY_CONFIG="$G/config-cfg.ini" SL7_CAMERA="$G/camera"
check "camera guard: no vd55g subdev skips face" gate "$G/sys-other" "$G/busctl-open" SL7_CAMERA="$G/camera"
check "camera guard: no subdev at all skips face" gate "$G/sys-none" "$G/busctl-open" SL7_CAMERA="$G/camera"
check_not "camera guard: device and vd55g present, lid open, face allowed" gate "$G/sys-ok" "$G/busctl-open" SL7_CAMERA="$G/camera"
check_not "camera guard: configured device_path present, face allowed" gate "$G/sys-ok" "$G/busctl-open" SL7_HOWDY_CONFIG="$G/config-ok.ini" SL7_CAMERA="$G/missing"
t0=$EPOCHREALTIME
gate "$G/sys-ok" "$G/busctl-sleep" >/dev/null 2>&1
rc=$?
t1=$EPOCHREALTIME
if ((rc == 0 && (${t1/./} - ${t0/./}) < 1000000)); then
  ok_ "camera guard: missing device returns in under 1 s past a busctl that sleeps 10 s"
else
  bad_ "camera guard: missing device returns in under 1 s past a busctl that sleeps 10 s (rc=$rc)"
fi
t0=$EPOCHREALTIME
gate "$G/sys-ok" "$G/busctl-sleep" SL7_CAMERA="$G/camera" SL7_BUSCTL_TIMEOUT=0.3 >/dev/null 2>&1
rc=$?
t1=$EPOCHREALTIME
if ((rc == 1 && (${t1/./} - ${t0/./}) < 5000000)); then
  ok_ "camera guard: a hung busctl is cut off and face is allowed (today's behaviour)"
else
  bad_ "camera guard: a hung busctl is cut off and face is allowed (rc=$rc)"
fi

# --- PAM: sudo ------------------------------------------------------------------
fresh_env
check "sudo enable" "$H" pam-enable sudo
check "sudo block above include system-auth" bash -c "awk '/sl7-faceunlock BEGIN/{b=NR} /include.*system-auth/{if(!a)a=NR} END{exit !(b && b<a)}' '$SL7_PAM_DIR/sudo'"
check "sudo uses workaround=native" grep -q 'pam_howdy.so workaround=native' "$SL7_PAM_DIR/sudo"
check "sudo lid gate before howdy" bash -c "awk '/lid-closed/{g=NR} /pam_howdy/{h=NR} END{exit !(g && g<h)}' '$SL7_PAM_DIR/sudo'"
check "sudo has faillock preauth, authfail and authsucc" bash -c "grep -q 'pam_faillock.so preauth' '$SL7_PAM_DIR/sudo' && grep -q 'pam_faillock.so authfail' '$SL7_PAM_DIR/sudo' && grep -q 'pam_faillock.so authsucc' '$SL7_PAM_DIR/sudo'"
check "sudo faillock order: gate, preauth, howdy, authfail, authsucc" bash -c "awk '/lid-closed/{g=NR} /faillock.so preauth/{p=NR} /pam_howdy/{h=NR} /faillock.so authfail/{f=NR} /faillock.so authsucc/{s=NR} END{exit !(g<p && p<h && h<f && f<s)}' '$SL7_PAM_DIR/sudo'"
check "sudo gate skips the whole block (success=4)" grep -q 'success=4 default=ignore] pam_exec.so quiet' "$SL7_PAM_DIR/sudo"
check "sudo password fallback: authfail does not die" bash -c "! grep -q 'default=die\] pam_faillock.so authfail' '$SL7_PAM_DIR/sudo'"
check "sudo no uinput or sufficient howdy line" bash -c "! grep -q 'sufficient pam_howdy' '$SL7_PAM_DIR/sudo'"
cp "$SL7_PAM_DIR/sudo" "$T/sudo.once"
check "sudo enable idempotent" "$H" pam-enable sudo
check "sudo second enable changes nothing" cmp "$T/sudo.once" "$SL7_PAM_DIR/sudo"
check "timestamped backup exists" bash -c "ls '$SL7_STATE_DIR'/backups/sudo.*.bak"
check "sudo disable" "$H" pam-disable sudo
check "sudo restored byte for byte" cmp "$SL7_PAM_DIR/sudo" "$T/env/sudo.orig"
check "sudo disable idempotent" "$H" pam-disable sudo

# --- PAM: Omarchy fingerprint already present -------------------------------------
fresh_env
sed -i '1a auth      [success=1 default=ignore] pam_exec.so quiet /usr/bin/omarchy-hw-laptop-closed\nauth      sufficient pam_fprintd.so' "$SL7_PAM_DIR/sudo"
cp "$SL7_PAM_DIR/sudo" "$T/sudo.fp"
check "sudo enable beside fingerprint" "$H" pam-enable sudo
check "fingerprint lines untouched" bash -c "grep -c 'pam_fprintd.so' '$SL7_PAM_DIR/sudo' | grep -qx 1"
check "sudo disable beside fingerprint" "$H" pam-disable sudo
check "fingerprint config restored exactly" cmp "$SL7_PAM_DIR/sudo" "$T/sudo.fp"

# --- PAM: foreign howdy line, missing module, no auth line -------------------------
fresh_env
sed -i '1a auth sufficient pam_howdy.so' "$SL7_PAM_DIR/sudo"
check_not "foreign pam_howdy line refused" "$H" pam-enable sudo
fresh_env
check_not "missing module refused" env SL7_PAM_MODULE=$T/env/nonexistent "$H" pam-enable sudo
check_not "missing faillock module refused" env SL7_FAILLOCK_MODULE=$T/env/nonexistent "$H" pam-enable sudo
printf '#%%PAM-1.0\naccount include system-auth\n' >"$SL7_PAM_DIR/sudo"
check_not "stack without auth line refused" "$H" pam-enable sudo
check "refusal leaves file alone" bash -c "! grep -q sl7-faceunlock '$SL7_PAM_DIR/sudo'"
fresh_env
printf '%s\n' '# sl7-faceunlock BEGIN (x)' >>"$SL7_PAM_DIR/sudo"
check_not "unbalanced markers refused" "$H" pam-enable sudo

# --- PAM: polkit and lock -------------------------------------------------------------
fresh_env
check "polkit enable (copies vendor file)" "$H" pam-enable polkit
check "polkit has no workaround" bash -c "grep -q 'pam_howdy.so\$' '$SL7_PAM_DIR/polkit-1'"
check "polkit sandbox drop-in written" test -f "$SL7_DROPIN_DIR/10-sl7-faceunlock.conf"
check "lock enable" "$H" pam-enable lock
check "lock service ends in faillock authsucc, deny, account" bash -c "grep -A2 'faillock.so authsucc' '$SL7_PAM_DIR/omarchy-lock-face' | grep -q 'pam_deny.so' && grep -q '^account' '$SL7_PAM_DIR/omarchy-lock-face'"
check "lock has faillock preauth before howdy" bash -c "awk '/faillock.so preauth/{p=NR} /pam_howdy/{h=NR} END{exit !(p && p<h)}' '$SL7_PAM_DIR/omarchy-lock-face'"
check "polkit has faillock lines" bash -c "grep -q 'faillock.so preauth' '$SL7_PAM_DIR/polkit-1' && grep -q 'faillock.so authsucc' '$SL7_PAM_DIR/polkit-1'"
check "polkit drop-in has no uinput" bash -c "! grep -q uinput '$SL7_DROPIN_DIR/10-sl7-faceunlock.conf'"
check "state reports enabled" bash -c "'$H' pam-state | grep -qx 'lock=enabled'"
check "disable all" "$H" pam-disable all
check "polkit file we created is gone" test ! -e "$SL7_PAM_DIR/polkit-1"
check "lock file we created is gone" test ! -e "$SL7_PAM_DIR/omarchy-lock-face"
check "drop-in removed" test ! -e "$SL7_DROPIN_DIR/10-sl7-faceunlock.conf"

# vendor drop-in from howdy-next is used instead of writing our own
fresh_env
: >"$T/env/vendor-dropin"
check "polkit with vendor drop-in" env SL7_DROPIN_VENDOR=$T/env/vendor-dropin "$H" pam-enable polkit
check "no duplicate drop-in" test ! -e "$SL7_DROPIN_DIR/10-sl7-faceunlock.conf"

# existing polkit-1 (from Omarchy fingerprint setup) is edited in place and kept
fresh_env
cp "$T/env/vendor/polkit-1" "$SL7_PAM_DIR/polkit-1"
sed -i '1i auth      sufficient pam_fprintd.so' "$SL7_PAM_DIR/polkit-1"
cp "$SL7_PAM_DIR/polkit-1" "$T/polkit.fp"
"$H" pam-enable polkit >/dev/null
"$H" pam-disable polkit >/dev/null
check "existing polkit-1 restored exactly" cmp "$SL7_PAM_DIR/polkit-1" "$T/polkit.fp"

# --- PAM: rollback ----------------------------------------------------------------------
fresh_env
rb=$(
  # shellcheck source=../lib/common.sh
  source "$LIB/common.sh"
  # shellcheck source=../lib/pam.sh
  source "$LIB/pam.sh"
  n=0
  real_validate=$(declare -f pam_validate)
  eval "${real_validate/pam_validate/real_pam_validate}"
  pam_validate() { n=$((n + 1)); [[ $n -ge 2 ]] && return 1; real_pam_validate "$@"; }
  pam_enable sudo >/dev/null 2>&1
  echo "rc=$?"
)
check "post-write validation failure reports error" bash -c "[[ '$rb' == rc=1 ]]"
check "post-write validation failure rolled back" cmp "$SL7_PAM_DIR/sudo" "$T/env/sudo.orig"
fresh_env
rb=$(
  # shellcheck source=../lib/common.sh
  source "$LIB/common.sh"
  # shellcheck source=../lib/pam.sh
  source "$LIB/pam.sh"
  pam_install() { return 1; }
  pam_enable lock >/dev/null 2>&1
  echo "rc=$?"
)
check "failed install of new file leaves nothing" bash -c "[[ '$rb' == rc=1 && ! -e '$SL7_PAM_DIR/omarchy-lock-face' ]]"

# --- PAM: dry run -------------------------------------------------------------------------
fresh_env
check "dry-run enable" "$H" --dry-run pam-enable sudo
check "dry-run changed nothing" cmp "$SL7_PAM_DIR/sudo" "$T/env/sudo.orig"
check "dry-run wrote no state" bash -c "[[ -z \$(ls '$SL7_STATE_DIR') ]]"

# --- helper argument validation -------------------------------------------------------------
fresh_env
check_not "helper rejects root as user" "$H" faces-add root "x"
check_not "helper rejects label with slash" "$H" faces-add tester "a/b"
check_not "helper rejects 25-char label" "$H" faces-add tester "aaaaaaaaaaaaaaaaaaaaaaaaa"
check_not "helper rejects non-numeric id" "$H" faces-remove tester "1;rm"
check_not "helper rejects odd device" "$H" configure /tmp/evil 90 4
check_not "helper rejects timeout over 4 s" "$H" configure /dev/v4l/by-id/sl7-ir-camera 90 6
check_not "helper rejects unknown stack" "$H" pam-enable login

# --- faces and snapshot ---------------------------------------------------------------------
fresh_env
check "faces add" "$H" faces-add tester "No glasses"
check "faces add custom label with comma" "$H" faces-add tester 'Sun, "shade"'
json=$("$H" faces-json tester)
check "faces json has two entries" bash -c "[[ \$(jq length <<<'$json') == 2 ]]"
check "faces json keeps quoted label" bash -c "jq -e '.[1].label == \"Sun, \\\"shade\\\"\"' <<<'$json'"
check "snapshot written" test -s "$SL7_STATE_DIR/state-tester.json"
check "enrolled marker written" test -s "$SL7_STATE_DIR/enrolled-tester"
check "faces remove" "$H" faces-remove tester 1
check "faces clear" "$H" faces-clear tester
check "enrolled marker removed at zero" test ! -e "$SL7_STATE_DIR/enrolled-tester"
check "configure applies keys" "$H" configure /dev/v4l/by-id/sl7-ir-camera 90 4
check "configure set abort_if_ssh" grep -q 'abort_if_ssh=true' "$FAKE_HOWDY_DIR/config.set"
check "configure set timeout 4" grep -q 'timeout=4' "$FAKE_HOWDY_DIR/config.set"
"$H" off >/dev/null 2>&1
check "off runs howdy disable 1" grep -qx 1 "$FAKE_HOWDY_DIR/disabled"

# --- CLI end to end ---------------------------------------------------------------------------
fresh_env
mkdir -p "$SL7_STATE_DIR"
check_not "cli: auth enable sudo refused without --accept-risk" "$APP" auth enable sudo
check "cli: refused enable changed nothing" cmp "$SL7_PAM_DIR/sudo" "$T/env/sudo.orig"
check "cli: warning text printed" bash -c "'$APP' auth enable sudo 2>&1 | grep -q 'impersonate your face'"
check "cli: auth enable sudo" "$APP" auth enable sudo --accept-risk
check "cli: status warns about sudo" bash -c "'$APP' status 2>&1 | grep -q 'impersonate your face' && '$APP' status | grep -q 'auth disable sudo'"
check "cli: howdy enabled after enable" bash -c "[[ ! -e '$FAKE_HOWDY_DIR/disabled' ]] || grep -qx 0 '$FAKE_HOWDY_DIR/disabled'"
check "cli: auth status json" bash -c "'$APP' auth status --json | jq -e '.sudo == \"enabled\"'"
check "cli: faces add" "$APP" faces add Glasses
check "cli: faces list json" bash -c "'$APP' faces list --json | jq -e '.[0].label == \"Glasses\"'"
check "cli: faces list cached" bash -c "'$APP' faces list --json --cached | jq -e 'length == 1'"
check "cli: status json" bash -c "'$APP' status --json | jq -e '.emitter == \"unavailable\" and .faces[0].label == \"Glasses\" and .stacks.sudo == \"enabled\"'"
check "cli: status text mentions emitter" bash -c "'$APP' status | grep -q 'not yet available'"
printf '# comment\nIR_EMITTER=off\n' >"$T/env/bridge-off.conf"
printf 'IR_EMITTER=on\n' >"$T/env/bridge-on.conf"
emitter_with() ( # conf file: the state with an active bridge
  # shellcheck source=../lib/common.sh
  source "$LIB/common.sh"
  # shellcheck source=../lib/howdy.sh
  source "$LIB/howdy.sh"
  bridge_state() { printf active; }
  SL7_BRIDGE_CONF=$1 emitter_state
)
em_none=$(emitter_with "$T/env/none.conf")
em_on=$(emitter_with "$T/env/bridge-on.conf")
em_off=$(emitter_with "$T/env/bridge-off.conf")
check "emitter: on when no conf is readable" bash -c "[[ '$em_none' == on ]]"
check "emitter: on from the conf" bash -c "[[ '$em_on' == on ]]"
check "emitter: off from the conf" bash -c "[[ '$em_off' == off ]]"
check "cli: status json, bridge not stuck without the flag file" bash -c "'$APP' status --json | jq -e '.bridge_busy == false'"
printf 'since=1\nholders=1\npid 5 (wireplumber) uid 1000 holds /dev/video3 (IR video node)\n' >"$T/env/ebusy"
check "cli: status json, bridge stuck with the flag file" bash -c "SL7_BRIDGE_BUSY_FILE='$T/env/ebusy' '$APP' status --json | jq -e '.bridge_busy == true'"
check "cli: status text gives the fix and the holder when stuck" bash -c "SL7_BRIDGE_BUSY_FILE='$T/env/ebusy' '$APP' status | grep -q 'systemctl --user restart pipewire wireplumber' && SL7_BRIDGE_BUSY_FILE='$T/env/ebusy' '$APP' status | grep -q 'holder: pid 5 (wireplumber)'"
check "cli: --off" "$APP" --off
check "cli: --off removed the lines" bash -c "! grep -rq sl7-faceunlock '$SL7_PAM_DIR'"
check "cli: sudo restored" cmp "$SL7_PAM_DIR/sudo" "$T/env/sudo.orig"
printf 'since=1\nholders=1\npid 7 (evil) uid 1000 writes /dev/video42\n' >"$T/env/foreign"
check "cli: status json, no foreign writer by default" bash -c "'$APP' status --json | jq -e '.foreign_writer == false'"
check "cli: status json, foreign writer with the flag file" bash -c "SL7_BRIDGE_FOREIGN_FILE='$T/env/foreign' '$APP' status --json | jq -e '.foreign_writer == true'"
check "cli: status text shows the foreign writer in full" bash -c "SL7_BRIDGE_FOREIGN_FILE='$T/env/foreign' '$APP' status | grep -q 'foreign writer on the IR camera' && SL7_BRIDGE_FOREIGN_FILE='$T/env/foreign' '$APP' status | grep -q 'holder: pid 7 (evil)'"
check "cli: dry-run enable" "$APP" --dry-run auth enable polkit --accept-risk
check "cli: bad stack rejected" bash -c "! '$APP' auth enable login"

# --- menu merge -------------------------------------------------------------------------------
fresh_env
cat >"$SL7_MENU_FILE" <<'JSONC'
{
  // user rows
  "personal": {"icon":"x","label":"Personal"},
  "personal.notes": {"icon":"y","label":"Notes","action":"true"}
}
JSONC
cp "$SL7_MENU_FILE" "$T/menu.orig"
check "menu install" "$APP" --menu-install
check "menu valid after install" bash -c "sed -E '/^[[:space:]]*\/\/.*\$/d' '$SL7_MENU_FILE' | sed -zE 's/,([[:space:]]*[]}])/\1/g' | jq -e 'has(\"setup.security.face\") and has(\"remove.security.face\") and has(\"personal.notes\")'"
check "menu: lock settings row under System" bash -c "sed -E '/^[[:space:]]*\/\/.*\$/d' '$SL7_MENU_FILE' | sed -zE 's/,([[:space:]]*[]}])/\1/g' | jq -e '.\"system.lock-settings\" | .label == \"Lock Screen Settings\" and .action == \"omarchy-sl7-lock-settings\" and (.icon | length) == 1'"
check "menu backup created" bash -c "ls '$SL7_MENU_FILE'.bak.*"
cp "$SL7_MENU_FILE" "$T/menu.once"
check "menu install idempotent" "$APP" --menu-install
check "menu second install unchanged" cmp "$T/menu.once" "$SL7_MENU_FILE"
check "menu remove" "$APP" --menu-remove
check "menu remove keeps user content" bash -c "diff <(sed -E 's/,\$//' '$SL7_MENU_FILE') <(sed -E 's/,\$//' '$T/menu.orig')"
check "auto install respects opt-out" bash -c "'$APP' --menu-install --auto; ! grep -q setup.security.face '$SL7_MENU_FILE'"
check "explicit install clears opt-out" bash -c "'$APP' --menu-install; grep -q setup.security.face '$SL7_MENU_FILE'"
rm -f "$SL7_MENU_FILE"
check "menu creates missing file" "$APP" --menu-install
printf '{ "a": \n' >"$SL7_MENU_FILE"
check_not "menu refuses broken file" "$APP" --menu-install
check "broken file left alone" bash -c "[[ \$(cat '$SL7_MENU_FILE') == '{ \"a\": ' ]]"

# --- SL7 lock: settings parser (pure JS) -----------------------------------------------------
if command -v node >/dev/null; then
  cat >"$T/settings-test.js" <<'JS'
const fs = require('fs')
const assert = require('assert')
const src = fs.readFileSync(process.argv[2], 'utf8').replace(/^\.pragma library$/m, '')
const { parse, defaults, effectiveDim, pictureUrl } = new Function(src + '\nreturn { parse, defaults, effectiveDim, pictureUrl }')()
const d = defaults()
assert.deepStrictEqual(d, { clock: true, date: true, background: 'desktop', battery: false, user: false,
  userName: '', picture: '', passwordStyle: 'theme', blur: 100, dim: null })
for (const bad of ['', undefined, '{', '[]', 'null', '3', '"x"', '{"clock":"no","date":0,"background":"web"}'])
  assert.deepStrictEqual(parse(bad), d)
assert.deepStrictEqual(parse('{"clock":false,"background":"wallpaper","other":1}'),
  { ...d, clock: false, background: 'wallpaper' })
assert.deepStrictEqual(parse('{"date":false}'), { ...d, date: false })
assert.deepStrictEqual(parse('{"battery":1,"user":"yes","userName":5,"picture":[],"passwordStyle":"x","blur":"0","dim":"0"}'), d)
assert.deepStrictEqual(parse('{"battery":true,"user":true,"userName":"A","picture":"~/a.png","passwordStyle":"pill","blur":0,"dim":500}'),
  { ...d, battery: true, user: true, userName: 'A', picture: '~/a.png', passwordStyle: 'pill', blur: 50, dim: 90 })
assert.strictEqual(parse('{"blur":1e999}').blur, 100)
assert.strictEqual(parse(JSON.stringify({ userName: 'x'.repeat(500) })).userName.length, 64)
assert.strictEqual(effectiveDim(d), 45)
assert.strictEqual(effectiveDim(parse('{"dim":0}')), 20)
assert.strictEqual(effectiveDim(parse('{"background":"wallpaper"}')), 0)
assert.strictEqual(effectiveDim(parse('{"background":"wallpaper","dim":0}')), 0)
assert.strictEqual(pictureUrl('~/My Pictures/a#1.PNG', '/home/t'), 'file:///home/t/My%20Pictures/a%231.PNG')
for (const bad of ['', 'a.png', 'http://x/a.png', '/etc/passwd', '/dev/zero.png', '/proc/x.png', '/a/\ud800.png'])
  assert.strictEqual(pictureUrl(bad, '/home/t'), '')
JS
  check "sl7 lock settings: defaults, overrides and invalid input" node "$T/settings-test.js" "$LIB/sl7-lock/SettingsModel.js"
  # the floors the lock itself applies, whatever reaches the view
  cat >"$T/floor-test.js" <<'JS'
const fs = require('fs')
const assert = require('assert')
const qml = fs.readFileSync(process.argv[2], 'utf8')
const expr = name => {
  const m = qml.match(new RegExp('^  readonly property \\w+ ' + name + ': (.+)$', 'm'))
  assert(m, name)
  return m[1]
}
const view = new Function('backdropBlur', 'backdropDim',
  'const blurScale = ' + expr('blurScale') + '; const dimChosen = ' + expr('dimChosen') +
  '; const desktopDim = ' + expr('desktopDim') + '; return { blurScale, desktopDim }')
for (const blur of [-1e9, -1, 0, 0.1, 1, 99, NaN, Infinity, undefined])
  for (const dim of [-1e9, -1, 0, 0.1, 0.45, 99, NaN, Infinity, undefined]) {
    const v = view(blur, dim)
    assert(v.blurScale >= 0.5 && v.blurScale <= 1.5, 'blur ' + blur)
    assert(v.desktopDim >= 0.2 && v.desktopDim <= 0.9, 'dim ' + dim)
  }
assert.deepStrictEqual(view(1, -1), { blurScale: 1, desktopDim: 0.45 })
assert(/^      blurMultiplier: 1\.5 \* root\.blurScale$/m.test(qml))
assert(/opacity: backdrop\.status === Image\.Ready \? root\.desktopDim : root\.wallpaperDim/.test(qml))
JS
  check "sl7 lock: blur and dim floors in the view" node "$T/floor-test.js" "$LIB/sl7-lock/LockView.qml"
  check "sl7 lock: capture size is not a setting" grep -q 'readonly property int downscale: 12' "$LIB/sl7-lock/Backdrop.qml"
  cat >"$T/edit-test.js" <<'JS'
const fs = require('fs')
const assert = require('assert')
const src = fs.readFileSync(process.argv[2], 'utf8').replace(/^\.pragma library$/m, '')
const { update, reset } = new Function(src + '\nreturn { update, reset }')()
assert.deepStrictEqual(JSON.parse(update('', 'clock', false)), { clock: false })
assert.deepStrictEqual(JSON.parse(update('{"mine":{"a":[1]},"clock":true}', 'clock', false)), { mine: { a: [1] }, clock: false })
assert.deepStrictEqual(JSON.parse(reset('{"mine":1,"clock":false,"dim":3}', ['clock', 'dim'])), { mine: 1 })
for (const bad of ['{', '[]', 'null', '"x"', '3']) {
  assert.strictEqual(update(bad, 'clock', false), null)
  assert.strictEqual(reset(bad, ['clock']), null)
}
JS
  check "lock settings window: edits keep unknown keys and spare invalid files" node "$T/edit-test.js" "$LIB/lock-settings/Edit.js"
  cat >"$T/face-test.js" <<'JS'
const fs = require('fs')
const assert = require('assert')
const qml = fs.readFileSync(process.argv[2], 'utf8')
const fns = ['startFace', 'stopFaceScan', 'capFaceAttempts', 'cancelFace', 'handleFaceFinished'].map(name => {
  const m = qml.match(new RegExp('^  function ' + name + '(\\([^)]*\\) \\{\\n[\\s\\S]*?\\n  \\})$', 'm'))
  assert(m, name)
  return 's.' + name + ' = function' + m[1]
})
const load = new Function('s', 'with (s) {\n' + fns.join('\n') + '\n}')
function lock() {
  const s = {
    lockRequested: true, sessionLock: { secure: true }, faceConfigured: true,
    authenticatingPassword: false, faceAuthenticating: false, faceUnavailable: false,
    faceLockedOut: false, faceAttempts: 0, maxFaceAttempts: 5, failureMessage: '', scans: 0,
    I18n: { t: (key, fallback) => fallback },
    faceWatchdog: { restart() {}, stop() {} },
    runWake() {}, logEvent() {}, finishUnlock() {}
  }
  s.facePam = { active: false, start() { s.scans++; this.active = true; return true }, abort() { this.active = false } }
  load(s)
  return s
}
// every way of ending a scan uses an attempt
// (a scan that completes has left its PAM conversation inactive)
const completed = unavailable => s => { s.facePam.active = false; s.handleFaceFinished(false, unavailable) }
for (const end of [s => s.cancelFace(), s => s.stopFaceScan(), completed(false), completed(true)]) {
  const s = lock()
  for (let i = 0; i < 20; i++) {
    s.startFace()
    end(s)
  }
  assert.strictEqual(s.scans, 5)
  assert.strictEqual(s.faceAttempts, 5)
  assert.strictEqual(s.faceLockedOut, true)
}
JS
  check "sl7 lock: five scans per lock, cancelled ones included" node "$T/face-test.js" "$LIB/sl7-lock/Service.qml"
else
  skip=$((skip + 1))
  printf 'SKIP sl7 lock settings (no node)\n'
fi

# --- lock settings window: launcher (stubbed quickshell) ---------------------
fresh_env
W=$T/lockwin
mkdir -p "$W/bin" "$W/home/Pictures" "$W/run" "$W/omarchy/shell/Commons" "$W/omarchy/shell/Ui"
printf '#!/bin/bash\nprintf "%%s|%%s|%%s\\n" "$*" "$OMARCHY_PATH" "$SL7_PICTURE_DIRS" >%s\n' "$W/args" >"$W/bin/quickshell"
printf '#!/bin/bash\necho "[]"\n' >"$W/bin/hyprctl"
chmod +x "$W/bin/quickshell" "$W/bin/hyprctl"
lockwin() { env PATH="$W/bin:$PATH" HOME="$W/home" XDG_RUNTIME_DIR="$W/run" OMARCHY_PATH="$W/omarchy" "$ROOT/omarchy-sl7-lock-settings"; }
RUN=$W/run/omarchy-sl7-lock-settings
check "lock settings: launches in its own quickshell" lockwin
check "lock settings: started apart from the shell" grep -qx -- "-n -p $RUN|$W/omarchy|$W/home/Pictures" "$W/args"
for f in shell.qml Edit.js SettingsModel.js; do
  check "lock settings: $f assembled" test -s "$RUN/$f"
done
check "lock settings: Omarchy modules linked" bash -c "[[ \$(readlink '$RUN/Commons') == '$W/omarchy/shell/Commons' && \$(readlink '$RUN/Ui') == '$W/omarchy/shell/Ui' ]]"
check "lock settings: opens again" lockwin
rm -rf "$W/omarchy/shell/Ui" "$W/args"
check_not "lock settings: fails without Omarchy" lockwin
check_not "lock settings: nothing started then" test -e "$W/args"
check_not "lock settings: no app entry to outrank Lock" bash -c "ls '$ROOT'/*lock-settings*.desktop"
check "lock settings: the lock plugin does not include the window" bash -c "! grep -rq 'lock-settings' '$LIB/sl7-lock'"

# --- SL7 lock plugin: install, way back and health check (stubbed omarchy commands) ----------
fresh_env
B=$T/sl7bin
S=$T/sl7state
rm -rf "$B" "$S"
mkdir -p "$B" "$S" "$SL7_PLUGIN_DIR"
cat >"$B/omarchy-shell" <<STUB
#!/bin/bash
[[ \$1 == -q ]] && shift
[[ \$1 == shell ]] && exit 0
[[ -e $S/locked ]] && { echo '{"secure":true}'; exit 0; }
if [[ -e $S/ours ]]; then
  [[ -e $S/broken ]] && { echo "Target not found." >&2; exit 1; }
  echo '{"sl7Lock":true,"passwordPam":true,"secure":false,"requested":false,"sessionLocked":false}'
else
  echo '{"passwordPam":true,"secure":false,"requested":false,"sessionLocked":false}'
fi
STUB
cat >"$B/omarchy-plugin-list" <<STUB
#!/bin/bash
on() { [[ -e $S/\$1 ]] && echo true || echo false; }
stock=true
[[ -e $S/ours || -e $S/nate ]] && stock=false
echo "[{\"id\":\"qbitnaut.sl7-lock\",\"enabled\":\$(on ours)},{\"id\":\"nate.howdy-lock\",\"enabled\":\$(on nate)},{\"id\":\"omarchy.lock\",\"enabled\":\$stock}]"
STUB
cat >"$B/omarchy-plugin-enable" <<STUB
#!/bin/bash
echo "enable \$1" >>$S/log
case \$1 in
qbitnaut.sl7-lock) : >$S/ours ;;
omarchy.lock) rm -f $S/ours $S/nate ;;
esac
STUB
cat >"$B/omarchy-plugin-disable" <<STUB
#!/bin/bash
echo "disable \$1" >>$S/log
case \$1 in
qbitnaut.sl7-lock) rm -f $S/ours ;;
nate.howdy-lock) rm -f $S/nate ;;
esac
STUB
printf '#!/bin/bash\necho restart >>%s/log\n' "$S" >"$B/omarchy-restart-shell"
printf '#!/bin/bash\n[[ -e %s/locked ]] && exit 0\nexit 1\n' "$S" >"$B/omarchy-hyprland-session-locked"
printf '#!/bin/bash\necho no\n' >"$B/loginctl"
printf '#!/bin/bash\necho "$*" >>%s/notify\n' "$S" >"$B/notify-send"
chmod +x "$B"/*
old_path=$PATH
export PATH=$B:$PATH SL7_LOCK_HEALTH_WAIT=0 SL7_LOCK_SHELL_POLL=0 SL7_LOCK_SHELL_MAX=0
P=$SL7_PLUGIN_DIR/qbitnaut.sl7-lock

check "sl7 lock: manifest is a clone of omarchy.lock" jq -e '.id == "qbitnaut.sl7-lock" and .omarchy.clonedFrom == "omarchy.lock" and .keepLoaded' "$LIB/sl7-lock/manifest.json"
check "sl7 lock: face unlock uses the PAM service" grep -q 'config: "omarchy-lock-face"' "$LIB/sl7-lock/Service.qml"
check "sl7 lock: face scan only from the lock view" bash -c "[[ \$(grep -c 'startFace()' '$LIB/sl7-lock/Service.qml') == 2 ]] && grep -q 'onFaceUnlockRequested: root.startFace()' '$LIB/sl7-lock/Service.qml'"
: >"$S/locked"
check_not "sl7 lock: install refused while locked" "$APP" lock sl7
check "sl7 lock: refused install copied nothing" test ! -e "$P"
rm -f "$S/locked"
: >"$S/nate"
mkdir -p "$SL7_PLUGIN_DIR/nate.howdy-lock"
: >"$SL7_PLUGIN_DIR/nate.howdy-lock/Service.qml"
check "sl7 lock: install" "$APP" lock sl7
check "sl7 lock: files are the shipped ones" diff -r "$LIB/sl7-lock" "$P"
check "sl7 lock: nate disabled before ours is enabled" bash -c "awk '/disable nate.howdy-lock/{d=NR} /enable qbitnaut.sl7-lock/{e=NR} END{exit !(d && e && d<e)}' '$S/log'"
check "sl7 lock: shell restarted to verify a cold load" grep -qx restart "$S/log"
check "sl7 lock: status reports it" bash -c "'$APP' lock status | grep -qx 'sl7-lock=enabled sl7-lock-current=yes' && '$APP' status --json | jq -e '.sl7_lock.state == \"enabled\"'"
echo '// old' >>"$P/Service.qml"
check "sl7 lock: login hook only reports an update" bash -c "'$APP' lock auto && grep -q '^// old' '$P/Service.qml' && grep -q 'lock sl7' '$S/notify'"
check "sl7 lock: way back to stock" "$APP" lock stock
check "sl7 lock: stock is enabled again" bash -c "[[ ! -e '$S/ours' && ! -e '$S/nate' ]] && grep -qx 'enable omarchy.lock' '$S/log'"
: >"$S/broken"
: >"$S/log"
check_not "sl7 lock: a plugin that does not answer fails the install" "$APP" lock sl7
check "sl7 lock: and the stock lock is restored" bash -c "[[ ! -e '$S/ours' ]] && grep -qx 'enable omarchy.lock' '$S/log'"
: >"$S/ours"
: >"$S/locked"
check "sl7 lock: health check leaves a locked session alone" bash -c "'$APP' lock auto && [[ -e '$S/ours' ]]"
rm -f "$S/locked" "$S/notify"
check "sl7 lock: health check, dead and unlocked" "$APP" lock auto
check "sl7 lock: health check restored stock and said so" bash -c "[[ ! -e '$S/ours' ]] && grep -q 'stock Omarchy lock screen is back' '$S/notify'"
rm -f "$S/broken"

# rescue while locked
check "sl7 lock: install again" "$APP" lock sl7
: >"$S/locked"
: >"$S/log"
check "sl7 lock: way back works while locked" "$APP" lock stock
check "sl7 lock: stock is enabled before anything is disabled" bash -c "[[ ! -e '$S/ours' && \$(head -n1 '$S/log') == 'enable omarchy.lock' ]]"
rm -f "$S/locked"

# a swap that fails keeps the old copy, and the stock lock comes back
check "sl7 lock: install for the swap test" "$APP" lock sl7
printf '#!/bin/bash\n[[ ${1:-} == -- && ${2:-} == *.sl7-lock.new ]] && exit 1\nexec %s "$@"\n' "$(PATH=$old_path command -v mv)" >"$B/mv"
chmod +x "$B/mv"
echo '// old' >>"$P/Service.qml"
check_not "sl7 lock: failed swap fails the install" "$APP" lock sl7
check "sl7 lock: failed swap keeps the previous files" grep -qx '// old' "$P/Service.qml"
check "sl7 lock: failed swap restores stock" bash -c "[[ ! -e '$S/ours' && ! -e '$SL7_PLUGIN_DIR/.sl7-lock.new' && ! -e '$SL7_PLUGIN_DIR/.sl7-lock.old' ]]"
rm -f "$B/mv"

# orphan: enabled in shell.json, files gone, nothing answering
H2=$T/env/orphan
mkdir -p "$H2/.config/omarchy"
printf '{"plugins":[{"id":"qbitnaut.sl7-lock"}],"disabledPlugins":["omarchy.lock"],"cloneSourceRestores":["qbitnaut.sl7-lock"]}\n' >"$H2/.config/omarchy/shell.json"
rm -rf "$P" "$SL7_PLUGIN_DIR/nate.howdy-lock"
: >"$S/ours"
: >"$S/broken"
: >"$S/log"
check "sl7 lock: health check, plugin files gone" env HOME="$H2" "$APP" lock auto
check "sl7 lock: orphan healed, stock restored" bash -c "[[ ! -e '$S/ours' ]] && grep -qx 'enable omarchy.lock' '$S/log'"
: >"$S/ours"
: >"$S/log"
check "sl7 lock: no files and no reference, nothing done" bash -c "'$APP' lock auto && ! grep -q 'enable omarchy.lock' '$S/log'"
rm -f "$S/broken" "$S/ours"
check "sl7 lock: install before remove" "$APP" lock sl7
check "sl7 lock: remove" "$APP" lock sl7-remove
check "sl7 lock: plugin directory gone" test ! -e "$P"

# shell.json fallback when the shell cannot make the change
mkdir -p "$T/env/home/.config/omarchy"
printf '{"plugins":[{"id":"qbitnaut.sl7-lock"},{"id":"a.b"}],"disabledPlugins":["omarchy.lock","x.y"],"cloneSourceRestores":["qbitnaut.sl7-lock"]}\n' >"$T/env/home/.config/omarchy/shell.json"
printf '#!/bin/bash\nexit 1\n' >"$B/omarchy-plugin-enable"
check "sl7 lock: stock falls back to editing shell.json" env HOME="$T/env/home" "$APP" lock stock
check "sl7 lock: shell.json edited" jq -e '.plugins == [{"id":"a.b"}] and .disabledPlugins == ["x.y"] and .cloneSourceRestores == []' "$T/env/home/.config/omarchy/shell.json"
check "sl7 lock: shell.json backup kept" test -f "$T/env/home/.config/omarchy/shell.json.sl7-bak"
export PATH=$old_path
unset SL7_LOCK_HEALTH_WAIT SL7_LOCK_SHELL_POLL SL7_LOCK_SHELL_MAX

# --- lock plugin overlay ------------------------------------------------------------------------
nate=${SL7_TEST_NATE_REPO:-}
if [[ -z $nate ]]; then
  nate=$T/nate
  git clone -q https://github.com/nate8199/omarchy-plugin-howdy-face.git "$nate" 2>/dev/null || nate=""
fi
if [[ -n $nate ]] && git -C "$nate" -c advice.detachedHead=false checkout -q e5e5402 2>/dev/null; then
  fresh_env
  mkdir -p "$T/bin" "$SL7_PLUGIN_DIR"
  cat >"$T/bin/omarchy" <<STUB
#!/bin/bash
# stub: omarchy plugin add|enable|remove
[[ \$1 == plugin ]] || exit 1
case \$2 in
add) git clone -q "\$3" "$SL7_PLUGIN_DIR/nate.howdy-lock" ;;
enable) echo "enable \$3" >>"$T/omarchy.log" ;;
remove) rm -rf "$SL7_PLUGIN_DIR/nate.howdy-lock" ;;
update) echo "update" >>"$T/omarchy.log" ;;
esac
STUB
  printf '#!/bin/bash\necho "disable $1" >>"%s/omarchy.log"\n[[ -e "%s/disable-fails" ]] || : >"%s/plugin-off"\n' "$T" "$T" "$T" >"$T/bin/omarchy-plugin-disable"
  chmod +x "$T/bin/omarchy" "$T/bin/omarchy-plugin-disable"
  export PATH=$T/bin:$PATH SL7_LOCK_URL=$nate
  check "lock install applies patch then enables" "$APP" lock install
  check "lock patched marker" grep -q 'sl7-faceunlock: PAM patch' "$SL7_PLUGIN_DIR/nate.howdy-lock/Service.qml"
  check "lock no longer calls compare.py" bash -c "! grep -v '^//' '$SL7_PLUGIN_DIR/nate.howdy-lock/Service.qml' | grep -q '/usr/lib/howdy/compare.py \"'"
  check "lock uses PAM service" grep -q 'config: "omarchy-lock-face"' "$SL7_PLUGIN_DIR/nate.howdy-lock/Service.qml"
  check "lock keeps nate8199 license" grep -q 'nate8199' "$SL7_PLUGIN_DIR/nate.howdy-lock/LICENSE"
  check "lock enabled after patch" grep -q 'enable nate.howdy-lock' "$T/omarchy.log"
  check "lock apply idempotent" "$APP" lock apply
  svc=$SL7_PLUGIN_DIR/nate.howdy-lock/Service.qml
  check "lock state-sync marker" grep -q 'sl7-faceunlock: lock-state sync' "$svc"
  check "lock locked uses the mirror" grep -q 'readonly property bool locked: lockRequested || sessionLockHeld || sessionLock.secure' "$svc"
  check "lock has currentlyLocked and syncSessionLockState" bash -c "grep -q 'function currentlyLocked()' '$svc' && grep -q 'function syncSessionLockState()' '$svc' && grep -q 'function releaseLockRequest()' '$svc'"
  check "lock no longer has freshLocked" bash -c "! grep -q 'freshLocked' '$svc'"
  check "lock IPC lock() decides on the live state" bash -c "grep -A8 'function lock(): string' '$svc' | grep -q 'currentlyLocked()'"
  check "lock upstream-4.0.6 marker" grep -q 'sl7-faceunlock: upstream 4.0.6 sync' "$svc"
  check "lock uses the stranded-lock helper" grep -q 'omarchy-hyprland-session-lock-stranded' "$svc"
  check "lock IPC has wake() for lid open (Omarchy 4.6)" bash -c "grep -q 'sl7-faceunlock: lid wake' '$svc' && grep -A3 'function wake(): string' '$svc' | grep -q 'root.runWake()'"
  lv=$SL7_PLUGIN_DIR/nate.howdy-lock/LockView.qml
  check "lock-view marker" grep -q 'sl7-faceunlock: lock-view sync' "$lv"
  check "lock-view uses Commons.Color" bash -c "grep -q 'Commons.Color' '$lv' && ! grep -E '(^|[^.A-Za-z])Color\\.' '$lv' | grep -vq '^[[:space:]]*//'"
  check "lock-view status text is plain" grep -q 'Text.PlainText' "$lv"
  check "LockView.qml backup kept" test -f "$lv.sl7-orig"
  check "LockView.qml backup is pristine" bash -c "[[ \$(sha256sum '$lv.sl7-orig' | cut -d' ' -f1) == d60d682b6972a179774096fba8ba3d9f3340ff8f1e9e48978ed32db556c5f69f ]]"
  check "lock status reports each patch" bash -c "for p in howdy-lock-pam howdy-lock-state-sync howdy-lock-upstream-4.0.6 howdy-lock-view-4.0.6 howdy-lock-wake-4.6; do '$APP' lock status | grep -q \"\$p.patch: applied\" || exit 1; done"
  check "lock status patched=yes" bash -c "'$APP' lock status | grep -q 'patched=yes'"
  check "lock records the patch set" bash -c "[[ -s '$XDG_STATE_HOME/omarchy-sl7-faceunlock/lock-patchset' ]]"
  # upgrade from a PAM-only overlay (previous package): apply adds the missing patch
  cp -p "$svc" "$T/svc.full"
  cp -p "$lv" "$T/lv.full"
  cp -p "$svc.sl7-orig" "$svc"
  cp -p "$lv.sl7-orig" "$lv"
  patch -p1 -s -d "$SL7_PLUGIN_DIR/nate.howdy-lock" -i "$LIB/lock-patch/howdy-lock-pam.patch" >/dev/null 2>&1
  check "PAM-only overlay reported" bash -c "'$APP' lock status | grep -q 'howdy-lock-state-sync.patch: missing'"
  check "lock apply upgrades a PAM-only overlay" "$APP" lock apply
  check "upgraded overlay equals a fresh one" bash -c "cmp -s '$svc' '$T/svc.full' && cmp -s '$lv' '$T/lv.full'"
  # a plugin dir from the previous package (Service.qml patched, no LockView.qml backup)
  cp -p "$lv.sl7-orig" "$lv"
  rm -f "$lv.sl7-orig"
  check "lock apply backs up an untouched LockView.qml" bash -c "'$APP' lock apply && cmp -s '$lv' '$T/lv.full' && test -f '$lv.sl7-orig'"
  # login hook: skips while locked, applies when not, then goes quiet
  cat >"$T/bin/omarchy-shell" <<STUB
#!/bin/bash
[[ \$1 == -q ]] && shift
[[ \$1 == shell && \$2 == ping ]] && { [[ -e "$T/shell-down" ]] && exit 1; echo ok; exit 0; }
[[ \$1 == lock && \$2 == status ]] && { [[ -e "$T/ipc-slow" ]] && { echo "Shell is not ready." >&2; exit 1; }; [[ -e "$T/ipc-dead" ]] && { echo "Target not found." >&2; exit 1; }; cat "$T/shell-state"; exit 0; }
echo "\$*" >>"$T/shell.log"
STUB
  printf '#!/bin/bash\n[[ -e "%s/plugin-off" ]] && echo "[{\\"id\\":\\"nate.howdy-lock\\",\\"enabled\\":false}]" || echo "[{\\"id\\":\\"nate.howdy-lock\\",\\"enabled\\":true}]"\n' "$T" >"$T/bin/omarchy-plugin-list"
  printf '#!/bin/bash\ncat "%s/hint"\n' "$T" >"$T/bin/loginctl"
  printf '#!/bin/bash\nexit "$(cat "%s/session-rc")"\n' "$T" >"$T/bin/omarchy-hyprland-session-locked"
  printf '#!/bin/bash\necho "$*" >>"%s/notify.log"\n' "$T" >"$T/bin/notify-send"
  chmod +x "$T/bin/omarchy-shell" "$T/bin/omarchy-plugin-list" "$T/bin/loginctl" "$T/bin/notify-send" "$T/bin/omarchy-hyprland-session-locked"
  cp -p "$svc.sl7-orig" "$svc"
  cp -p "$lv.sl7-orig" "$lv"
  patch -p1 -s -d "$SL7_PLUGIN_DIR/nate.howdy-lock" -i "$LIB/lock-patch/howdy-lock-pam.patch" >/dev/null 2>&1
  rm -f "$XDG_STATE_HOME/omarchy-sl7-faceunlock/lock-patchset"
  : >"$T/shell.log"
  printf '{"locked":true,"requested":false,"sessionLocked":false,"secure":true}\n' >"$T/shell-state"
  check "lock auto while locked succeeds" "$APP" lock auto
  check "lock auto while locked edits nothing" bash -c "! grep -q 'lock-state sync' '$svc'"
  printf '{"locked":true,"requested":false,"sessionLocked":false,"secure":false}\n' >"$T/shell-state"
  check "lock auto ignores the stale cached locked" "$APP" lock auto
  check "lock auto applied the missing patches" bash -c "grep -q 'sl7-faceunlock: lock-state sync' '$svc' && grep -q 'sl7-faceunlock: lock-view sync' '$lv'"
  check "lock auto rescans plugins" grep -q 'shell rescanPlugins' "$T/shell.log"
  : >"$T/shell.log"
  check "lock auto is quiet once current" bash -c "'$APP' lock auto && [[ ! -s '$T/shell.log' ]]"
  # lock health check: the shell answers but the plugin IPC is gone (waits set to 0 here)
  export SL7_LOCK_HEALTH_WAIT=0 SL7_LOCK_SHELL_POLL=0 SL7_LOCK_SHELL_MAX=0
  printf '{"locked":false,"requested":false,"sessionLocked":false,"secure":false}\n' >"$T/shell-state"
  echo no >"$T/hint"
  echo 1 >"$T/session-rc"
  : >"$T/omarchy.log"
  check "health: plugin IPC alive, nothing disabled" bash -c "'$APP' lock auto && ! grep -q disable '$T/omarchy.log'"
  : >"$T/ipc-slow"
  check "health: IPC timing out is inconclusive, nothing disabled" bash -c "'$APP' lock auto && ! grep -q disable '$T/omarchy.log'"
  rm -f "$T/ipc-slow"
  : >"$T/ipc-dead"
  echo 0 >"$T/session-rc"
  check "health: IPC dead, compositor says locked, nothing disabled" bash -c "'$APP' lock auto && ! grep -q disable '$T/omarchy.log'"
  echo 2 >"$T/session-rc"
  check "health: IPC dead, lock undetermined, nothing disabled" bash -c "'$APP' lock auto && ! grep -q disable '$T/omarchy.log'"
  echo 1 >"$T/session-rc"
  echo yes >"$T/hint"
  check "health: IPC dead, LockedHint yes, nothing disabled" bash -c "'$APP' lock auto && ! grep -q disable '$T/omarchy.log'"
  echo no >"$T/hint"
  : >"$T/shell-down"
  check "health: shell not up, nothing disabled" bash -c "'$APP' lock auto && ! grep -q disable '$T/omarchy.log'"
  check "health: shell not up is logged" bash -c "'$APP' lock auto | grep -q 'did not answer'"
  rm -f "$T/shell-down"
  : >"$T/plugin-off"
  check "health: plugin not enabled, nothing disabled" bash -c "'$APP' lock auto && ! grep -q disable '$T/omarchy.log'"
  rm -f "$T/plugin-off"
  : >"$T/disable-fails"
  rm -f "$T/notify.log"
  check "health: disable that does not take: lock auto succeeds" "$APP" lock auto
  check "health: disable that does not take: not told the stock lock is back" bash -c "grep -q 'could not be disabled' '$T/notify.log' && ! grep -q 'stock Omarchy lock screen is back' '$T/notify.log'"
  rm -f "$T/disable-fails" "$T/notify.log"
  check "health: IPC dead, unlocked: lock auto succeeds" "$APP" lock auto
  check "health: IPC dead, unlocked: plugin disabled" grep -q 'disable nate.howdy-lock' "$T/omarchy.log"
  check "health: IPC dead, unlocked: user notified" grep -q 'stock Omarchy lock screen is back' "$T/notify.log"
  rm -f "$T/ipc-dead" "$T/hint" "$T/notify.log" "$T/plugin-off" "$T/session-rc"
  # stock lock drift report
  mkdir -p "$T/omarchy-path/shell/plugins/lock"
  printf 'Item {}\n' >"$T/omarchy-path/shell/plugins/lock/Service.qml"
  printf 'Item {}\n' >"$T/omarchy-path/shell/plugins/lock/LockView.qml"
  check "lock status: changed stock lock is reported" bash -c "OMARCHY_PATH='$T/omarchy-path' '$APP' lock status | grep -q 'stock-lock=differs from omarchy 4.6.0'"
  check "lock status: missing stock lock is reported" bash -c "OMARCHY_PATH='$T/none' '$APP' lock status | grep -q 'stock-lock=absent'"
  check "stock hashes are 64 hex digits" bash -c "source '$LIB/lock.sh' && [[ \$LOCK_STOCK_SERVICE_SHA256 =~ ^[0-9a-f]{64}\$ && \$LOCK_STOCK_LOCKVIEW_SHA256 =~ ^[0-9a-f]{64}\$ ]]"
  # LockView.qml drift: nothing is written, Service.qml included
  cp -p "$svc" "$T/svc.full"
  cp -p "$svc.sl7-orig" "$svc"
  patch -p1 -s -d "$SL7_PLUGIN_DIR/nate.howdy-lock" -i "$LIB/lock-patch/howdy-lock-pam.patch" >/dev/null 2>&1
  printf 'import QtQuick\nItem {}\n' >"$lv"
  rm -rf "$lv.sl7-orig" "$SL7_PLUGIN_DIR/nate.howdy-lock/.git"
  check_not "drifted LockView.qml: apply fails" "$APP" lock apply
  check "drifted LockView.qml: Service.qml is not half patched" bash -c "! grep -q 'sl7-faceunlock: lock-state sync' '$svc'"
  check "drifted LockView.qml: file untouched" bash -c "[[ \$(head -n1 '$lv') == 'import QtQuick' ]]"
  cp -p "$T/svc.full" "$svc"
  cp -p "$T/lv.full" "$lv"
  # upstream drift: patch must fail safe
  rm -rf "$SL7_PLUGIN_DIR/nate.howdy-lock/.git" "$SL7_PLUGIN_DIR/nate.howdy-lock/Service.qml.sl7-orig"
  printf 'import QtQuick\nItem {}\n' >"$SL7_PLUGIN_DIR/nate.howdy-lock/Service.qml"
  : >"$T/omarchy.log"
  check_not "drifted upstream: apply fails" "$APP" lock apply
  check "drifted upstream: plugin disabled (stock lock stays)" grep -q 'disable nate.howdy-lock' "$T/omarchy.log"
  check "drifted upstream: file untouched" bash -c "[[ \$(head -n1 '$SL7_PLUGIN_DIR/nate.howdy-lock/Service.qml') == 'import QtQuick' ]]"
  check "lock remove" "$APP" lock remove

  # omarchy-compat.sh: passes on the fixture checkout, fails when a dependency goes
  export SL7_TEST_NATE_REPO=$nate
  COMPAT=$ROOT/tests/omarchy-compat.sh
  rm -rf "$T/fix"
  cp -r "$ROOT/tests/fixtures/omarchy-min" "$T/fix"
  check "compat: fixture checkout passes" "$COMPAT" "$T/fix"
  sed -i '/borderError/d' "$T/fix/shell/Commons/Color.qml"
  check_not "compat: fails when Color.lock.borderError is removed" "$COMPAT" "$T/fix"
  check "compat: names the missing token" bash -c "'$COMPAT' '$T/fix' | grep -q '^FAIL Color.lock.borderError'"
  cp "$ROOT/tests/fixtures/omarchy-min/shell/Commons/Color.qml" "$T/fix/shell/Commons/Color.qml"
  rm -f "$T/fix/bin/omarchy-system-wake"
  check_not "compat: fails when a helper binary is gone" "$COMPAT" "$T/fix"
  cp -p "$ROOT/tests/fixtures/omarchy-min/bin/omarchy-system-wake" "$T/fix/bin/"
  sed -i 's/function surfaceSpec(section, token, fallbackColor, fallbackWidth, alphaKey)/function surfaceSpec(section, token, fallbackColor)/' "$T/fix/shell/Commons/Border.qml"
  check_not "compat: fails when Border.surfaceSpec changes signature" "$COMPAT" "$T/fix"
else
  if [[ ${SL7_REQUIRE_LOCK_TESTS:-} == 1 ]]; then
    bad_ "lock plugin tests (required, but no clone of nate8199/omarchy-plugin-howdy-face at e5e5402)"
  else
    skip=$((skip + 1))
    printf 'SKIP lock plugin tests (no clone of nate8199/omarchy-plugin-howdy-face)\n'
  fi
fi

printf '\n%s passed, %s failed, %s skipped\n' "$pass" "$fail" "$skip"
((fail == 0))
