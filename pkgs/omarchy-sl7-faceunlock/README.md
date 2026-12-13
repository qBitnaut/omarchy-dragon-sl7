# omarchy-sl7-faceunlock

Face Unlock setup and face manager for Omarchy on the Surface Laptop 7. It is
a gum TUI in Omarchy's floating terminal, in the style of
`omarchy-setup-security-fingerprint`. It configures
[howdy-next](https://github.com/nathawatc/howdy-next) against the IR camera
that `sl7-ir-bridge` exposes at `/dev/v4l/by-id/sl7-ir-camera`, manages
enrolled faces, and edits the PAM stacks for sudo, polkit and the lock screen
with backups, markers and rollback.

MIT licensed. Two lock screens are supported: the package's own
`qbitnaut.sl7-lock` (below) and Howdy Lock. The Howdy Lock overlay is a patch against nate8199's
`nate.howdy-lock` plugin (MIT); its license text ships in
`/usr/share/licenses/omarchy-sl7-faceunlock/LICENSE.nate8199`.

## Start it

- Omarchy menu: Setup > Security > Face Unlock (rows are added per user by
  `omarchy-sl7-faceunlock-menu.service` at login, or by the first app run, or
  by `omarchy-sl7-faceunlock --menu-install`).
- Terminal: `omarchy-launch-floating-terminal-with-presentation omarchy-sl7-faceunlock`
- Removal row: Remove > Security > Face Unlock runs `omarchy-sl7-faceunlock --remove`.

## What the screens look like

The app uses the active Omarchy theme's gum colours.

- **Main menu**: a title line (face glyph, "Face Unlock", your user name), then
  a gum list: Status, Set up face unlock (wizard), Manage faces, Test
  recognition, Use face unlock for..., Lock screen, Lid gate, Disable all
  (emergency off), Quit.
- **Status**: one line per check with a coloured dot (green good, yellow
  attention, red broken): howdy-next installed, bridge service, camera
  reachable by your user (the lock screen runs PAM as you, so the loopback
  node must be openable by the logged-in user), enrolled faces, which stacks
  are on (sudo, polkit, lock), lock plugin state, lid, and
  the IR emitter (`on` while the bridge streams, `off` if `IR_EMITTER=off`
  is set in `/etc/sl7-ir-bridge.conf`, `not yet available` without the bridge).
  A red "IR bridge is stuck" line appears when the bridge has been unable to start
  a camera session for 30 s because something holds the IR camera path (EBUSY,
  `/run/sl7-ir-bridge/ebusy`); it shows the fix (`systemctl --user restart
  pipewire wireplumber; sudo systemctl restart sl7-ir-bridge`) and the holding
  processes. `status --json` has `bridge_busy` (true when stuck).
- **Manage faces**: a table of id, label and enrolment time, then Add a
  variation, Remove one, Remove all, Refresh list. Adding offers No glasses,
  Glasses, Sunglasses, Low light, Bright light, Hat or a custom label (24
  characters, no `/` or `\`). A bordered box gives the guidance for that look
  (for example "Take your glasses off. Face the camera, about 40 cm away"),
  then a 3-2-1 countdown, then the scan.
- **Use face unlock for**: sudo, polkit, lock screen, each a toggle with a
  guided test and a "Yes, keep it / No, roll it back" question.
- **Lock screen**, **Lid gate**, **Test recognition**, **Disable all**: as
  named; see below.

## Subcommands (the interface a Quickshell panel will call)

```
omarchy-sl7-faceunlock status [--json]
omarchy-sl7-faceunlock faces list [--json] [--cached]
omarchy-sl7-faceunlock faces add LABEL | remove ID | clear
omarchy-sl7-faceunlock auth status [--json]
omarchy-sl7-faceunlock auth enable lock | sudo|polkit --accept-risk
omarchy-sl7-faceunlock auth disable sudo|polkit|lock|all
omarchy-sl7-faceunlock lock sl7|stock|sl7-remove
omarchy-sl7-faceunlock lock install|apply|update|remove|status|auto
omarchy-sl7-faceunlock --off
omarchy-sl7-faceunlock --menu-install [--auto] | --menu-remove
omarchy-sl7-faceunlock --dry-run ...
```

`--cached` reads the world-readable snapshot at
`/var/lib/sl7-faceunlock/state-<user>.json`, refreshed after every privileged
action, so a panel can show faces without a password. Every privileged action
goes through `/usr/lib/sl7-faceunlock/root-helper`, a single entry point a
future panel can call with `pkexec`.

## Settings the wizard applies (and why)

| Key | Value | Reason |
|---|---|---|
| `device_path` | `/dev/v4l/by-id/sl7-ir-camera` | howdy-next only accepts `/dev/video*`, `by-id` and `by-path` |
| `dark_threshold` | 99 (upstream 75) | the share of a frame in the darkest histogram bin that howdy tolerates. IR frames lit at Windows' 100 line exposure are dim (stage C: mean 20 of 255, p99 38), and the first frames of a stream are dimmer still; unlit frames (flat, no face) still fail |
| `timeout` | 4 s (hard cap) | a scan never streams longer than 5 s; the lock screen watchdog is 5 s; the bridge allows 10 s per session including sensor start |
| `abort_if_ssh` | true | lets the password-only sudo path skip the camera (below) |

These are starting values. Tune `dark_threshold` and `sface_threshold` on the
device.

## sudo and polkit are opt-in

The lock screen is the default and the only stack the wizard offers by
default. Face unlock for sudo and polkit is a separate, explicit choice with
this warning:

> Any program running as you can impersonate your face to sudo/admin prompts
> (the IR camera is reachable from your user session). Use only if you accept
> this.

The wizard asks for each separately (default No), "Use face unlock for..."
repeats the warning, and the CLI needs `auth enable sudo --accept-risk` (or a
typed `yes` on a terminal). Existing sudo and polkit configuration is never
removed on upgrade. When either is on, `status` shows the warning in yellow and
the way out: `omarchy-sl7-faceunlock auth disable sudo` (or `polkit`).

The bridge also watches for the likely attack: when another process holds the
loopback it feeds (EBUSY on open or on setting the output format) it logs the
holder and writes `/run/sl7-ir-bridge/foreign-writer`. `status` (and
`sl7-doctor`) then show a red "foreign writer on the IR camera" line with the
holder; `status --json` has `foreign_writer`.

## Passwords for adding and removing faces

Adding, removing or clearing faces, changing settings and turning a stack on
all ask for your password, never your face, so a false accept cannot enrol an
attacker. This works by running sudo after `sudo -k` with `SSH_CONNECTION` set
in sudo's own environment: pam_howdy honours `abort_if_ssh` and skips itself.
A password typed less than two minutes earlier is reused so the wizard asks
once. A fingerprint, if you set Omarchy's fingerprint up, is still accepted by
sudo. Turning things off (disable, `--off`) uses plain sudo, because that only
tightens.

## What each toggle edits (research section 6)

Each block sits above the first `auth` line, so above `include system-auth`
(pam_unix and faillock), and carries its own pam_faillock lines so face
attempts count toward the same lockout as password attempts:

```
# sl7-faceunlock BEGIN (managed by omarchy-sl7-faceunlock; do not edit)
auth      [success=4 default=ignore] pam_exec.so quiet /usr/lib/sl7-faceunlock/lid-closed
auth      [success=ok auth_err=die default=ignore] pam_faillock.so preauth
auth      [success=1 auth_err=ok default=2] pam_howdy.so workaround=native
auth      [default=1] pam_faillock.so authfail
auth      sufficient pam_faillock.so authsucc
# sl7-faceunlock END
```

Lid closed skips the block. A locked-out account stops at `preauth` (no
password fallback while locked; a faillock fault is ignored, never fatal). A
face match skips `authfail`, resets the failure record in `authsucc` and ends
the stack as `sufficient` did. A non-match records a failure and falls through
to the password stack, which still works (until the lockout trips). Anything
else (module skipped, camera unavailable, the `abort_if_ssh` password-only
path the app uses) jumps over the faillock lines and counts nothing. The
lockout limits of `omarchy-lock-face` come from `/etc/security/faillock.conf`:
on Omarchy 4.6.1 that is 10 failures (`deny = 10`) and 600 s (the `unlock_time`
default). The password stacks pass `deny=10 unlock_time=120` themselves. The
failure record is shared between them. The lock screen process runs as you:
faillock can only count there once a tally file exists, so check
`faillock --user $USER` after a few failed face attempts on the SL7. Clear a
lockout with `sudo faillock --user $USER --reset`.

Blocks written by an older version have no faillock lines. They keep working and
are not changed on upgrade; `status` lists them. Re-run
`omarchy-sl7-faceunlock auth enable <stack>` to bring one up to date.

- **sudo** (opt-in, see below): `/etc/pam.d/sudo`, `workaround=native`.
- **polkit** (opt-in, see below): `/etc/pam.d/polkit-1`, copied from `/usr/lib/pam.d/polkit-1` when
  absent, no workaround (`native-input` would inject Enter into the focused
  window). Also makes sure the polkit-agent-helper sandbox lets the camera
  through: it uses howdy-next's own drop-in when present, otherwise writes
  `/etc/systemd/system/polkit-agent-helper@.service.d/10-sl7-faceunlock.conf`.
- **lock** (the default): a new `/etc/pam.d/omarchy-lock-face` (lid gate,
  faillock, pam_howdy, pam_deny, `account include system-local-login`). The stock
  password context is never touched.
- **Never touched**: login, SDDM, su, sshd.

Every change: a timestamped backup in `/var/lib/sl7-faceunlock/backups/`, a
copy of the pre-edit state as `<file>.orig`, validation of the candidate
before the rename (one balanced block, one pam_howdy line, gate first, our
line above the password stack, everything outside our block byte-identical),
validation of what is on disk afterwards, and an automatic rollback if either
fails. The app then asks you to test from a second terminal and rolls back
when you answer no. A `pam_howdy.so` line that is not ours makes the app
refuse rather than stack a second one.

## Lid gate

The SL7 lid is a devicetree switch, so howdy's `abort_if_lid_closed` and
Omarchy's `omarchy-hw-laptop-closed` (both read `/proc/acpi/button/lid`) are
inert. `/usr/lib/sl7-faceunlock/lid-closed` asks logind (`busctl ... LidClosed`)
and `pam_exec` skips pam_howdy when the lid is shut, so an external-monitor
setup never wakes the camera. It fails open when logind cannot be queried.

The same gate also skips face unlock, and so falls through to the password,
when there is nothing to scan with: the camera howdy would open (`device_path`
in `/etc/howdy/config.ini`, default `/dev/v4l/by-id/sl7-ir-camera`) does not
exist, or no `/sys/class/video4linux/v4l-subdev*/name` starts with `vd55g` (the
IR sensor driver). Without this, howdy reports "cannot open configured camera"
as an ordinary failed login, `pam_faillock` counts it, and sudo can wait a long
time. The checks use bash builtins and stat only, before any D-Bus call, and the
`busctl` call is bounded by `timeout 2`, because `pam_exec` has no timeout. The
gate can only skip face, never grant it, and a broken gate falls back to the
previous behaviour.

## SL7 Lock Screen

`qbitnaut.sl7-lock` is a clone of Omarchy's `omarchy.lock` (v4.6.1) with:

- one face icon inside the password field, on the right. Click it to scan, click
  again or press Escape to cancel. Typing a password works as before and ends a
  running scan. The camera is never started on its own and never retried; five
  failed scans and it is password only until the next lock. The icon is hidden
  when face unlock is not set up (the stock fingerprint hint shows there then;
  with both set up the fingerprint reader still unlocks).
- the desktop, blurred and dimmed, as the background. A still of each screen is
  taken just before locking, scaled to a twelfth, kept in memory only and
  dropped on unlock. If it is not there within 350 ms, the wallpaper is used.
- a clock and the date, and optionally the battery level and your name and
  picture (see Settings).

Everything else (password, fingerprint, `lock wake`, idle blank, translations)
is the stock code.

```
omarchy-sl7-faceunlock lock sl7         # install or update (unlocked session)
omarchy-sl7-faceunlock lock stock       # back to Omarchy's lock screen
omarchy-sl7-faceunlock lock sl7-remove  # back to stock and delete the plugin
omarchy-shell lock preview              # look at it without locking; click to close
omarchy-shell lock previewTimed 6       # the same, closing by itself
```

`lock sl7` disables `nate.howdy-lock` if it is on, copies the plugin to
`~/.config/omarchy/plugins/qbitnaut.sl7-lock`, enables it, restarts the shell
and waits for the plugin to answer `lock status`. If it does not, the stock lock
is restored. A package upgrade does not change the installed copy: the login hook
says an update is waiting, and `lock sl7` applies it. The login hook also
restores the stock lock when the lock IPC is dead while unlocked (for example
after an Omarchy update broke the clone).

### Settings

**Lock Screen Settings** in the Omarchy menu (Super+Space, under System, or
type "lock") is a window for these, or run `omarchy-sl7-lock-settings`. Arrows or `h j k l` move and change,
Enter or Space activates, Escape closes. Changes are saved as you make them, and
**Preview** shows the lock for six seconds without locking (a click closes it
sooner). It runs in a quickshell of its own, so a fault in it cannot stop the
lock from loading, and it does not touch PAM. It applies to this lock screen
only, installed with `lock sl7`.

The menu row is one of the rows `--menu-install` adds (done at each login,
unless removed with `--menu-remove`). It is deliberately not an application
entry: the menu ranks an app named "... Lock ..." above System > Lock. As a menu
row, a search for "lock" lists it directly below **Lock**, and it is below Lock
in the System submenu too, at the end: a user menu extension can only append.
Something else can come between them in a search: an app or own menu entry
whose name starts with "lock", or, for shorter queries, other matches such as
Logout for "lo". With a non-English display language, searching the English
word "lock" lists this row above the translated Lock.

The window edits `~/.config/omarchy/sl7-lock.json`; keys it does not know are
kept, and a file that is not valid JSON is left alone. All keys are optional,
and a missing or invalid file or value means the default:

| Key | Default | Values |
|---|---|---|
| `clock`, `date` | `true` | `true`, `false` |
| `battery` | `false` | charge level, top right; nothing without a battery |
| `user` | `false` | name and round picture above the password box |
| `userName` | `""` | empty: your login name |
| `picture` | `""` | absolute or `~/` path to an image; otherwise the initial |
| `background` | `"desktop"` | `"desktop"`, `"wallpaper"` (no screen capture at all) |
| `blur` | `100` | percent of the default, 50 to 150 |
| `dim` | unset | percent, 0 to 90. Unset: 45 over the desktop, 0 over the wallpaper |
| `passwordStyle` | `"theme"` | `"theme"`, `"pill"`, `"underline"`, `"filled"` |

The desktop still cannot be made readable from here: it is captured at a twelfth
of the size whatever the file says, and the lock itself never blurs it less than
50% or dims it less than 20%.

The picture is chosen from the Omarchy menu, which lists `~/Pictures` and
`~/Downloads` (your home directory if neither exists).

### Getting back to the stock lock

**Stuck on the lock screen:** from a TTY (Ctrl+Alt+F3) or SSH, as your user:

```
omarchy plugin enable omarchy.lock
```

This works while the session is locked: it disables the clone, and the stock lock
takes over the held lock, so you unlock with your password. Do not disable the
clone on its own first. If `omarchy` is not found or complains about
`OMARCHY_PATH`:
`OMARCHY_PATH=/usr/share/omarchy /usr/share/omarchy/bin/omarchy-plugin-enable omarchy.lock`.
(Taken from the Omarchy 4.6.1 sources; not yet tried on the device.)

Otherwise:

- `omarchy-sl7-faceunlock lock stock` (also works while locked)
- without this package:
  `omarchy plugin enable omarchy.lock; omarchy-restart-shell`
- with a shell that does not answer: `lock stock` edits
  `~/.config/omarchy/shell.json` itself (backup `shell.json.sl7-bak`).

After `pacman -R omarchy-sl7-faceunlock` the copied plugin stays; remove it with
`omarchy plugin enable omarchy.lock` and delete its directory.

Compatibility with a new Omarchy:
`tests/sl7-lock-compat.sh <omarchy-checkout>` (static, CI runs it).

## Howdy Lock

Lock screen menu > Install and enable runs
`omarchy plugin add https://github.com/nate8199/omarchy-plugin-howdy-face.git`
(pinned at commit `e5e5402`, nate.howdy-lock 1.1.1, MIT), applies
the overlay patches (below), and only then enables the plugin. The first patch,
`lock-patch/howdy-lock-pam.patch`, replaces the one call that ran `python3 /usr/lib/howdy/compare.py` as the user
with a `PamContext` on `omarchy-lock-face`, and changes the "is it set up"
check to the PAM file plus a root-owned marker
(`/var/lib/sl7-faceunlock/enrolled-<user>`), because the models are root-only.
The "Unlock with face" button (camera only when pressed), the attempt cap of
five and everything else are nate8199's. Do not run the plugin's `setup.sh`: it
installs howdy-git and python-dlib.

The overlay is an ordered list of patches, each naming the file it edits
(`Service.qml` or `LockView.qml`) and leaving its own marker there. `lock apply`
restores nate8199's files, tries every patch on a scratch copy of both files
(pristine checksums, dry run, marker check), swaps the results in atomically and
keeps `Service.qml.sl7-orig` and `LockView.qml.sl7-orig` as the backups. If any
patch no longer applies the app says so, leaves the files untouched and disables
the plugin so the stock lock screen returns. `lock status` reports each patch.

### The stale lock state (quickshell 0.3.2)

Since quickshell 0.3.2 (commit afb2c27, "wayland/lock: guard against reentrancy
during surface creation") a local unlock no longer emits
`WlSessionLock.lockStateChanged`. The lock service computes
`locked: lockRequested || sessionLock.locked || sessionLock.secure` and only
re-evaluates it on that signal, so `locked` stays true after every unlock: the
next `omarchy-shell lock lock` answers `ok` without locking, the suspend lock
is skipped and `isLocked()` makes the idle screensaver gate misbehave. It is
tracked upstream as
[omacom/omarchy#14588](https://github.com/omacom/omarchy/issues/14588) (fix
proposed in PR #14591, which is incomplete) and in quickshell as
quickshell-mirror/quickshell#1230. The stock lock cannot be patched from here,
and the running lock on this machine is the patched clone of `nate.howdy-lock`,
so the second patch, `lock-patch/howdy-lock-state-sync.patch`, fixes it in the
clone, in the spirit of justcarlson's patch on #14588: `locked` reads a plain
`sessionLockHeld` mirror, refreshed from `onLockStateChanged`, right after
`finishUnlock()` and after `secure` changes. The mirror is only set once the
lock is really held, so a failed acquisition cannot latch it. The IPC `lock()`,
`isLocked()` and `status()` decide on the live object through
`currentlyLocked()` (see the next section) and log `lock-state-drift` when the
cache was wrong; `status` keeps the live `sessionLocked` and adds
`lockedCached`. Drop the patch when the fixed quickshell and Omarchy are in.

### Following upstream 4.0.6

nate8199's clone was forked from `omarchy.lock` before Omarchy 4.0.6, so two
more patches bring it level with the stock lock screen, and the plugin now
follows upstream 4.0.6 lock-state logic:

- `lock-patch/howdy-lock-upstream-4.0.6.patch` (`Service.qml`): the
  stranded-lock check through `omarchy-hyprland-session-lock-stranded`
  (omacom/omarchy#15020), `currentlyLocked()` at every place a decision is made
  (#14978; it replaces the `freshLocked()` of the state-sync patch), and the
  `Commons` import alias (#14553).
- `lock-patch/howdy-lock-view-4.0.6.patch` (`LockView.qml`): `Commons.Color`
  instead of the bare `Color` singleton (needed for Qt 6.12),
  a plain-text status line, and the key auto-repeat guard (#7806), kept ahead of
  the fork's Escape-cancels-face branch.

These two patches are the ones that depend on the 4.0.6 shell (the stranded-lock
helper and the `Commons` alias).

### Following upstream 4.6

- `lock-patch/howdy-lock-wake-4.6.patch` (`Service.qml`): a `wake()` function on
  the `lock` IPC target. Since Omarchy 4.6 (omacom/omarchy#21163) opening the lid
  runs `omarchy-system-lid-open`, which calls `omarchy-shell lock wake` and only
  falls back to a bare `omarchy-system-wake` when the answer is not `ok`. The
  clone had no `wake()`, so the fallback lit the panel but the lock's blank
  timer never re-armed. With the patch the lock runs its own wake: the panel
  lights and blanks again after the usual run-up, as with the stock lock.

### Compatibility with Omarchy 4.6 and parity gaps

The overlay is certified against Omarchy 4.6.0 stable (the release the Surface
Laptop 7 runs) and checked against edge (the `omarchy-dev` pin of the ISO
pipeline and the head of `quattro`).
`tests/omarchy-compat.sh <omarchy-checkout>` applies the five patches to
nate8199's clone at `e5e5402` in a scratch directory and verifies what the
patched QML and shell code depend on: the `Commons` and `Ui` exports, the
`Color.lock.*` tokens, the `Border.surfaceSpec` signature, the `Button` and
`BorderSurface` properties, the helper binaries, the `omarchy-shell` `qs ipc`
fallback and its `Target not found.` mapping, the `clonedFrom` capability
inheritance and `addDisabled` in `PluginRegistry.qml`, and that the stock lock
manifest declares `authentication`. A stock lock whose hashes differ from
`LOCK_STOCK_*` only warns. CI runs it blocking against `v4.6.0` and the latest
`v4.6.x` tag, and weekly, advisory only, against the dev pin and `quattro`.

The clone is nate8199's fork of the stock lock screen, not the stock lock, and
it is behind it in a few places. Known parity gaps (the stock lock has these,
the clone does not):

- Fingerprint pacing.
- Video wallpaper.
- Translations and right-to-left layout.
- The 15 s blank timer after wake.
- The stock lock's own idle monitor (4.6), which blanks a lock lit by a bound
  key such as volume.
- The wrong-password shake and the shared desktop wallpaper cache (4.6).
- The IPC fast path: calls to the stock lock go through the shell socket
  (~5 ms), calls to the clone through `qs ipc` (~45 ms).
- Focus restore after a VT switch
  ([omacom/omarchy#17277](https://github.com/omacom/omarchy/issues/17277)): after
  coming back from a TTY the password field may not have focus; click the field.

The login hook (`lock auto`) also runs a health check. It first waits for the shell
(`omarchy-shell shell ping`, up to 90 s) and for the plugin scan to finish, then probes
`lock status` three times, 10 s apart. Only the answers `Target not found.` or `Function not found.`
count as dead; a timeout or a shell that is not ready is inconclusive and changes nothing.
If all three probes are dead and the session is not locked (`omarchy-hyprland-session-locked`
exits 1; exit 0 or 2 means locked or undetermined and it leaves things alone; logind `LockedHint`
is a secondary signal), it disables the plugin and notifies you: the stock lock screen is back,
or, if the disable did not take, how to disable it by hand. Every early return writes a line to
`journalctl --user -u omarchy-sl7-faceunlock-lock.service`. It never acts while the session is
locked. `lock status` also reports `stock-lock=`: whether Omarchy's own
`omarchy.lock` files still match the 4.6.0 hashes (informational: a difference means the
stock lock changed and the overlay should be rechecked with `tests/omarchy-compat.sh`).

After the package is installed or upgraded, on each Surface Laptop 7, while the
screen is unlocked:

1. `omarchy-sl7-faceunlock lock apply && omarchy-restart-shell`
2. Check the shell journal for QML errors from the plugin, for example
   `journalctl --user -b | grep -i 'nate.howdy-lock'`; there must be no
   `TypeError` lines.
3. Lock and unlock once, then `omarchy-shell lock status` must report
   `"locked":false`.

### Upgrades

The overlay sits in your home directory, so the package cannot refresh it. The
user unit `omarchy-sl7-faceunlock-lock.service` (enabled globally, runs at login
after `graphical-session.target`) runs `omarchy-sl7-faceunlock lock auto`: when
the shipped patches differ from the set last applied (a hash kept in
`~/.local/state/omarchy-sl7-faceunlock/lock-patchset`) it runs `lock apply`,
then `omarchy-shell -q shell rescanPlugins` and a notification asking for
`omarchy-restart-shell`. It does nothing while the screen is locked (or the
shell does not answer), and it never touches Omarchy's own files. By hand, while
unlocked:

```
omarchy-sl7-faceunlock lock apply
omarchy-restart-shell
omarchy-shell lock status   # after a lock and unlock: "locked":false
```

## Safety notes

- Face unlock is weaker than your password. It never replaces it: the
  password prompt is always the fallback.
- Face attempts go through pam_faillock (preauth, authfail, authsucc), so
  repeated non-matches lock the account out like repeated wrong passwords. A
  covered camera counts as a non-match.
- Each extra look slightly raises the false accept surface: keep the set small.
- Models are SFace embeddings in `/etc/howdy/models/<user>.dat` (0600,
  root-only, not encrypted). Enrolment never writes images. `Test
  recognition` shows a live window and saves nothing.
- Keep a root shell open (`sudo -i`) while changing PAM. Omarchy's root account
  usually has no password, so `su` will not rescue you.
- IR emitter: the bridge lights it (sensor strobe, led_mode flash, Windows'
  exposure and frame length, held by the kernel) only while a scan streams, at
  most 10 s per session, and sets `led_mode` back to none first when the stream
  ends. The app does not drive any LED. `IR_EMITTER=off` in
  `/etc/sl7-ir-bridge.conf` keeps it dark; dark rooms then fail with "too dark".

## Rollback and emergency off

In order of preference:

1. App: Disable all, or `omarchy-sl7-faceunlock --off` (runs
   `howdy disable 1` then removes every line we added; faces are kept).
2. Per stack: `omarchy-sl7-faceunlock auth disable sudo` (or polkit, lock).
   The result says whether the file is byte-identical to the original.
3. With sudo broken, from a root shell or `pkexec`:
   ```
   sed -i '/^# sl7-faceunlock BEGIN/,/^# sl7-faceunlock END/d' /etc/pam.d/sudo /etc/pam.d/polkit-1
   rm -f /etc/pam.d/omarchy-lock-face
   ```
4. Restore a backup: `cp -a /var/lib/sl7-faceunlock/backups/sudo.<timestamp>.bak /etc/pam.d/sudo`
   (as root).
5. `howdy disable 1` alone sends every pam_howdy call straight to the password.

`pacman -R omarchy-sl7-faceunlock` runs the same restore from its
`pre_remove` scriptlet. Per-user leftovers it cannot reach: the menu rows
(`omarchy-sl7-faceunlock --menu-remove`, run first) and the lock plugin
(`omarchy plugin remove nate.howdy-lock`).

### Locked out by the lock screen

UNVERIFIED: this runbook is inferred from the Omarchy commands and has not been
run on a locked-out machine. Read it before you need it.

The password path always works, even when the face button or the camera does
not: type your password in the field (click it first if it has no focus, see
the VT-switch gap above). If the lock screen itself is broken (blank,
unresponsive, no field), get to a shell on another VT (Ctrl+Alt+F3) or over
SSH, log in as your user, and:

1. Switch back to the stock lock screen:
   ```
   omarchy plugin disable nate.howdy-lock
   omarchy-restart-shell
   ```
2. If the shell does not come back, kill the shell and restart it:
   ```
   quickshell kill -p /usr/share/omarchy/shell --any-display
   omarchy-restart-shell
   ```
   From a TTY or over SSH, `omarchy-shell` recovers the Wayland display from
   the compositor socket by itself, so this works outside the session.

SSH or a TTY login is the safety net, so keep one reachable (enabled `sshd`, or
simply a second VT) before you test a new lock screen.

## Tests

`tests/run-tests.sh` runs everything that does not need the device, against
fixture copies in a temp directory: the PAM editors (idempotence, exact
restore, foreign lines, rollback, dry run), the JSONC menu merge, the CSV
parsing of `howdy list --plain`, argument validation of the root helper, the
CLI end to end with a fake `howdy`, and the lock overlay against a clone of
the plugin at `e5e5402` (set `SL7_TEST_NATE_REPO` to use a local clone, and
`SL7_REQUIRE_LOCK_TESTS=1`, as CI does, to count a skipped lock block as a
failure). Its lock block also proves `tests/omarchy-compat.sh` against the
fixture checkout in `tests/fixtures/omarchy-min`: it passes there and fails
when a token such as `Color.lock.borderError` is removed.
Hooks: `SL7_PAM_DIR`, `SL7_VENDOR_PAM_DIR`, `SL7_STATE_DIR`, `SL7_PAM_MODULE`,
`SL7_FAILLOCK_MODULE`, `SL7_BRIDGE_FOREIGN_FILE`, `SL7_LID_GATE`, `SL7_LID_STATE`, `SL7_CAMERA`, `SL7_SYSFS_ROOT`, `SL7_BUSCTL`, `SL7_BUSCTL_TIMEOUT`, `SL7_HOWDY_BIN`, `SL7_HOWDY_CONFIG`,
`SL7_MENU_FILE`, `SL7_PLUGIN_DIR`, `SL7_ASSUME_ROOT=1`, `SL7_NO_SYSTEMCTL=1`.
The hooks are ignored when running as root.
