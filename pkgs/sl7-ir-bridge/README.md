# sl7-ir-bridge

On-demand bridge from the Surface Laptop 7 IR camera (ST VD55G0 on the Qualcomm
CAMSS raw node) to a v4l2loopback device, so that howdy-next, `howdy add`, a
preview and anything else that speaks V4L2/OpenCV see one stable, correct GREY
camera. It is a small C program with direct V4L2 and media-controller ioctls
(no OpenCV, no libcamera, no v4l-utils at run time).

Why a bridge: the CAMSS node is multi-planar, its rows are 656 bytes apart for a
644 pixel wide frame (OpenCV's GREY path ignores the stride and shears the
picture), and it needs media links and pad formats set first.

## Pieces

| File | Purpose |
|---|---|
| `/usr/bin/sl7-ir-bridge` | the daemon and `--selftest` |
| `/usr/lib/systemd/system/sl7-ir-bridge.service` | started at boot, idle, sandboxed |
| `/usr/lib/modules-load.d/sl7-ir-bridge.conf` | loads `v4l2loopback` at boot |
| `/usr/lib/modprobe.d/sl7-ir-bridge.conf` | `devices=1 video_nr=42 card_label="SL7 IR Camera" exclusive_caps=1 max_buffers=4` (override in `/etc/modprobe.d/`) |
| `/usr/lib/udev/rules.d/71-sl7-ir-bridge.rules` | `/dev/v4l/by-id/sl7-ir-camera`, group `video`, mode 0660, `uaccess`; on linux-omarchy the `vd55g0` sensor's `power/autosuspend_delay_ms` = 5000 (see "Quick restarts on vd55g0") |
| `/etc/sl7-ir-bridge.conf` | `IR_EMITTER=on` (default; `off` keeps the emitter dark), optional gains and timing settings |

The `v4l2loopback` module (0.15.4, GPL-2.0-or-later) comes from `linux-sl7`
7.2.8-10 or later, which builds it out of tree against its own tree and installs
it as `extra/v4l2loopback.ko`. It is not in mainline. Do not install ALARM's
`v4l2loopback-dkms` next to it. On Omarchy's own kernel it comes from
`linux-omarchy-v4l2loopback` (Omarchy's prebuilt module, `extramodules/`), which
the options above configure the same way.

Point howdy-next at `/dev/v4l/by-id/sl7-ir-camera` (it accepts `/dev/video*`,
`/dev/v4l/by-id/*` and `/dev/v4l/by-path/*`).

## How it works

1. At start the daemon finds the loopback by its card name (`SL7 IR Camera`,
   never by number), sets GREY 644x604 (tight, stride 644, 35 fps) on its output
   side, subscribes to v4l2loopback's `V4L2_EVENT_PRI_CLIENT_USAGE` event (type
   0x10E00001, `count` in the payload) and writes one black frame. That first
   write makes it the single long-lived writer: the format lives as long as the
   daemon, and the node announces itself as a capture device. Nothing touches
   the camera yet; the sensor is off.
2. v4l2loopback queues that event when a consumer starts or stops streaming
   (capture STREAMON, STREAMOFF, close), not on plain open, so device
   enumeration by PipeWire or a browser does not wake the sensor. In 0.15.4 only
   one capture client can stream at a time (a second one gets `EBUSY`), so the
   count is effectively 0 or 1.
3. Count 1: the daemon opens the CAMSS media device (the one whose driver is
   `qcom-camss`), reads the topology, finds the path `vd55g* -> msm_csiphy ->
   msm_csid1 -> msm_vfe1_rdi0 -> video node` by entity name (the CSID and VFE are
   `IR_CSID` / `IR_VFE_RDI`, see below), enables the links on
   that path (only those not already enabled), sets `Y8_1X8` 644x604 on every pad
   of the path, sets GREY 644x604 on the video node (reading back the stride, 656
   today), maps 4 buffers and starts streaming. It never resets the media graph
   (`media-ctl -r`), so an RGB call on the same media device is unaffected, and
   the video node number is found by entity name every time.
4. Each frame is repacked to a tight 644x604 and written to the loopback with a
   single `write()`. Incomplete or error-flagged frames are dropped and counted.
5. Count 0: after a grace period (500 ms, `IR_STOP_GRACE_MS`) the daemon stops
   the CAMSS stream, closes the media and video nodes, disables the links it
   enabled, and writes a black frame. A new reader of a v4l2loopback device first
   gets the newest frame in the buffer, so the black frame stops a stale face
   from being replayed.
6. One log line per session start and end (journal: `journalctl -u
   sl7-ir-bridge`), for example `session end (consumer stopped): 312 frames in
   9.0 s (34.7 fps), 0 dropped`.

CAMSS route: libcamera's simple pipeline wires the RGB camera through the first
route it finds (`msm_csiphy4 -> msm_csid0 -> msm_vfe0_rdi0`, `/dev/video2`) and
keeps those links and nodes open while the desktop session runs. A CSID sink
accepts one enabled source link, so the IR camera cannot share `msm_csid0`:
enabling `msm_csiphy0 -> msm_csid0` fails with EBUSY and face unlock times out.
The bridge therefore defaults to `msm_csiphy0 -> msm_csid1 -> msm_vfe1_rdi0`
(`/dev/video6` on the SL7 today; always resolved by entity name, never by
number). csid0/vfe0 and csid1/vfe1 are the FULL CAMSS blocks; csid2 and up and
vfe2 and up are LITE blocks. On this CAMSS a CSID hands its buffer-done
interrupt to the VFE with the same index (and a VFE asks the CSID with its own
index for register updates), so only matched pairs, `msm_csidN -> msm_vfeN_rdi0`,
can deliver frames: a crossed pair such as `msm_csid2 -> msm_vfe1_rdi0` or
`msm_csid1 -> msm_vfe3_rdi0` sets up fine and stays dark. Verified on the SL7
(0.1.0-5): the lite route `msm_csid2 -> msm_vfe2_rdi0` sets up without error but
delivers 0 frames, while `msm_csid1 -> msm_vfe1_rdi0` streams at 18.6 fps with
lit frames. Automatic selection therefore tries csid1/vfe1 first, then the
other full pair (csid0/vfe0) only if free, and the lite pairs last as a last
resort; crossed pairs are never candidates (since 0.1.0-14).
`IR_CSID` and `IR_VFE_RDI` in `/etc/sl7-ir-bridge.conf` change the preferred
route (used as given, crossed or not). The bridge touches only links on its own
path (sources `msm_csiphy0`, its CSID and its RDI); it never changes anything
involving `msm_csiphy4` or another camera's CSID/VFE. Before every session (and
at start up) it releases links left enabled on that path: links from
`msm_csiphy0`, the CSID -> VFE links of a CSID it feeds, and those of the
configured CSID while nothing else feeds its sink (a dead leftover that would
otherwise make the configured route look taken). A link that is in use stays.
If the configured CSID sink or RDI is then still enabled for another source
(libcamera moved, or the setting was changed), it picks the next free pair in
that order and logs `IR route: ...` with the link that is in the way.
No-frame retry: if a route sets up but delivers no frame within 2 s (or the
session ends with 0 frames after 1.5 s or more), the bridge logs a diagnosis
(the CSIPHY, CSID and VFE interrupt counts during the session, the enabled
links around the IR path, and which processes hold its nodes; at INFO for the
first 5 per run) and retries the same route 0.5 s later. Only after 3 such
sessions in a row is the route set aside, for 5 minutes, and the next session
uses the next candidate; a frame clears the count. If every candidate is set
aside, the configured route is used again. A no-frame session in which the CSID
raised at most 4 interrupts (nothing came from the sensor) on a route that has
delivered frames earlier in this daemon run is not counted (since 0.1.0-15): the
sensor is at fault, not the route, and another route would not help. The
journal says `the sensor sent nothing (N CSID interrupts) on a route that
delivered frames earlier; not counted against the route`. Sessions that deliver frames are not
affected. After an update and a reboot, `media-ctl -p` shows the IR sensor on
`msm_csid1` / `msm_vfe1_rdi0` and the RGB camera on `msm_csid0` /
`msm_vfe0_rdi0`; the journal has no EBUSY.

Session cap: one CAMSS streaming session lasts at most 10 s (`IR_SESSION_MAX_MS`,
clamped to 10000). After that the bridge stops the stream, logs it, and waits for
a fresh consumer start (the consumer closes the device and opens it again) before
streaming again. This is a safety budget for the emitter work and also bounds the
sensor's on time.

Failures: if the CAMSS setup or start fails the bridge tears down what it had set up
(links, buffers, `led_mode`), logs the reason once and retries after 5 s, then 10 s, then
every 20 s while a consumer is waiting (a fresh consumer start retries at once); no frames
arrive and the consumer times out (no fake frames are sent). Enabling a media link can fail
with `EBUSY` while a stream still runs through the IR path (a test tool, or a consumer that was
killed and whose pipeline the kernel is still stopping): the bridge waits up to 2 s for it,
then releases the links it enabled and retries later instead of looping. When the daemon
starts it releases IR path links that a killed predecessor left enabled (links in use stay). If no frame arrives for 2 s (first; 0.3 s
for the quick attempts on `vd55g0`, below) or 1.5 s (later) the session is stopped. If the loopback disappears the daemon exits and
systemd restarts it.

## Quick restarts on vd55g0

On linux-omarchy (Omarchy's own `vd55g0` driver) an IR start intermittently delivers nothing:
the strobe lights, but the CSID raises about 0 interrupts, and the same route streams fine on
the next start. The driver's runtime PM (1 s autosuspend, the sensor not held in reset when
powered off) makes most starts cold, and a cold start often fails; the fix belongs in the
kernel driver. A good start has its first frame 3 to 5 ms after STREAMON. With the 2 s
first-frame timeout a failed start used half of howdy-next's 4 s before the retry, and face
unlock timed out.

From 0.1.0-15, when the sensor node is bound to the i2c driver `vd55g0` (`ir_sensor_is_vd55g0()`,
a name check only; the trust decision is still the gate's), the first 4 sessions of a
consumer start wait 300 ms for the first frame (60 times the 5 ms of a good start, 10 frame
periods at Windows' 36 fps). A session that gets nothing in that time is stopped through the
normal path (emitter dark first, STREAMOFF, links released, black frame) and started again
150 ms after STREAMOFF, within the same consumer session, through the full start path again
(gate, emitter settings, STREAMON). The journal shows `no first frame within 300 ms
(msm_csid1: N interrupts, nothing from the sensor), quick attempt K of 4; restarting the
sensor in 150 ms`. Quick attempts are made only while the attempt ends within 2.5 s of the
consumer start; after that, or after 4 of them, the next session waits the full 2 s and is
counted against the route as before. Quick attempts are never counted against the route.
The emitter is lit only while a quick attempt streams, at most 300 ms each (at most 1.2 s per
consumer start, less than the single 2 s no-frame session of before); the 10 s session cap
and the `led_mode` handling are unchanged. linux-sl7's `vd55g` and the DKMS `vd55g` keep the
2 s timeout: their first-frame latency has not been measured for this, and linux-sl7 must
behave as before.

The package's udev rule also sets the `vd55g0` i2c device's `power/autosuspend_delay_ms` to
5000 (the driver's default is 1000; linux-sl7's `vd55g` uses 4000). It matches `DRIVER=="vd55g0"`
only, so it never applies on linux-sl7 or with the DKMS driver, and it writes only that
runtime PM attribute: no device node, owner, group, mode or tag changes (a permission rule
on the IR subdev once hid every camera from libcamera, see "Known limits"). Trade-off: the
sensor stays powered, not streaming and with the emitter off, for 5 s instead of 1 s after
each session, so quick restarts and back-to-back scans (howdy retries, the lock screen) find
it warm; it costs the sensor's standby power for those extra seconds, and a system sleep
that starts within 5 s of a scan finds the sensor still runtime-active, as it would within
4 s on linux-sl7 (the bridge stops the stream on `PrepareForSleep` either way). It does not
help the first scan after a longer idle, which is still a cold start; the quick restarts
cover that. To go back to 1 s until the next boot: `echo 1000 | sudo tee
/sys/bus/i2c/drivers/vd55g0/*-*/power/autosuspend_delay_ms` (masking the rule file would
also drop the loopback's symlink and access).

## Foreign writer on the loopback

If opening the loopback, or setting its GREY format, fails with `EBUSY`, another process holds
the node the bridge must write to and could be feeding the consumers (howdy, the lock screen)
frames of its own. The bridge logs `foreign writer on the IR camera`, one `loopback holder: pid
P (name) uid U holds /dev/videoN (read/write)` line per process that has the node open
(`/proc/<pid>/fd` scan; readers show up too, the access mode is the descriptor's), writes
`/run/sl7-ir-bridge/foreign-writer` in the same format as the `ebusy` file, and exits (systemd
restarts it; the unit keeps its runtime directory across restarts, so the flag stays while the
condition lasts). A successful start removes the file. `sl7-doctor` and `omarchy-sl7-faceunlock
status` show it in red as "foreign writer on the IR camera".

## Stuck in EBUSY

If session starts keep failing with `EBUSY` (the bridge cannot enable the IR path links
because another process holds the path), the bridge notes the first failure and, once the
failures span 30 s (`BUSY_REPORT_MS`), does three things, once per episode:

- logs `the IR path has been busy for N s` and one `busy holder: pid P (name) uid U holds
  /dev/videoN (IR video node)` line per process that has the IR video node, the IR sensor or
  CSID/VFE subdevs, or the CAMSS media device open (found by scanning `/proc/<pid>/fd`; the media
  device is shared with the RGB camera, so a camera application shows up there legitimately),
  or a note that no process holds it (a stream whose owner is gone) or that some processes could
  not be inspected;
- logs the fix: `systemctl --user restart pipewire wireplumber`, then `sudo systemctl restart
  sl7-ir-bridge`;
- writes `/run/sl7-ir-bridge/ebusy` (`since=<unix time>`, `holders=<n>`, then the holder lines)
  for `sl7-doctor` and `omarchy-sl7-faceunlock status`.

The file is removed at the next successful session, when a start fails for another reason, or
when the service stops (it lives in the unit's `RuntimeDirectory`). The retries only happen while
a consumer is waiting, so after the holder is gone the flag stays until the next face scan.

## Self test

```
sl7-ir-bridge --selftest [-n 30] [-d /dev/v4l/by-id/sl7-ir-camera]
```

Streams N frames from the loopback as a normal consumer (so it wakes the sensor
through the bridge) and prints the time to the first frame, fps and mean
brightness. No images are saved. The first frame it receives is the bridge's idle
black frame and is not counted. Exit status 0 pass, 1 failure, 3 frames received
but all black (a dark scene while the emitter is not working yet).

## IR emitter

The IR emitter is lit by the sensor's GPIO 1 strobe alone (emitter plan, stage C): it is high for
the whole exposure of every frame while the sensor's `led_mode` control is not off. The PMIC flash
is not in the path, so the only safety control is the strobe duration (the exposure) and how
often it repeats (the frame length). The kernel (`linux-sl7` 7.2.8-22, patch 0098; `linux-omarchy`
7.3.6-29, Omarchy patch 3006 in its `vd55g0`) holds both to what Windows Hello programs whenever
`led_mode` is not off, whatever user space asks:

| | Windows | Source |
|---|---|---|
| exposure | 100 lines = 1.59 ms (manual exposure, `0x044c` = 2, `0x044e` = 100) | Windows sensor module file, regSetting 37 |
| frame length | 1750 lines = 27.8 ms = 36 fps (`0x0458/9`) | same |
| strobe duty | 5.7 % | derived |

With `IR_EMITTER=on` (the default in `/etc/sl7-ir-bridge.conf`) every session does, in
`ir_emitter.c`:

- before STREAMON (the strobe configuration latches when the stream starts): vblank = 1750 -
  604, auto exposure to manual, exposure 100, analogue gain 24 from the shipped config (driver
  default 19; Windows' init writes no gain register; 24 gave faster face matches on the SL7) and
  digital gain at the driver default (`IR_GAIN_ANALOG` and `IR_GAIN_DIGITAL` override), then
  `led_mode` = flash. The values are read back; if the sensor does not report exposure <= 100 and
  frame length >= 1750 with manual exposure, or `led_mode` does not read back flash, the session
  runs unlit. A kernel without the `led_mode` control (older than 7.2.8-22, or
  `vd55g.illuminator=0`) also runs unlit, with a warning.
- before STREAMOFF: `led_mode` = none, so the emitter goes dark before the stream and the sensor
  stop; also on every error path and at shutdown.

`IR_EMITTER=off` keeps the emitter dark and sets `led_mode` to none before every session, so a
state left by another tool cannot light it. The journal shows `emitter ON: led_mode=flash
exposure=100 lines ...` per session and the kernel logs `IR strobe timing: ...` at stream start.
While `/run/sl7-ir-bridge.hands-off` exists and is younger than two minutes the bridge neither sets
nor clears `led_mode` (the stage C test tool of omarchy-surface-sl7 uses it so its own
`led_mode` is not overridden; the kernel limits still apply).
The emitter is lit only while the bridge streams, which is only while a consumer is reading, for
at most 10 s per session.

### Bound-driver gate (fails closed)

The timing above is held by the driver, so the bridge only lights the emitter behind a driver
that does. In `session_start()`, before anything is armed or streamed, `ir_emitter_gate()`
requires one of two chains, in full (all through sysfs, `ir_trust.c`):

- **linux-omarchy's own `vd55g0`, at a reviewed source.** The sensor subdev node's
  `device/driver` is the i2c driver `vd55g0`, that driver's `module` link is the module `vd55g0`,
  and `/sys/module/vd55g0/srcversion` is listed in `IR_VD55G0_TRUSTED_SRCVERSIONS`
  (`ir_trust.h`). The srcversion is the MD4 of the module's own source files, which
  linux-omarchy exposes (`CONFIG_MODULE_SRCVERSION_ALL=y`): a kernel update that keeps the
  driver's source keeps it, and any change to the source changes it, so the bridge refuses a
  `vd55g0` whose strobe limits nobody has read. The list holds
  `D8D774DA3503A5F69364596`, the `vd55g0` of `linux-omarchy` 7.3.6-29 (Omarchy patches 2167,
  2168 and 3006: exposure manual and at most 100 lines and a frame of at least 1750 lines while
  `led_mode` is on, limits written before the strobe at stream start and mid-stream, and given
  up only once the strobe is known to be off). Adding an entry is a review of the new source
  against those points, not a version bump.
- **The safety-revised `vd55g` of `omarchy-sl7-camera-dkms`.** The driver is the i2c driver
  `vd55g`, its module is `vd55g`, and `/sys/module/vd55g/parameters/omarchy_sl7_ir_safety`
  exists, is an integer and is at least 1 (a missing, unreadable or malformed file fails).

`vd55g1`, a `vd55g0` or `vd55g` of another module, one without its module link (built in), a
driver on another bus, or an unbound node fails.

If the check fails the session is refused: `led_mode` is never touched, the journal says
`IR sensor ...: <reason>; emitter not armed, IR session refused`, and
`/run/sl7-ir-bridge/untrusted-driver` holds `since=` and `reason=` (`sl7-doctor` warns on it; the
file is removed when a session passes the gate and when the bridge starts). Face unlock then
falls back to the password, as with any IR failure. The refusal is retried with the usual back-off.

**linux-sl7 is the one explicit exception.** Its own `vd55g` has the timing caps (patch 0098)
but not the revision parameter, and the bridge has always run on it as is. The gate recognises it
by `/usr/lib/modules/<uname -r>/pkgbase` containing exactly `linux-sl7` (the same file
`sl7-doctor` uses for "running kernel is linux-sl7"). If that file is readable its content is
final: anything but `linux-sl7` means the gate applies. If it cannot be opened (missing, or
hidden by a sandbox), the utsname release is the fallback, and only its exact linux-sl7 form
counts: `<version>-<pkgrel>-sl7-ARCH`, e.g. `7.2.15-31-sl7-ARCH` (`ir_release_is_linux_sl7()`).
Anything else means the gate applies. On linux-sl7 the driver is not checked and behaviour is
as before. A refusal logs why the kernel was not recognised, e.g. `kernel not recognised as
linux-sl7 (pkgbase /usr/lib/modules/.../pkgbase unreadable (No such file or directory) and
release ... is not linux-sl7's form)`.

pkgrel 10 regression, fixed in 11: the unit had `ProtectKernelModules=yes`, which makes
`/usr/lib/modules` inaccessible inside the service, so `pkgbase` could not be read, linux-sl7 was
not recognised and the gate refused the session on linux-sl7 ("vd55g has no
omarchy_sl7_ir_safety parameter ... IR session refused"). The unit now has
`ProtectKernelModules=no` (modules cannot be loaded anyway: no `CAP_SYS_MODULE`, and `@privileged`
is filtered), the release fallback is in place, and `test_unit.sh` (run by `make check`) fails if
a sandbox directive hides a path the bridge reads.

The gate does not cover only the line that writes `led_mode`. Whatever happens after it also
fails closed, on every kernel including linux-sl7:

- the sensor node not opening refuses the session (a flash latched by an earlier tool could
  otherwise stream while the log says "unlit");
- every path that runs unlit (settings not applied, timing read back wrong, no `vblank`
  control, `IR_EMITTER=off`) writes `led_mode=none` and checks it, including the read-back; if
  that cannot be confirmed the session is refused and the error is logged;
- while `/run/sl7-ir-bridge.hands-off` is fresh the bridge still leaves `led_mode` alone, but
  the gate has already run, so a non-linux-sl7 kernel needs the trusted driver even then.

`make check` runs `test_trust.c`, which builds fixture sysfs and modules trees in a temporary
directory (trusted, revision 0, malformed or missing parameter, `vd55g0` at the reviewed and at
other or malformed srcversions or without one, wrong module, no module link, another bus,
unbound, dangling link, and the `pkgbase` cases for linux-sl7, including an unreadable `pkgbase`
with the release fallback).

Laptop validation (linux-sl7 must behave exactly as before). One command at a time; the first
four only read:

1. `cat /usr/lib/modules/$(uname -r)/pkgbase` prints `linux-sl7`.
2. `readlink /sys/class/video4linux/v4l-subdevN/device/driver` (N: the sensor subdev:
   `for d in /sys/class/video4linux/v4l-subdev*; do echo "$d $(cat $d/name)"; done`, the
   `vd55g0 ...` one) prints a path ending `.../bus/i2c/drivers/vd55g`.
3. `ls /sys/module/vd55g/parameters/` (linux-sl7: no `omarchy_sl7_ir_safety`, which is expected
   there; with the camera DKMS: it is there and `cat` prints 1).
4. `ls /run/sl7-ir-bridge/` shows no `untrusted-driver`.
5. Update the package, `sudo systemctl restart sl7-ir-bridge`, then
   `journalctl -u sl7-ir-bridge -b -n 30`: no `IR session refused`, then a face unlock and a
   `v4l2-ctl` read of the IR loopback (`v4l2-ctl -d /dev/v4l/by-id/sl7-ir-camera --stream-mmap
   --stream-count=5 --stream-to=/dev/null`) show `emitter ON` as before.
6. On a non-linux-sl7 kernel whose `vd55g` lacks the revision (an old DKMS build) expect the
   `IR session refused` line and the state file instead of `emitter ON`. The state file clears
   itself on the next session that passes the gate.
7. On `linux-omarchy` with `omarchy-sl7-dtbs`: step 2 prints a path ending
   `.../bus/i2c/drivers/vd55g0`, `cat /sys/module/vd55g0/srcversion` prints
   `D8D774DA3503A5F69364596`, and the journal shows `emitter gate: sensor bound to
   linux-omarchy's vd55g0, reviewed source` and then `emitter ON`. The kernel logs
   `IR strobe limited to 100 exposure lines in N` at stream start, N (the frame length) at
   least 1750.

## System sleep

The `vd55g` driver has no system-sleep PM ops, so the sensor must not be streaming when the
laptop suspends or hibernates. On 2026-12-04 a `systemctl hibernate` went wrong that way: the
lock screen shown before sleep started a face unlock, the bridge started a session 6 s after
the hibernate request (while `omarchy-qualcomm-hibernate.service` spent 34 s unloading Wi-Fi
and the DSPs), the sensor streamed into hibernation, and after resume the machine hung, lost
Wi-Fi and crashed. Plain suspend (s2idle) has the same exposure.

From package release 12 the bridge watches logind on the system bus (sd-bus, `libsystemd`):

1. At start it subscribes to `PrepareForSleep` and takes a logind delay inhibitor (what
   `sleep`, who `sl7-ir-bridge`, why `stop the IR camera before sleep`, mode `delay`).
   `systemd-inhibit --list` shows it.
2. `PrepareForSleep(true)`: it stops the active session through the normal stop path
   (emitter dark, CAMSS stream off, sensor released, black frame), from then on refuses new
   sessions (a consumer that opens the loopback gets no frames and the sensor stays off), and
   releases the inhibitor so logind goes on. logind waits at most `InhibitDelayMaxSec` (5 s by
   default); the stop is one session stop, normally well under a second. The journal shows
   `sleep: stopped session in N ms` (or `sleep: no session active`), then `sleep: delay
   inhibitor released N ms after PrepareForSleep`, and at most one `sleep: a consumer wants
   frames, session refused until resume` per sleep.
3. `PrepareForSleep(false)` (after resume, or a sleep that failed): sessions are allowed again,
   the inhibitor is re-taken (`resume: sessions allowed again, delay inhibitor re-taken`), and
   the loopback client count is read again so a consumer that is still streaming gets a
   session.
4. Started while logind is already preparing for sleep (its `PreparingForSleep` property): it
   starts in the sleeping state and takes the inhibitor after resume.

No system bus or no logind: the bridge logs `sleep: no system bus or logind; running without
sleep protection` once and works as before. That is fail open on purpose: the risk is only
during sleep, while refusing sessions without a bus would break face unlock on every boot
where the bus is late or missing. If the bus connection drops later, the bridge reconnects
once and otherwise drops the inhibitor and runs the same way. If logind refuses the inhibitor
(it asks polkit, `org.freedesktop.login1.inhibit-delay-sleep`, allowed for everyone by
default), sessions are still stopped on `PrepareForSleep(true)`, only logind does not wait for
it; the warning is logged once.

The state machine is in `ir_sleep.c` (unit tested with a fake bus, `test_sleep.c`), the
sd-bus layer in `ir_logind.c`.

## Sandbox

Root with only `CAP_SYS_PTRACE` and `CAP_DAC_READ_SEARCH` (to read other users' `/proc/<pid>/fd`
for the EBUSY report; the syscall filter still has no `ptrace`, and `open_by_handle_at` is denied),
`NoNewPrivileges`, `DevicePolicy=closed` with
`DeviceAllow` for `char-media` and `char-video4linux` only, `ProtectSystem=strict`,
`ProtectHome`, `PrivateTmp`, `PrivateNetwork`, the kernel and clock protections (except
`ProtectKernelModules`, which would hide `/usr/lib/modules`, see the gate above),
`MemoryDenyWriteExecute`, a `@system-service` syscall filter without `@privileged`
and `@resources`, `RestrictAddressFamilies=AF_UNIX` (the journal and the system bus socket
`/run/dbus/system_bus_socket`, which works under `PrivateNetwork` and `ProtectSystem=strict`:
it is a path socket, and `connect()` needs no writable mount), `MemoryMax=64M`, and a
`RuntimeDirectory` (`/run/sl7-ir-bridge`) for the EBUSY
flag file. `ProtectProc=invisible` is gone (it hid the processes it must inspect). `systemd-analyze
security` was 1.1 OK before these changes; not re-measured.
It restarts on failure with no start limit.

## Known limits

- One consumer at a time (v4l2loopback 0.15.4 gives the capture side to one
  client). A second one fails at `REQBUFS` with `EBUSY`.
- The client-usage event has one queue slot; if a consumer closes and reopens
  within a single wake-up the 0 can be coalesced away. After a session cap the
  bridge asks v4l2loopback for the client count again every second (a new
  subscription with SEND_INITIAL), so a consumer that went away abruptly does not
  leave the bridge waiting.
- The `vd55g` sensor subdevice stays accessible to the seat user. A udev rule that made it
  root-only (`72-sl7-ir-bridge-sensor.rules`, package release 8 and 9) was tried and removed: libcamera
  runs as the user and opens every subdevice of the shared `qcom-camss` media device, so with
  the node root-only it logged `Device node /dev/v4l-subdevN can't be accessed: Permission
  denied` and `Failed to populate media device /dev/media0 (qcom-camss), skipping`, and `cam
  -l` listed no camera. Any rule that blocks the user blocks libcamera while the IR sensor
  shares that media device with the front camera. A seat-user process can therefore still
  set `led_mode`, which is sticky in the kernel driver: after a bridge crash it stays at flash
  until the next session or `IR_EMITTER=off` clears it. The mitigations are the driver (the
  timing caps, and the safety revision of `omarchy-sl7-camera-dkms` that fails closed), the
  bound-driver gate above, and a future libcamera patch that skips the IR subdevice before
  opening it. A laptop that masked the rule with a symlink
  `/etc/udev/rules.d/72-sl7-ir-bridge-sensor.rules` to `/dev/null` can delete that symlink
  after upgrading to release 10 (`sudo rm /etc/udev/rules.d/72-sl7-ir-bridge-sensor.rules`,
  then `sudo udevadm control --reload`); pacman removes the packaged rule itself.
- PipeWire and browsers must not hold the IR path or the loopback. `libcamera-sl7`
  0.7.2-4.3 no longer registers the IR sensor, and `omarchy-surface-sl7` ships a
  WirePlumber drop-in that hides the `qcom-camss` video nodes and "SL7 IR Camera" from
  PipeWire (see "Stuck in EBUSY" below). Chromium's own V4L2 enumeration (without the
  PipeWire camera flag) can still list the loopback.
- Lit frames at Windows' 100 line exposure are dim (stage C: mean 20 of 255, p99 38 at
  default gain). The face detector thresholds in omarchy-sl7-faceunlock are set for that.
- Unit tested (`make check`): the repacking logic, the bound-driver gate, the `vd55g0`
  check and the quick-restart timeouts and budget, the silent-sensor exemption, the system sleep
  state machine (fake bus), and the unit's sandbox against the paths and the system bus the
  bridge needs (`test_unit.sh`). The sd-bus layer itself is exercised only on the laptop.

## Build

```
make            # sl7-ir-bridge
make check      # unit tests: repacking, driver gate, sleep state machine, unit sandbox
```
