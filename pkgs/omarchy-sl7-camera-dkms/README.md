# omarchy-sl7-camera-dkms

DKMS modules for the Surface Laptop 7 cameras on **Omarchy's own kernel**
(`linux-omarchy`). This is step 4a.1 of the convergence plan: the modules only.

| Module | What | Source |
|---|---|---|
| `vd55g` | Driver for the infrared sensor (ST VD55G0). Binds only the private compatible `omarchy-sl7,vd55g0-ir`. | linux-sl7's vd55g driver (`PROVENANCE`), plus `sl7cam-0001` to `sl7cam-0006` |
| `ov02c10` | Front camera driver with a 12 MHz clock and a 250 MHz link (30 fps instead of 18.8). | Mainline v7.3.6, Omarchy 2935, linux-sl7 0099 rebased, `sl7cam-0002` |

It also ships the `vd55g0-cut1.bin` and `vd55g0-cut2.bin` sensor firmware (the same
files and path as linux-sl7) and `/usr/lib/modprobe.d/omarchy-sl7-camera.conf`, which
blacklists the stock `vd55g0` and `vd55g1`.

**It is opt-in and inert.**

- No package in this repository depends on it, recommends it or installs it, and
  `scripts/fast-check.sh` fails if one ever does.
- `dkms.conf` sets `BUILD_EXCLUSIVE_KERNEL="-omarchy$"` and
  `BUILD_EXCLUSIVE_ARCH="^aarch64$"`: DKMS builds nothing for a kernel that is not an
  `-omarchy` release, so linux-sl7's in-tree modules are never overridden.
- The package conflicts with linux-sl7 (it ships the same firmware files).
- There is **no boot hook, no device-tree switching and no `uki.conf` change** here.
  Nothing in the package changes which device tree boots. Until a device tree names
  `omarchy-sl7,vd55g0-ir`, `vd55g` never binds, and `ov02c10` runs at 19.2 MHz exactly
  as the stock driver does (patch 0099: "Behaviour with a 19.2 MHz clock is unchanged").

## Emitter safety

The stock vd55g0 driver of Omarchy's kernel has none of linux-sl7's strobe lockout and
would take a strobe output from the `st,leds` property. So this `vd55g`:

- binds only `omarchy-sl7,vd55g0-ir` (no ST compatible, no ACPI id), so no alias of the
  module names an ST device and a stock device tree can never reach its strobe code;
- reads the strobe GPIO from the private property `omarchy-sl7,strobe-gpio` and never
  reads `st,leds`;
- holds the strobe to the Windows timing limits of linux-sl7's 0098 (exposure at most
  100 lines, frame length at least 1750) whenever `led_mode` is not none.

The `illuminator` module parameter **defaults to on** (`illuminator=1`). It is a kill
switch, not a gate: `options vd55g illuminator=0` removes the strobe pin and the
`led_mode` control, and with it set the property is not even read. Nothing in this
package sets it. The gates between the emitter and a process that wants it lit are, in
order: the device tree (a tree that names the private compatible and the property), the
`led_mode=flash` control (no torch mode exists), and the timing limits below. The
subdev node `/dev/v4l-subdev*` is not restricted by this package, so any process of the
seat user can arm the strobe within those limits (review finding F5, open).

The safety work on top of the linux-sl7 snapshot is `sl7cam-0003` to `sl7cam-0006`. They
are not run on hardware yet (see "Not yet validated").

| Patch | What it does |
|---|---|
| `0003` | The limits follow the committed `led_mode`, not the pending value of the control (which `VIDIOC_TRY_EXT_CTRLS` leaves dirty). `3A_LOCK` and `EXPOSURE_AUTO=auto` cannot put the sensor back into auto exposure while armed. |
| `0004` | The control handler is initialized before it becomes the subdev state lock (the two were different mutexes). |
| `0005` | The strobe pin goes to input and the sensor stops at stream end, on a failed start, on system suspend and at shutdown; on an error the sensor is powered off at once, not after the 4 s autosuspend. `led_mode` is none again when a stream ends. |
| `0006` | A failed firmware patch fails the probe and every power-on. `illuminator=0` returns before the strobe property is read. `mclk_index`/`mclk_hz` are read-only. The timing log says its times are nominal. The safety revision (below). |

### Safety revision: the contract for the bridge and the hook (4a.2, 4a.3)

`vd55g` carries a safety revision of its strobe path, currently **1**:

- `modinfo -F omarchy_sl7_ir_safety vd55g` (the module file on disk: the boot hook,
  `sl7-doctor`, an image build check);
- `/sys/module/vd55g/parameters/omarchy_sl7_ir_safety` (read-only, mode 0444: the module
  that is loaded now).

Whatever arms the emitter (the `sl7-ir-bridge`) must read the sysfs parameter before it
writes `led_mode`, and must not light the emitter if the file is missing, unreadable, not
an integer, or lower than the revision it was written for. A module without the file has
none of the revision-1 behaviour (a stock or linux-sl7 `vd55g`, or an older build of this
package). The hook's `why_not` must require the module on disk to carry the revision as
well. Gate the session start itself (before the stream starts), not only the line that
writes `led_mode`: a session that does not reach that line still streams with whatever
`led_mode` is latched. The revision is raised only when the strobe safety behaviour
changes in a way a consumer has to require; the number is defined by
`VD55G_IR_SAFETY_REV` in the driver, and revision 1 is listed above it.

### The first boot of the variant tree: `illuminator=0`

The timing the driver logs as `IR strobe timing` is **nominal**: it comes from the pixel
clock the driver derives (151.2 MHz for the 378 MHz link), and it was never measured. The
lit IR stream measured 18.6 fps on the laptop under linux-sl7, which is about half of
the 36 fps that clock gives, so the real pulse may be about twice the logged one (review
finding F4, open). The driver does not guess a corrected clock, and the timing arithmetic
is unchanged.

So the first boot of the variant tree must have the strobe off:
`options vd55g illuminator=0`. Stream the sensor unlit, compare the measured frame period
with the `clock tree:` log line, and settle the clock before any lit session.

### Module parameters

`mclk_index` and `mclk_hz` (the MCLK hack of linux-sl7's 0042) are read-only (0444): the
strobe limits are scaled by the clock they select. Pass them as module options
(`options vd55g mclk_index=1`) and reload the module. `sl7-ir-probe --sweep-mclk`, which
writes them at run time, does not work on this module.

### Not yet validated

Nothing in `sl7cam-0003` to `sl7cam-0006` has been run on hardware, and CI only proves
that the modules compile and load their metadata. The locking change (0004) in particular
needs a run on the laptop before the variant tree is activated.

## Layout

```
/usr/src/omarchy-sl7-camera-<pkgver>.<pkgrel>/
  dkms.conf  Makefile
  vd55g.c  vd55g-fw.h  ov02c10.c        (patched at package build time)
```

`ov02c10.c` is the upstream file fetched at the pinned tag with Omarchy's patch and ours
applied at `--fuzz=0` (`prepare()` in the PKGBUILD); `vd55g.c` is a vendored snapshot,
with `sl7cam-*` applied. Both modules carry `MODULE_INFO(omarchy_sl7_camera, <version>)`;
`vd55g` also carries `MODULE_INFO(omarchy_sl7_ir_safety, <revision>)`.

## Checks

- `scripts/fast-check.sh`: trailing whitespace, `dkms.conf`, PKGBUILD sources and sums,
  the `vd55g` of_match table (private compatible only), the snapshot against
  `PROVENANCE`, the safety invariants of the strobe path in the patched driver (committed
  `led_mode`, handler before `state_lock`, quench and sleep paths, fail-closed boot,
  read-only parameters, the safety revision), nothing else in the repository refers to the
  package.
- `scripts/ci-build.sh`: the container build CI runs. makepkg; both modules compiled
  against the current edge `linux-omarchy-headers`; `pacman -U` so the real DKMS alpm
  hook builds and installs them; module paths, aliases, marker, safety revision, firmware
  list, vermagic and the `ov02c10` resolution checked; `pacman -R`.

## Updating

Move the `ov02c10` pin (`_kernel_tag`, `_omarchy_pkgs` in the PKGBUILD) with the
b2sums, and re-check that 2935 is still the only Omarchy patch that touches
`ov02c10.c`. Bump `pkgrel` for any change: the DKMS version is `<pkgver>.<pkgrel>`.
