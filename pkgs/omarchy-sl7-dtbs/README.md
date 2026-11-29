# omarchy-sl7-dtbs

The Surface Laptop 7 device trees (`romulus13`, `romulus15`) for **Omarchy's own
kernel** (`linux-omarchy`), instead of the trees `linux-sl7` ships. This is the DTB
package of the convergence plan that gets the laptop onto stock Omarchy.

**It is opt-in and inert.** No package in this repository depends on it, recommends it
or installs it, and `scripts/fast-check.sh` fails if one ever refers to it. Publishing
it to the `omarchy-sl7` repository changes nothing on an installed laptop:

- `pacman -Syu` never picks it up (no `replaces`, no other package needs it);
- `pacman -S omarchy-sl7-dtbs` on a `linux-sl7` laptop asks to remove `linux-sl7`
  (`conflicts`), and the default answer is no;
- the package contains four `.dtb` files (two sets of two) and nothing else: no hook, no script, no unit,
  no install scriptlet, and no touch of `/etc/kernel/uki.conf`.

Do not install it on a laptop that runs `linux-sl7`. Installing it is the device-tree
step of the cut-over to Omarchy's kernel, together with `linux-omarchy`,
`linux-omarchy-headers` and `linux-omarchy-v4l2loopback`, in one pacman transaction.

## What it ships

Two sets of trees, always, with the same file names (`x1e80100-microsoft-romulus13.dtb`
and `...romulus15.dtb`):

- `/boot/dtbs/linux-omarchy/qcom/`: the default trees. That is the first directory
  Omarchy's own `omarchy-update-qualcomm-device-trees` looks in, so Omarchy's UKI hook
  writes `DeviceTree=` and `DeviceTreeAuto=` for these trees and no hook of ours is
  needed.
- `/boot/dtbs/omarchy-sl7-camera/qcom/`: the camera-modules variant (see below). Nothing
  reads it: Omarchy's writer only scans the first directory, unless pointed at this
  one with `OMARCHY_QUALCOMM_DTB_DIR`. The name must never start with `linux-omarchy`,
  or the writer's fallback glob could pick it.

The package is `provides=(linux-omarchy-dtbs=7.3-83)` and
`conflicts=(linux-omarchy-dtbs linux-sl7)`. Its version is `7.3-<Omarchy pkgrel>.<ours>`,
so a version gate on `pacman -Q linux-omarchy-dtbs` (Omarchy migrations compare it
with `7.3-75` and the like) still passes. The `linux-sl7` conflict enforces the
one-kernel invariant: one global `/etc/kernel/uki.conf` feeds every kernel's UKI, and
no tree serves both kernels.

## How it is built

Like Omarchy's `linux-omarchy-dtbs`: from the device tree sources that
`linux-omarchy-headers` ships, with the headers' `dtc`, as `gcc -E` plus `dtc -@`.

1. Omarchy's own patches for these trees, fetched by raw URL from a pinned
   `omacom/omarchy-pkgs` commit (`_omarchy_pkgs` in the PKGBUILD) and checked by
   b2sum: `0001 0007 0029-0031 0063-0069 0071`. They give the touchpad and
   touchscreen (QSPI), Iris, the front camera with its privacy LED, the DMICs, PCIe3 on
   the 15 inch only, the charge limit, and the 15 inch Wi-Fi rfkill. A patch the
   kernel's sources already hold is skipped, as in Omarchy's recipe.
2. Ours, `sl7-000N-*.patch`, at `--fuzz=0`:

| Patch | What | Trees |
|---|---|---|
| `sl7-0001` | Root property `omarchy-sl7,dtbs-version`, the package version | both |
| `sl7-0002` | PLD firmware power telemetry node (`qcom,x1e80100-pld-power`, linux-sl7 0083) | both |
| `sl7-0003` | IR camera node, dormant (see below), with its rails, pins and privacy LED | 13 only |
| `sl7-0004` | Camera-modules variant, opt-in (see below) | 13 only |

Only the two Surface Laptop 7 trees are built. The other Snapdragon trees of
`linux-omarchy-dtbs` are not needed on this laptop and are not shipped, which is why the
package conflicts with it.

### Binding mismatches with linux-sl7, reconciled

linux-sl7 binds its QSPI controllers as `qcom,geni-spi-qspi` with GPI protocol
`QCOM_GPI_QSPI` = 4 (its carried spi-hid series). Omarchy's kernel binds
`qcom,geni-qspi` with `QCOM_GPI_QSPI` = 9. This package carries none of linux-sl7's
touchpad or touchscreen patches (0016, 0017): the QSPI nodes come from Omarchy's
`0063`, `0064`, `0029` and `0001`, which use Omarchy's binding, and
`check-dtbs.sh` fails if `qcom,geni-spi-qspi` appears in a shipped tree.

## IR emitter safety (decision D1)

The vd55g0 driver in Omarchy's kernel has none of linux-sl7's illuminator lockout. It
would drive a strobe from the `st,leds` property of the ST binding. So in every tree
this package ships:

- there is no `st,leds` property, and no `st,vd55g0` or `st,vd55g1` compatible;
- the IR sensor (13 inch, ACPI CAMI / MSHW0472, CCI0 `0x10`, CSIPHY0 one lane) has
  the private compatible `omarchy-sl7,vd55g0-ir`, with no `st,vd55g0` fallback, so
  Omarchy's vd55g0 can never bind it;
- its strobe output is the private property `omarchy-sl7,strobe-gpio = <1>` (sensor
  GPIO 1), read only by our own vd55g module (PR-4a), behind that module's gate;
- there is no link to a flash LED, and `&pm8550_flash` is never enabled;
- the camera indicator is the sensor's `privacy` LED, as for the front camera.

`scripts/check-dtbs.sh` (run in CI on the built trees, both variants) enforces this on
the raw blob and on the decompiled tree, and `scripts/fast-check.sh` rejects a patch
that adds `st,leds`.

Binding contract for the module that binds the node (PR-4a): compatible
`omarchy-sl7,vd55g0-ir` alone; supplies `vcore`, `vddio`, `vana`; `reset-gpios`;
`clocks` (MCLK0, 19.2 MHz); one data lane, 378 MHz link; `leds`/`led-names = "privacy"`;
`omarchy-sl7,strobe-gpio`.

## Default build and the camera-modules variant

CAMSS creates the sensor links and the sensor device nodes only once **every** sensor it
lists has bound (`camss_subdev_notifier_complete`). A listed IR sensor with no driver
would therefore also stop the working front camera from appearing. And Omarchy's
`ov02c10` accepts only a 19.2 MHz clock and a 400 MHz link, so the 12 MHz front camera
clock that gives 30 fps instead of 18.8 needs our module. So the DTB cannot enable the
IR camera or the 12 MHz clock on its own:

- **Default build (what CI publishes).** The IR sensor is described but dormant: CCI0
  stays disabled as in `hamoa.dtsi`, and the CSIPHY0 endpoint is `status = "disabled"`.
  The front camera is exactly Omarchy's (19.2 MHz). Behaviour is Omarchy's, plus the
  marker property and the PLD node, which no stock driver binds.
- **Camera-modules variant**, installed to `/boot/dtbs/omarchy-sl7-camera/qcom/` by
  the same package (built from the same sources, with `sl7-0004` added), for use with
  `omarchy-sl7-camera-dkms` once it exists: enables CCI0 and the CSIPHY0 endpoint, and
  clocks the front camera from a 12 MHz fixed clock with the 250 MHz link
  (linux-sl7 0100). The marker reads `<version>+camera-dkms`. PR-4a is where something
  starts to select it, together with a dependency on the modules. Never point the UKI
  at the variant without them. The two 15 inch trees differ only in the marker.

## Checks

- `scripts/fast-check.sh`: trailing whitespace, no patch adds `st,leds`, patch list and
  PKGBUILD agree, the conflicts are there, and no other package refers to this one
  (bar `sl7-doctor` and its provenance test, which only read the name).
- `scripts/check-dtbs.sh <dtb-dir> [default|camera-dkms]`: on each installed set, with
  `dtc` and `fdtget`: no `st,leds`, no `st,vd55g*`, no linux-sl7 QSPI compatible, the
  marker, the PLD node, the IR node and its private compatible (13 inch only), the
  camera defaults of the variant.
- `scripts/ci-build.sh`: the container build that CI runs. It builds the
  package against the current edge `linux-omarchy-headers`, runs the check on both
  installed sets, checks that the two 15 inch trees differ only in the marker, and writes a decompiled diff against Omarchy's own `romulus13` and
  `romulus15` trees into the job summary.

## Updating

Omarchy re-patches its trees often. To move the pin: set `_omarchy_pkgs` to the new
`omacom/omarchy-pkgs` commit, `_omarchy_rel` to its `linux-omarchy-dtbs` pkgrel, reset
our revision (`pkgrel=<_omarchy_rel>.1`), and refresh the b2sums. A patch that no longer
applies at `--fuzz=0` stops the build, which is the point. Nothing watches for drift
yet: a rebuild of this package is manual.

## Known limits

- **A dtbs-only upgrade does not rebuild the UKI under limine.** The
  `limine-mkinitcpio-hook` pacman hook has no trigger on `boot/dtbs/*` (Omarchy's
  systemd-boot variant has). After upgrading this package alone, run
  `sudo limine-mkinitcpio` to put the new trees into the UKI. A hook of our own would
  have to act on boot configuration from a package that is deliberately inert, and
  cannot be tested against limine on the build machines, so there is none. Kernel,
  header and DKMS transactions already rebuild the UKI.

- `romulus15` is untested by us. It gets Omarchy's trees, the marker and the PLD node
  (validated on the 15 inch by its author) and nothing else.
- The IR camera, the 12 MHz front camera and the PLD hwmon need modules that do not
  exist as packages yet.
- The PLD node's `reg` is a plain platform resource. The 7.3 `hamoa.dtsi` no longer
  reserves the range (EFI does), so it should not clash, but that is read from the
  code and has not been seen on this hardware.
