# omarchy-sl7-dtbs

The Surface Laptop 7 cameras on **Omarchy's own kernel** (`linux-omarchy`): a device
tree overlay for `linux-omarchy-dtbs`' 13.8 inch tree (`romulus13`) that adds the IR
camera, for face unlock, and clocks the front camera from its own 12 MHz oscillator, for
30 fps instead of about 19.

**It installs next to `linux-sl7` and `linux-omarchy-dtbs`.** It ships two files and
nothing else, no hook, no script, no unit, no install scriptlet:

- `/usr/share/omarchy-sl7-dtbs/x1e80100-microsoft-romulus13-sl7.dtbo`, the compiled
  overlay (with symbols, `dtc -@`);
- `/usr/share/omarchy-sl7-dtbs/x1e80100-microsoft-romulus13-sl7.dtso`, its source.

No package in this repository depends on it, and `scripts/fast-check.sh` fails if one
ever does (an `optdepends` of `omarchy-surface-sl7` names it). `pacman -Syu` never picks
it up by itself.

## How the overlay reaches the UKI

`update-uki-dtbs` of `omarchy-surface-sl7` (0.1.0-74 or later, a dependency) runs from
the boot pre-hook before every image build. When this package is installed it applies
the overlay with `fdtoverlay` to `/boot/dtbs/linux-omarchy/qcom/x1e80100-microsoft-romulus13.dtb`,
checks the result with `fdtget` (the IR sensor is `st,vd55g0`, it and the front camera
share the camera indicator's phandle, the marker is there), and writes it, with an
unchanged `romulus15`, to `/var/lib/omarchy-surface-sl7/dtbs/linux-omarchy/qcom/`. That
directory goes into the UKI configuration of `linux-omarchy` only: the per-kernel copy
of `uki.conf` while `linux-sl7` is installed, `uki.conf` itself after the cut-over.
`linux-sl7`'s trees and UKI are never touched.

So the overlay follows `linux-omarchy-dtbs`: a new Omarchy tree gets the overlay at the
next image build, with no pin and no rebuild of this package. If the overlay stops
applying, or the result does not check out, `update-uki-dtbs` says so and `linux-omarchy`
gets Omarchy's stock trees: no IR camera, nothing else lost. Removing this package
removes the overlaid trees at the next image build.

Installing, upgrading or removing this package does not rebuild the UKIs by itself
(nothing under `/boot` changes): run `sudo limine-mkinitcpio` afterwards.

## What the overlay adds

Same hardware description as linux-sl7's own tree (its patches 0044, 0100, 0102), in the
bindings of Omarchy's drivers:

- **The IR camera**, an ST VD55G0 (ACPI CAMI, MSHW0472) on CCI0 master 0 at `0x10`, one
  data lane on CSIPHY0: `compatible = "st,vd55g0"`, reset on gpio109, MCLK0 (gpio96) at
  19.2 MHz, rails LDO2_M 1.2 V, LDO4_M 1.8 V and LDO6_M 1.8 V of PM8010, all pinned (min =
  max; VANA is 1.8 V on this module, never ST's 2.8 V), 402 MHz link (the only one
  `vd55g0` runs). CCI0 is enabled and the CSIPHY0 endpoint linked.
- **`st,leds = <1>`**: the IR emitter is lit by the sensor's GPIO 1 strobe, as Windows
  does it (register `0x0468 = 0x02`), with no flash driver in between. `&pm8550_flash`
  stays disabled.
- **The camera indicator** as the IR camera's `privacy` LED as well as the front
  camera's, so a face scan is visible.
- **The front camera's 12 MHz oscillator** (a fixed clock) with the 250 MHz link: 30 fps.
- **The marker** `omarchy-sl7,dtbs-version` (this package's version) on the root node,
  which `sl7-doctor` reads.

Omarchy's QSPI nodes (`qcom,geni-qspi`, the touchpad and touchscreen on Omarchy's kernel)
are not touched; `check-dtbs.sh` fails if linux-sl7's `qcom,geni-spi-qspi` appears.

Left out: the PLD power telemetry node (linux-sl7 0083), whose driver is a linux-sl7
kernel patch that `linux-omarchy` does not carry, and anything on the 15 inch
(`romulus15`), whose IR wiring is not verified.

## IR emitter safety

The earlier builds of this package (7.3-83.x, full trees) never carried `st,leds` or an
`st,vd55g*` compatible, because `linux-omarchy`'s `vd55g0` then drove the strobe with no
limit on exposure. That changed in `linux-omarchy` 7.3.6-26: Omarchy patch 3006 holds the
strobe to Windows' timing while it is on (manual exposure of at most 100 lines, a frame of
at least 1750, limits written before the strobe at stream start and mid-stream), tested by
its author on a Surface Laptop 7 15". The overlay relies on that:

- `sl7-ir-bridge` (0.1.0-13 or later) lights the emitter on `linux-omarchy` only when the
  sensor is bound to `vd55g0` whose `/sys/module/vd55g0/srcversion` is one it was reviewed
  against; any other driver or source, and it refuses the session (password only). See its
  README.
- A `vd55g0` built without patch 3006 (`linux-omarchy` 7.3.6-25 and older) would strobe
  without the limits, for the bridge or for any process that can open the sensor. So the
  package depends on `linux-omarchy>=7.3.6-26`, and `update-uki-dtbs` applies the overlay
  only when every installed `linux-omarchy` has a `vd55g0.ko` whose srcversion
  (`modinfo -F srcversion`) is in the reviewed list, the bridge's; otherwise that kernel's
  UKI gets the stock trees and no strobe wiring. A test keeps the lists of the bridge,
  `sl7-doctor` and `update-uki-dtbs` in step.
- Any process that can open the sensor's V4L2 subdevice can set its flash LED mode, as on
  `linux-sl7`; the driver's limits apply to it too.
- `check-dtbs.sh` checks `st,leds` is set once, to 1, on the IR sensor, and that
  `&pm8550_flash` stays disabled.

## The front camera and CAMSS

CAMSS creates the camera links and device nodes only once **every** sensor it lists has
bound. With the overlay, CAMSS lists the IR sensor, so if `vd55g0` cannot bind it (driver
missing, probe failure, firmware patch failure), the front camera does not appear either.
`sl7-doctor` warns when the tree describes the IR sensor but nothing is bound. Removing
the package (and rebuilding the UKIs) is the way back.

`omarchy-sl7-camera-dkms` blacklists `vd55g0`, so this package conflicts with it.

## Checks

- `scripts/fast-check.sh`: trailing whitespace; the overlay sets `st,leds` once, to 1, on
  the `st,vd55g0` node and does not touch `&pm8550_flash`; the version placeholder and the
  b2sum; no `provides`, `replaces` or `conflicts` on `linux-sl7` or `linux-omarchy-dtbs`,
  no install script; no other package refers to this one (bar the listed readers).
- `scripts/check-dtbs.sh <overlay.dtbo> <romulus13.dtb> [label]`: applies the overlay as
  `update-uki-dtbs` does and checks the merged tree: the IR sensor and its properties,
  rails, LED phandle, CCI0, CSIPHY0 both ways, the 12 MHz clock and 250 MHz link, the
  flash disabled, the QSPI binding, the marker, and that nothing of Omarchy's tree is
  removed or changed but the few properties the overlay replaces.
- `scripts/ci-build.sh`: the container build that CI runs. It builds the package against
  `linux-omarchy-headers` (edge), then runs `check-dtbs.sh` against `linux-omarchy-dtbs`
  from Omarchy's **stable and edge** channels, and puts the decompiled diffs in the job
  summary.

## Updating

Nothing is pinned to an Omarchy tree. When `linux-omarchy-dtbs` changes, CI (on the next
push or a manual run) shows whether the overlay still applies to stable and edge; a
laptop shows it at the next image build. `pkgrel` is `<linux-omarchy-dtbs pkgrel CI last
checked>.<ours>`. When the `vd55g0` source changes, the overlay needs nothing, but
`sl7-ir-bridge`'s list of reviewed sources does.

## Upstream

The overlay is what Omarchy's own `romulus13` would need for the cameras; it is written
so that it can go into `linux-omarchy-dtbs` as a tree patch and this package be retired.
