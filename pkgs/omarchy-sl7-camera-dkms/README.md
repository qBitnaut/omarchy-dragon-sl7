# omarchy-sl7-camera-dkms

DKMS modules for the Surface Laptop 7 cameras on **Omarchy's own kernel**
(`linux-omarchy`). This is step 4a.1 of the convergence plan: the modules only.

| Module | What | Source |
|---|---|---|
| `vd55g` | Driver for the infrared sensor (ST VD55G0). Binds only the private compatible `omarchy-sl7,vd55g0-ir`. | linux-sl7's vd55g driver (`PROVENANCE`), plus `sl7cam-0001`, `sl7cam-0002` |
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
- keeps the strobe behind the `illuminator` module parameter and the Windows timing
  limits (exposure at most 100 lines, frame length at least 1750) of linux-sl7's 0098.

## Layout

```
/usr/src/omarchy-sl7-camera-<pkgver>.<pkgrel>/
  dkms.conf  Makefile
  vd55g.c  vd55g-fw.h  ov02c10.c        (patched at package build time)
```

`ov02c10.c` is the upstream file fetched at the pinned tag with Omarchy's patch and ours
applied at `--fuzz=0` (`prepare()` in the PKGBUILD); `vd55g.c` is a vendored snapshot,
with `sl7cam-*` applied. Both modules carry `MODULE_INFO(omarchy_sl7_camera, <version>)`.

## Checks

- `scripts/fast-check.sh`: trailing whitespace, `dkms.conf`, PKGBUILD sources and sums,
  the `vd55g` of_match table (private compatible only), nothing else in the repository
  refers to the package.
- `scripts/ci-build.sh`: the container build CI runs. makepkg; both modules compiled
  against the current edge `linux-omarchy-headers`; `pacman -U` so the real DKMS alpm
  hook builds and installs them; module paths, aliases, marker, vermagic and the
  `ov02c10` resolution checked; `pacman -R`.

## Updating

Move the `ov02c10` pin (`_kernel_tag`, `_omarchy_pkgs` in the PKGBUILD) with the
b2sums, and re-check that 2935 is still the only Omarchy patch that touches
`ov02c10.c`. Bump `pkgrel` for any change: the DKMS version is `<pkgver>.<pkgrel>`.
