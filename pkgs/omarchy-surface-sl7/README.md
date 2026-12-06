# omarchy-surface-sl7

Omarchy add-on package for the Microsoft Surface Laptop 7 (Snapdragon X Plus/Elite,
DT `x1e80100-microsoft-romulus13` and `-romulus15`) on Arch Linux ARM.

It is made only of files, pacman hooks and drop-ins. It depends on `omarchy`,
`iptsd` and `linux-firmware-qcom` (`linux-sl7` is an optional dependency), is in the group
`omarchy-platform-qualcomm`, and works when installed by pacman at any point
(pacstrap or later). It does not depend on how the installer or ISO is built and
needs no change to Omarchy. License: MIT for our files (see `LICENSE`).

It also `provides` and `conflicts` with Omarchy's `microsoft-surface-laptop-7-support`.
Omarchy migration 1795337583 installs it with `omarchy-pkg-add`, which only
calls pacman when `pacman -Q` (which resolves provides) finds it missing; with
this package installed it is not, so nothing is installed. It is not wanted: its
modprobe options line would replace the v4l2loopback options owned by
`sl7-ir-bridge`, which breaks face unlock. A direct `pacman -S` of it fails on the
conflict. Omarchy's `microsoft-surface-snapdragon-addresses` (Wi-Fi and Bluetooth
addresses, item 5) is a dependency since pkgrel 71.

**Updating.** The Surface Laptop 7 runs Omarchy stable 4.6.0. Update with `omarchy update`
(or Update > Omarchy in the menu), never with `sudo pacman -Syu`: since 4.6 Omarchy's pacman
hook `00-omarchy-update-guard.hook` refuses a direct system upgrade, and `omarchy update` is
also what runs Omarchy's migrations and hooks. Packages from the omarchy-sl7 repository arrive
through the same `omarchy update`.

**No firmware is in this package.** The Microsoft/Qualcomm files are installed on the
target by Omarchy's `microsoft-surface-laptop-7-firmware` (a dependency since pkgrel 72: the
ADSP and CDSP images and their `.jsn` files), `qcom-firmware-extract` (a dependency, used by
the installer) and `omarchy-surface-sl7-firmware` (item 7: the SL7's own zap shader and the
Iris video firmware).

## What it installs

| # | What | Files |
|---|---|---|
| 1 | initramfs modules and firmware hook | `/etc/mkinitcpio.conf.d/zz-omarchy-surface-sl7.conf`, `/usr/lib/initcpio/install/sl7-firmware` |
| 2 | (retired) the x86 Surface module filter | - |
| 3 | kernel command line, `ENABLE_UKI`, UKI device trees | `/etc/limine-entry-tool.d/omarchy-surface-sl7.conf`, `85-omarchy-surface-sl7-dtbs.hook`, `/usr/lib/omarchy-surface-sl7/update-uki-dtbs`, `/etc/boot/hooks/pre.d/25-omarchy-sl7-device-trees`, `/usr/lib/omarchy-surface-sl7/set-boot-order` |
| 3c | which kernel boots by default: `linux-omarchy` or `linux-sl7` (section 3c) | `/usr/bin/omarchy-surface-sl7-kernel`, `/usr/lib/omarchy-surface-sl7/set-boot-order` |
| 4 | touch resume | `/usr/lib/systemd/system-sleep/omarchy-surface-sl7`, `/usr/lib/omarchy-surface-sl7/restart-iptsd` |
| 5 | factory Wi-Fi/BT MAC | dependency `microsoft-surface-snapdragon-addresses` (Omarchy's); `sl7-doctor` checks it |
| 6 | no Pro Audio on the speaker card | `/usr/share/wireplumber/wireplumber.conf.d/50-omarchy-surface-sl7.conf`, `.../scripts/omarchy-surface-sl7/guard-pro-audio.lua` |
| 7 | firmware installer | `/usr/bin/omarchy-surface-sl7-firmware` |
| 8 | power | `/usr/lib/udev/rules.d/99-omarchy-surface-sl7-power.rules`, `/usr/lib/omarchy-surface-sl7/power-event`, `/usr/bin/omarchy-surface-sl7-power`, `/usr/bin/omarchy-sl7-powermode`, `omarchy-surface-sl7-powermode.service`, `/usr/lib/systemd/user/omarchy-sl7-powermode.service`, `/etc/omarchy-surface-sl7/power.conf`, `/usr/bin/sl7-powertest`, `/usr/bin/sl7-powermeter`, `/usr/bin/omarchy-sl7-preupdate-check`, `power-profiles-daemon.service.d/50-omarchy-surface-sl7.conf` |
| 8b3 | bag guard: suspend, then power off, a laptop left awake with the lid closed on battery (section 8) | `/usr/bin/omarchy-sl7-bag-guard`, `omarchy-surface-sl7-bag-guard.service`, `/etc/omarchy-surface-sl7/bag-guard.conf` |
| 8b4 | low-battery policy: UPower powers off at 5% and a resume hook powers off at or below 5% while discharging (section 8) | `/etc/UPower/UPower.conf.d/50-sl7-low-battery.conf`, `/usr/lib/systemd/system-sleep/zz-low-battery-poweroff` |
| 8d | optional kernel test boot entries, PSR (known broken) and `clk-unused` (experimental), off by default | `/usr/bin/omarchy-sl7-test-entry`, `/usr/bin/omarchy-sl7-psr-entry` (wrapper), `/etc/boot/hooks/post.d/80-omarchy-sl7-test-entry` |
| 8g | `leds_qcom_flash` kept unloaded (the PMIC IR LED path is retired), read-only `sl7-ir-emitter-test --status` and `sl7-ir-lab` (section 11c) | `/usr/lib/modprobe.d/omarchy-surface-sl7-ir.conf`, `/usr/bin/sl7-ir-emitter-test` |
| 8e | IR/RGB camera Phase A probe, read-only | `/usr/bin/sl7-ir-probe` |
| 8h | opt-in USB runtime PM, one dwc3 controller at a time, off by default (section 8h) | `/usr/bin/sl7-usb-rpm`, `/usr/lib/udev/rules.d/80-omarchy-sl7-usb-rpm.rules`, `/etc/omarchy-surface-sl7/usb-rpm.conf` |
| 8i | real panel refresh rate: vblank loop, or the read-only DPU frame counter as root (section 8i) | `/usr/bin/sl7-vrr-rate` |
| 8j | opt-in cluster parking on battery, off by default (section 8j) | `/usr/bin/sl7-park` |
| 8k | front webcam tuning, generated automatically at install on your machine from your own Surface driver package (`sl7-camera-tuning` regenerates or adjusts it), a capture/compare script (section 8k), and WirePlumber rules that keep the IR camera and its loopback out of PipeWire | `/usr/bin/sl7-camera-tuning`, `/usr/bin/sl7-camera-check`, `/usr/share/wireplumber/wireplumber.conf.d/51-omarchy-surface-sl7-ir-camera.conf` |
| 12e | read-only per-process CPU and wakeup sampler (section 12e) | `/usr/bin/sl7-proftop` |
| 9 | Omarchy leaf script, reference only | `/usr/share/doc/omarchy-surface-sl7/upstream/install/hardware/microsoft/surface-laptop-7.sh` |
| 10 | `.install` scriptlet | `omarchy-surface-sl7.install` |

### 1. initramfs

`MODULES+=` adds `surface_aggregator_hub ucsi_glink i2c-hid-of`, every entry suffixed `?`
(optional) so the stock `linux-aarch64` rescue UKI still builds. Omarchy's lists do not have
these three. `ath12k` is kept out: it probes before its firmware is reachable and does not
retry (runs 4/5).

The rest of the early boot set comes from Omarchy 4.6, which writes two drop-ins on romulus13
(migration 1795274792, and a fresh install, through `install/hardware/qualcomm/hamoa-display.sh`
and `install/hardware/microsoft/surface-laptop-7.sh`):

| Omarchy file in `/etc/mkinitcpio.conf.d` | What we dropped from ours (pkgrel 70) |
|---|---|
| `qualcomm-hamoa-display.conf` | `msm dispcc-x1e80100 gpucc-x1e80100 phy-qcom-edp panel-edp ps883x pmic_glink pmic_glink_altmode qrtr leds_qcom_lpg`, and `qcom/gen70500_sqe.fw` and `qcom/gen70500_gmu.bin` from the `sl7-firmware` hook |
| `surface-laptop-7-initramfs.conf` | `surface_aggregator surface_aggregator_registry surface_hid_core surface_hid` |

Each dropped item is in Omarchy's file, optional (`?`) as ours was (`a-b` and `a_b` are one
module to mkinitcpio). Omarchy's file adds more (the combo PHY, `qcom_pd_mapper`, `pwm_bl` and
the like); none of ours was removed without a match there.

Those files are generated by a migration, not owned by a package, so nothing here can prove
they exist on a given machine, and a missing module gives a black LUKS prompt that takes no
keys. So the dropped lists stay as a fallback: `zz-omarchy-surface-sl7.conf` adds a file's
modules itself when that file is missing, and the `sl7-firmware` hook adds the gen70500
microcode when `qualcomm-hamoa-display.conf` is missing. `sl7-doctor` WARNs while a fallback
is in use and FAILs when a file is there but lacks one of the dropped items (the fallback is
off while the file exists). Its fix reruns Omarchy's migration:
`rm -f ~/.local/state/omarchy/migrations/1795274792.sh && sudo rm -f /var/lib/omarchy/migrations/1795274792-done && omarchy-migrate`.

`zz-omarchy-surface-sl7.conf` is a `backup=` file. If you never edited it, pacman replaces it.
If you did, pacman keeps yours and writes `zz-omarchy-surface-sl7.conf.pacnew`; your old copy
still lists everything (a duplicate costs nothing), so merge the `.pacnew` when convenient.

The GPU firmware goes in through the `sl7-firmware` mkinitcpio hook (appended with
`HOOKS+=`), not `FILES+=`. `FILES` fails the build when a file is missing or only exists
as `.zst`/`.xz`. The hook always adds the SL7 zap shader
`qcom/x1e80100/microsoft/qcdxkmsuc8380.mbn` (Omarchy's `qcom-firmware.conf` names the same
path; ours is the SL7's copy from the driver MSI), plus the fallback microcode above, looking in
`/usr/lib/firmware/updates` then `/usr/lib/firmware`, as plain, `.zst` or `.xz`. It adds
whichever exists and only warns for the rest. A missing zap shader warns loudly: the panel
stays black.

### 2. x86 Surface modules filter (retired)

Omarchy's `fix-surface-keyboard.sh` runs only on x86 Surface machines (`omarchy-hw-surface &&
omarchy-hw-x86`, Omarchy 4.6; upstream `246f33a2fe`, #14820), and no 4.6 migration runs it, so
it never writes `surface_device_modules.conf` on the SL7. The filter in
`zz-omarchy-surface-sl7.conf` that dropped its `surface_kbd`, `intel_lpss_pci`, `8250_dw` and
`pinctrl_*` entries is gone (pkgrel 69). `sl7-doctor` still fails if that file is active.

### 3. Command line, UKI, device trees

- `/etc/limine-entry-tool.d/omarchy-surface-sl7.conf` appends
  `cpufreq.default_governor=schedutil fw_devlink.sync_state=timeout console=tty0` and sets
  `ENABLE_UKI=yes`, plus `msm.vrr_enabled=1` (8i). Omarchy's own drop-ins keep supplying
  quiet boot (`omarchy-defaults.conf`) and, from `qualcomm/kernel-params.sh`,
  `qualcomm-snapdragon.conf`: `clk_ignore_unused pd_ignore_unused arm64.nopauth
  systemd.tpm2_wait=0`, and `iommu.passthrough=0` on installs made since Omarchy added it
  there (no migration adds it to older ones); we do not duplicate them, except
  `iommu.passthrough=0` (3b). None of our four
  parameters comes from Omarchy on this machine (its `console=tty0` drop-ins are for N1x and
  other models), so all stay; `schedutil` stays while the ppd cpufreq driver is blocked.
  `ENABLE_UKI=yes` also comes from `omarchy-settings` (`/etc/limine-entry-tool.d/omarchy-uki.conf`)
  but stays here too: it is a config file a user or migration can change, a duplicate costs
  nothing, and without a UKI the machine resets at boot. If `/etc/default/limine`
  explicitly sets `ENABLE_UKI=no`, the scriptlet warns.
- `/etc/default/limine` is read after the drop-ins, so a drop-in cannot change
  `BOOT_ORDER`; `set-boot-order` (run from the scriptlet, idempotent) prepends
  `linux-sl7` to it and keeps `linux-aarch64` as a later rescue entry. That is the package
  default for a machine with no choice recorded: once `BOOT_ORDER` names `linux-sl7`
  anywhere it is left alone, so `omarchy-surface-sl7-kernel` (3c) can make `linux-omarchy`
  the default and an upgrade does not undo it.
- **Device trees.** `linux-sl7` keeps its DTBs in `/usr/lib/modules/<kver>/dtbs/qcom`.
  Omarchy 4.6's `omarchy-update-qualcomm-device-trees` owns the `# BEGIN/END OMARCHY
  QUALCOMM DEVICE TREES` block in `/etc/kernel/uki.conf` (`DeviceTree=` for this machine's
  own tree, matched by the running compatible, plus `DeviceTreeAuto=` and the `Stub=`).
  It runs from `/etc/boot/hooks/pre.d/20-omarchy-qualcomm-device-trees` before every boot
  image build, and reads `/boot/dtbs/qcom` unless a `/boot/dtbs/linux-omarchy*/qcom`
  directory exists, which it then prefers; `OMARCHY_QUALCOMM_DTB_DIR` overrides both.
  `linux-aarch64`'s romulus DTBs in `/boot/dtbs/qcom` lack the touchpad/touchscreen
  nodes. While `linux-sl7` is installed, `update-uki-dtbs`:
  1. copies the newest linux-sl7 romulus13/15 DTBs over those two files (the original is
     kept once as `.dtb.alarm-orig`, which the `*.dtb` glob ignores);
  2. runs Omarchy's writer with `OMARCHY_QUALCOMM_DTB_DIR=/boot/dtbs/qcom --install`. The
     block is Omarchy's, byte for byte; we only choose the directory. We no longer write
     the block ourselves (two writers of one block, the last one winning), except as a
     fallback on an Omarchy without the writer.

  It runs from `85-omarchy-surface-sl7-dtbs.hook` (on `linux-sl7` or `linux-aarch64`
  install/upgrade, before `90-mkinitcpio-install`) and, with `--boot-hook`, from
  `/etc/boot/hooks/pre.d/25-omarchy-sl7-device-trees`, which sorts after Omarchy's `20-`
  hook. So a `/boot/dtbs/linux-omarchy*/qcom` that appears next to `linux-sl7` cannot put
  Omarchy's romulus trees (another QSPI binding: no touchpad on `linux-sl7`) in the UKI.
  The pre-hook acts only for the callers Omarchy's writer acts for
  (`limine-mkinitcpio-install`, `omarchy-boot-rebuild`) and always exits 0. Without
  `linux-sl7` (after the cut-over to Omarchy's kernel) both do nothing and Omarchy's
  writer picks its directory itself. `update-uki-dtbs --print` is a dry run.
  With `linux-omarchy` installed next to `linux-sl7`, a third step gives its UKI its own
  trees (3b).

### 3b. Kernel trial: Omarchy's `linux-omarchy` next to `linux-sl7`

Omarchy's own kernel can be installed beside `linux-sl7` and booted once from the Limine
menu, while `linux-sl7` stays the default and `linux-aarch64` the rescue entry (3c makes
`linux-omarchy` the default). It is a trial: nothing installs `linux-omarchy`, and removing it
restores the previous state.

**One UKI configuration per kernel.** `limine-mkinitcpio` runs the boot pre-hooks once,
then builds every kernel's UKI with `mkinitcpio --uki`, which hands
`/etc/kernel/uki.conf` to ukify: one device tree block for every kernel. No tree serves
both kernels: `linux-sl7` binds the QSPI touchpad and touchscreen as
`qcom,geni-spi-qspi`, Omarchy's kernel as `qcom,geni-qspi`, so a kernel booted with the
other one's tree has no touchpad or touchscreen. So, while both are installed:

- `update-uki-dtbs` (step 3, from the same pre-hook) copies `uki.conf`, as step 2 left
  it, to `/etc/omarchy-surface-sl7/uki-linux-omarchy.conf` and runs Omarchy's writer on
  the copy with `OMARCHY_QUALCOMM_DTB_DIR=/boot/dtbs/linux-omarchy/qcom`
  (`linux-omarchy-dtbs`' trees). It installs the copy only if its block lists that
  directory's romulus13, rewrites it before every image build, and removes it (only a file
  with its header line) when `linux-omarchy` or `linux-sl7` is gone. With
  `omarchy-sl7-dtbs` installed it names the overlaid trees instead (below).
- `/etc/mkinitcpio.conf.d/zz-omarchy-sl7-uki-config.conf` points mkinitcpio's UKI
  configuration (`_optukiconfig`, its `--ukiconfig` option) at the copy when the image it
  builds is for a module tree whose `pkgbase` is `linux-omarchy`, and only if no
  `--ukiconfig` was given. `linux-sl7` and `linux-aarch64` keep `/etc/kernel/uki.conf`,
  as before. `_optukiconfig` is a mkinitcpio internal (mkinitcpio 42 reads the
  drop-ins after `KERNELVERSION` is set and passes it to ukify as `--config`); if a
  mkinitcpio release renames it, the `linux-omarchy` UKI silently gets `linux-sl7`'s
  trees, which `sudo sl7-doctor` reports before you boot it.
- `/etc/limine-entry-tool.d/omarchy-surface-sl7-iommu.conf` adds `iommu.passthrough=0`
  to `KERNEL_CMDLINE[default]`. Omarchy's kernel defaults to IOMMU passthrough and the
  laptop's input, audio and Wi-Fi only worked with translation in the 2026-11-24 trial.
  `linux-sl7` and `linux-aarch64` default to strict translation, so for them it changes
  nothing. It cannot be a `KERNEL_CMDLINE[linux-omarchy]` line: a kernel's own key
  replaces `[default]` (root, cryptdevice, quiet) instead of adding to it.
- `sl7-doctor` (11) has a `kernel trial` block, warn only: as root it compares the
  device tree sections (`.dtb`, `.dtbauto`) of the `linux-sl7` and `linux-omarchy` UKIs
  with `/boot/dtbs/qcom` and `/boot/dtbs/linux-omarchy/qcom` romulus13, checks the copy,
  and on `linux-omarchy` checks `iommu.passthrough=0` in `/proc/cmdline` and that the
  running tree has the `qcom,geni-qspi` binding. Booted on `linux-omarchy` with Omarchy's
  stock trees, the device-tree provenance check warns instead of failing. With
  `omarchy-sl7-dtbs` it expects the overlaid romulus13 in the `linux-omarchy` UKI and the
  copy, and warns when the overlay is installed but was not applied.

**The cameras on `linux-omarchy`: `omarchy-sl7-dtbs`.** Omarchy's romulus13 tree
(linux-omarchy-dtbs 7.3-106) has no IR camera node, leaves CCI0 disabled and clocks the
front camera at 19.2 MHz. Its kernel (7.3.6-26 and later) already has what the SL7 needs
in the drivers: `vd55g0` with the strobe limits of Omarchy patch 3006 (manual exposure of
at most 100 lines and a frame of at least 1750 while the strobe is on, the same timing as
Windows) and the 12 MHz `ov02c10` mode of patch 3005. `omarchy-sl7-dtbs` is a device tree
overlay, `/usr/share/omarchy-sl7-dtbs/x1e80100-microsoft-romulus13-sl7.dtbo`, with what the
tree lacks: the IR sensor on CCI0 at `0x10` (`st,vd55g0`, `st,leds = <1>`, its three
pinned rails, reset and MCLK), the camera indicator as its privacy LED, CSIPHY0, and the
front camera's own 12 MHz oscillator with the 250 MHz link. It installs next to
`linux-sl7` and `linux-omarchy-dtbs` and conflicts with neither.

`update-uki-dtbs` applies it before every image build (`fdtoverlay`, then `fdtget`
checks: the IR sensor is `st,vd55g0`, it and the front camera share the indicator's
phandle, the marker is there) to `linux-omarchy-dtbs`' romulus13, writes the result and
an unchanged romulus15 to `/var/lib/omarchy-surface-sl7/dtbs/linux-omarchy/qcom`, and
names that directory in the `linux-omarchy` copy of `uki.conf`. So the overlay follows
`linux-omarchy-dtbs` as it updates, `linux-sl7`'s trees and UKI are untouched, and if the
overlay does not apply or the result does not check out, it says so and the
`linux-omarchy` UKI gets the stock trees (no IR camera, nothing else lost). The overlay
wires the IR emitter to the sensor's strobe, and the sensor's subdevice is open to the
seat user, so it is applied only when every installed `linux-omarchy` has a `vd55g0.ko`
whose srcversion is in the reviewed list (the one `sl7-ir-bridge` uses; a test keeps the
copies in step): a `vd55g0` without patch 3006 (7.3.6-25 and older) strobes with no limit.
`omarchy-sl7-dtbs` also depends on `linux-omarchy>=7.3.6-26`. Without
`linux-sl7` (after a cut-over) it writes the overlaid directory into `uki.conf` itself,
after Omarchy's writer. Removing the package removes the overlaid trees at the next image
build. Installing or removing it does not rebuild the UKIs: run `sudo limine-mkinitcpio`.

With it, on `linux-omarchy`: the IR camera binds to Omarchy's `vd55g0` and `sl7-ir-bridge`
(0.1.0-13 or later) streams it, trusting that driver only at a source it was reviewed
against (`/sys/module/vd55g0/srcversion`, see its README); the front camera runs at
30 fps. `linux-omarchy-v4l2loopback` provides the loopback module the bridge feeds (without
it `sl7-doctor` warns that there is no `v4l2loopback` module for the kernel, and there is no
face unlock). Omarchy's migration 1795818722 installs it only on a machine whose only kernel
is `linux-omarchy`, so during the trial install it by hand; after the cut-over the migration
would, and it also moves a `v4l2loopback-dkms` install to it.
`omarchy-sl7-camera-dkms` is the older route to the same camera (a DKMS `vd55g` and its own
trees); it blacklists `vd55g0`, so the two packages conflict.

**What still does not work on `linux-omarchy`.** No eDP VRR: that is a linux-sl7 kernel
patch to the msm driver (0024, see 11b), not a device tree change. No PLD power
telemetry (`sl7-powermeter`): the `qcom_pld_power` driver is a linux-sl7 patch (0082), so
the tree node (0083) would bind nothing and the overlay leaves it out. The IR camera on the
15 inch (romulus15) is not described: its wiring is not verified, so that tree stays
Omarchy's. Without `omarchy-sl7-dtbs` the cameras are as Omarchy ships them: no IR camera,
no face unlock (the PAM gate sees no `vd55g` sensor and goes straight to the password),
front camera at about 19 fps.

**Trial runbook** (on the laptop, one command at a time; output goes to files in `~`).

1. Update and check the baseline, on `linux-sl7`. `omarchy update` brings this
   package (0.1.0-73 or later) and rebuilds the UKIs (they gain `iommu.passthrough=0`).
   Reboot, then:

   ```sh
   uname -r                                  # 7.3.7-33-sl7-ARCH
   grep -o 'iommu.passthrough=0' /proc/cmdline
   sudo sl7-doctor > ~/trial-0-doctor.txt; tail -n 1 ~/trial-0-doctor.txt
   grep BOOT_ORDER /etc/default/limine       # starts with linux-sl7
   ```

2. Snapshot: `sudo OMARCHY_PATH=/usr/share/omarchy omarchy-snapshot create`
3. Install (pulls `systemd-stub-omarchy` if missing, nothing else; every UKI is rebuilt):

   ```sh
   omarchy-pkg-add linux-omarchy linux-omarchy-dtbs
   ```

4. Before rebooting, as root, all `kernel trial` lines must be PASS (or INFO):

   ```sh
   sudo sl7-doctor > ~/trial-1-doctor.txt; grep -E 'kernel trial|uki.conf|BOOT_ORDER' ~/trial-1-doctor.txt
   ```

   A WARN on the `linux-sl7` UKI means the default entry lost its trees: do not reboot;
   run `sudo /usr/lib/omarchy-surface-sl7/update-uki-dtbs && sudo limine-mkinitcpio`
   and check again, or roll back (step 7).
5. Boot `linux-omarchy` once: reboot and keep tapping an arrow key from the Surface
   logo on. With `quiet: yes` the Limine menu stays hidden unless a key is pressed during
   its timeout (1 second). Choose the `linux-omarchy` entry (comment
   `Kernel version: 7.3.6-29-omarchy`) and press Enter. Limine does not remember the
   choice; the next boot is `linux-sl7` again.
6. Tests on `linux-omarchy`:

   ```sh
   uname -r                                  # 7.3.6-29-omarchy
   sudo sl7-doctor > ~/trial-2-doctor.txt    # kernel trial: PASS for iommu and qcom,geni-qspi
   journalctl -b -p err > ~/trial-2-errors.txt
   systemctl --failed > ~/trial-2-failed.txt # none expected (2026-12-05 trial)
   ```

   Then by hand: touchpad (click, two-finger scroll, drag a selection in a terminal),
   touchscreen, keyboard, Wi-Fi, Bluetooth, speakers and microphone, front camera
   (`sl7-camera-check`), `sudo true` asks for the password at once (no face unlock, no
   hang), lock screen unlocks with the password, battery percentage and charging
   (`omarchy-battery-status`), a lid close of a minute and back (touchpad, Wi-Fi), and
   after it `journalctl -b -g 'spi-hid|ath12k' > ~/trial-2-resume.txt`.
7. Back to `linux-sl7`: reboot (it is the default, unless you made `linux-omarchy` the
   default with 3c: then pick `linux-sl7` in the menu). To roll back, on `linux-sl7`:

   ```sh
   omarchy-pkg-drop linux-omarchy-dtbs linux-omarchy
   sudo limine-mkinitcpio
   sudo sl7-doctor > ~/trial-3-doctor.txt; tail -n 1 ~/trial-3-doctor.txt
   ```

   Removing the kernel removes its Limine entry and UKI, the pre-hook removes
   `/etc/omarchy-surface-sl7/uki-linux-omarchy.conf`, and the doctor's `kernel trial`
   block goes quiet. `systemd-stub-omarchy` stays (Omarchy installs it on Snapdragon).
   If the laptop does not come back, boot the snapshot from the Limine menu.

**Camera trial runbook** (on top of the trial above, with `linux-omarchy` installed;
`omarchy-surface-sl7` 0.1.0-74 and `sl7-ir-bridge` 0.1.0-13 or later from `omarchy update`).

1. On `linux-sl7`, snapshot (step 2 above), then install and rebuild:

   ```sh
   omarchy-pkg-add omarchy-sl7-dtbs linux-omarchy-v4l2loopback
   sudo /usr/lib/omarchy-surface-sl7/update-uki-dtbs --print
   sudo limine-mkinitcpio
   ```

   The limine-mkinitcpio output names the overlay (`romulus13 for linux-omarchy with the
   omarchy-sl7-dtbs overlay (7.3-106.1)`). A line saying the overlay does not apply or does
   not check out, or that linux-omarchy's `vd55g0` is not a reviewed source, means
   `linux-omarchy` keeps the stock trees: stop and keep that output.
2. Still on `linux-sl7`: `sudo sl7-doctor > ~/cam-1-doctor.txt; grep -E 'kernel trial|IR|vd55g' ~/cam-1-doctor.txt`.
   The `kernel trial` lines are PASS (INFO for the overlay), and face unlock on
   `linux-sl7` works as before (`sudo -k; sudo true`).
3. Boot `linux-omarchy` (step 5 above), then:

   ```sh
   cat /sys/firmware/devicetree/base/omarchy-sl7,dtbs-version; echo
   ls /sys/bus/i2c/drivers/vd55g0/           # a *-0010 entry
   cat /sys/module/vd55g0/srcversion         # D8D774DA3503A5F69364596
   sudo sl7-doctor > ~/cam-2-doctor.txt; grep -E 'IR|vd55g|kernel trial' ~/cam-2-doctor.txt
   journalctl -k -b -g 'vd55g0|cci|camss' > ~/cam-2-kernel.txt
   modinfo -n v4l2loopback                   # .../extramodules/v4l2loopback.ko*
   ```

   Then: `sudo -k; sudo true` unlocks with the face; `journalctl -b -u sl7-ir-bridge -g
   'emitter gate' > ~/cam-2-bridge.txt` shows `sensor bound to linux-omarchy's vd55g0,
   reviewed source`; `journalctl -k -b -g 'strobe'` shows the strobe limit; the lock screen
   unlocks with the face; the camera indicator lights during a scan; the front camera works
   in `sl7-camera-check` (about 30 fps, not 19). A `vd55g0` srcversion other than the one above
   makes the bridge refuse (password only) and the doctor warn: keep that output.
4. Rollback, on `linux-sl7`:

   ```sh
   omarchy-pkg-drop omarchy-sl7-dtbs linux-omarchy-v4l2loopback
   sudo limine-mkinitcpio
   ```

   The next image build removes `/var/lib/omarchy-surface-sl7/dtbs/linux-omarchy` and the
   `linux-omarchy` UKI gets the stock trees again. If `linux-omarchy` does not come up, the
   Limine default is still `linux-sl7`.

### 3c. Default kernel: `omarchy-surface-sl7-kernel`

With `linux-omarchy` installed next to `linux-sl7` (3b), which of the two Limine boots by
default is a choice, made with one command and not by the package. The package default
stays `linux-sl7` first (`set-boot-order`).

```sh
omarchy-surface-sl7-kernel status                  # BOOT_ORDER in effect, default, installed, running
sudo omarchy-surface-sl7-kernel linux-omarchy      # linux-omarchy first, linux-sl7 second
sudo omarchy-surface-sl7-kernel linux-sl7          # and back
sudo omarchy-surface-sl7-kernel linux-omarchy --dry-run   # the checks and the new order, nothing changed
```

**What it does.** It writes `BOOT_ORDER="<chosen>, <the other>, <the rest as it was>"` to
`/etc/default/limine` (read last by `limine-entry-tool`, so it beats every drop-in,
including Omarchy's `omarchy-defaults.conf`), adding a `*` if there is none: the
`linux-aarch64` rescue entry matches only that, so it always comes after both. For the
laptop, `linux-omarchy, linux-sl7, linux-omarchy-*, *, *fallback, Snapshots`. Then it
rebuilds the chosen kernel's boot image with `limine-mkinitcpio <kernel>`, which rewrites
`limine.conf` in `BOOT_ORDER` order. `default_entry` (Omarchy's template points it at the
first kernel entry) and the kernel command lines are not touched. If the chosen kernel is
not first in `limine-entry-tool --tree` afterwards, the old file comes back and the old
first kernel is rebuilt. The setting is compatible with Omarchy's own `omarchy kernel
set <kernel>` (it keeps the order of the other entries), and `omarchy kernel get` reads it.

**Checks before it changes anything** (errors stop it unless `--force`; warnings do not):

- the kernel is installed, and the boot loader is Limine;
- the device tree block of the UKI configuration the kernel's image will use lists
  romulus13 (`uki.conf`, or `/etc/omarchy-surface-sl7/uki-linux-omarchy.conf` for
  `linux-omarchy`), or the machine resets at boot;
- for `linux-omarchy`: `linux-omarchy-dtbs`' `/boot/dtbs/linux-omarchy/qcom/x1e80100-microsoft-romulus13.dtb`
  exists (else it would boot `linux-sl7`'s trees with no touchpad or touchscreen), and
  `iommu.passthrough=0` is in a `limine-entry-tool.d` drop-in (ours: 3b);
- warnings: no `omarchy-sl7-dtbs` or its overlaid tree missing (no IR camera, no face
  unlock; the password works), no `v4l2loopback` module for `linux-omarchy` (install
  `linux-omarchy-v4l2loopback`: the IR bridge cannot create its device), no second kernel.

**Which kernel's UKI gets which device trees does not depend on the order.** Every boot
image build runs the pre-hooks (3), and the mkinitcpio drop-in
`zz-omarchy-sl7-uki-config.conf` picks `uki-linux-omarchy.conf` for a kernel whose module
tree says `linux-omarchy` and `uki.conf` for every other (`linux-sl7`, `linux-aarch64`),
so both UKIs stay right whichever is first. The initramfs and firmware additions
(`zz-omarchy-surface-sl7.conf`, the `sl7-firmware` hook) are `mkinitcpio` drop-ins and
apply to every kernel's image, `linux-aarch64`'s too (every entry is optional there).
`iommu.passthrough=0` is in `[default]` and applies to every kernel (a no-op on the
others).

**Upgrades and Omarchy updates.** `set-boot-order` (scriptlet, every upgrade) leaves a
`BOOT_ORDER` that names `linux-sl7` alone. Omarchy 4.6's migrations that write
`BOOT_ORDER` (`1789325478`, once behind a marker, and it exits on anything but x86_64;
`1791077437`, N1x only) do not run on this machine, and its package drop-in
`omarchy-defaults.conf` is read before `/etc/default/limine`. A future migration that rewrites `/etc/default/limine` would show in
`sl7-doctor` (below): the `BOOT_ORDER` line reports the default kernel.

**On `linux-omarchy` as the default.** Works: touchpad, touchscreen, keyboard, Wi-Fi,
Bluetooth, audio, microphone, webcam, suspend, battery, and with `omarchy-sl7-dtbs` and
`linux-omarchy-v4l2loopback` face unlock (3b). Lost against `linux-sl7`: eDP VRR, and
`sl7-powermeter`'s PLD telemetry. `sl7-ir-bridge` (needs the `v4l2loopback` module of the
running kernel and trusts only a reviewed `vd55g0`), `omarchy-sl7-faceunlock`,
`omarchy-sl7-battery`, `sl7-doctor`'s device tree provenance check and the kernel test
entries (`omarchy-sl7-test-entry`: `linux-sl7` entries, inserted after the `linux-sl7`
entry wherever it is) do not assume which kernel booted; the doctor WARNs (v4l2loopback,
overlay, `BOOT_ORDER`) where a feature is gone.

**Runbook** (on the laptop, as the user; `omarchy-sl7-dtbs` and
`linux-omarchy-v4l2loopback` installed, a trial as in 3b already done):

1. Snapshot, and check the baseline:

   ```sh
   sudo OMARCHY_PATH=/usr/share/omarchy omarchy-snapshot create
   omarchy-surface-sl7-kernel status
   sudo sl7-doctor > ~/default-0-doctor.txt; tail -n 1 ~/default-0-doctor.txt
   ```

2. Switch (about a minute: it rebuilds the `linux-omarchy` UKI):

   ```sh
   sudo omarchy-surface-sl7-kernel linux-omarchy
   ```

3. Before rebooting, check (no FAIL, no `BOOT_ORDER` or `kernel trial` WARN):

   ```sh
   omarchy-surface-sl7-kernel status          # Default kernel: linux-omarchy
   sudo sl7-doctor > ~/default-1-doctor.txt; grep -E 'BOOT_ORDER|kernel trial|uki.conf|v4l2loopback' ~/default-1-doctor.txt; tail -n 1 ~/default-1-doctor.txt
   ```

4. Reboot, then `uname -r` (`7.3.6-29-omarchy`), `sudo sl7-doctor`, and the checks of
   3b step 6 (touchpad, touchscreen, Wi-Fi, audio, camera, `sudo -k; sudo true` for face
   unlock, a lid close).
5. Rollback: boot `linux-sl7` from the Limine menu (tap an arrow key from the Surface
   logo on; `quiet: yes` hides the menu otherwise, timeout 1 s) and, there,
   `sudo omarchy-surface-sl7-kernel linux-sl7`. The menu entry works even when
   `linux-omarchy` does not boot at all. `linux-aarch64` (no touchpad, no SL7 device
   trees) is the last resort, and the snapshot entry after it.

### 4. Touch

`iptsd` already ships `iptsd@.service` and `50-iptsd.rules`, which start
`iptsd@<hidraw>` for both devices (touchpad `045E:0C77`, touchscreen `045E:0C6E`) via
`iptsd-check-device`, so nothing needs enabling. Missing was the resume fix (run 5:
after resume the virtual touchpad went static while the raw HID node kept sending).
iptsd's own `system-sleep` script only re-triggers udev `add`, which does not restart a
running unit. Our hook, on `post`, schedules (`systemd-run --on-active=2`, so spi-hid has
re-initialised) `restart-iptsd`, which finds the hidraw nodes by `HID_ID` (vendor
`045E`, product `0C77`/`0C6E`) and restarts their `iptsd@dev-hidrawN.service`.

### 4b. Wi-Fi board data (`sl7-ath12k-board`)

Do not drop the `sl7-ath12k-board` hook because linux-firmware 20261019 "now has the SL7": its
`board-2.bin` carries the SL7's exact board name (`17cb:1107`, `qmi-board-id=255`) on the Samsung
Galaxy Book4 Edge calibration data (linux-firmware commit 575bbe3f), not the 3378 data we use.
Our hook appends the name to the 3378 entry, which comes first, so ath12k's first match should
keep our data (inferred, not tested). `sl7-doctor` only greps for the name, so it cannot tell
the two apart.

### 5. Wi-Fi/Bluetooth MAC

The WCN7850 has no burned-in address: ath12k invents a placeholder `00:03:7f:...` MAC each
boot and Bluetooth comes up unconfigured, ignored by BlueZ. The Surface UEFI variable
`MacAddressEmulationAddress` holds the dock Ethernet address; Wi-Fi is that value - 2 and
Bluetooth - 1 (the -2/-1 scheme: valeronm/sl7-mac's author, another SL7 13.8" X Plus owner in
bryce-hoehn/linux-surface-laptop-7#21, and Omarchy on the Surface Pro 11).

Since pkgrel 71 Omarchy's `microsoft-surface-snapdragon-addresses` sets them; it is a
dependency. Until then we shipped [valeronm/sl7-mac](https://github.com/valeronm/sl7-mac)
and `provides`d Omarchy's package, so Omarchy migration 1795337583 counted it as
installed and will not run again: the dependency is what installs it now. Both derive
the same addresses from the same bytes: the six bytes after efivarfs' four attribute bytes,
read most significant first, minus 2 for Wi-Fi and minus 1 for Bluetooth, with a borrow
across bytes. So the Bluetooth address, and with it every pairing, stays the same.
Differences: sl7-mac read the variable under its GUID (`b7f95555-...`), Omarchy takes the
first `MacAddressEmulationAddress-*`; sl7-mac staged a runtime `.link` under `/run` before
udev coldplug, Omarchy's udev rule sets the address with `ip link` as the interface is
added (and leaves an interface that is already up alone); Bluetooth goes through
`surface-bluetooth-address@hciN.service` (`btmgmt public-addr`) instead of sl7-mac's
Python mgmt helper.

Overrides: `SURFACE_WIFI_ADDRESS=` in `/etc/surface-wifi-address.conf` and
`SURFACE_BLUETOOTH_PUBLIC_ADDRESS=` in `/etc/surface-bluetooth-address.conf`. The upgrade
to pkgrel 71 turns an `ETH_MAC=` in `/etc/default/sl7-mac` into those two files (ETH_MAC -
2 and - 1), unless they exist, and then says the old file can go. `sl7-doctor` compares
the live Wi-Fi interface and Bluetooth controller with the derived (or overridden) values.
When NetworkManager has cloned a per-network address onto Wi-Fi, it accepts the address
Omarchy's udev program logged for this boot (`journalctl -b -t surface-wifi-address`).

### 6. Audio safety

WirePlumber never auto-selects `pro-audio`, but a stored or clicked selection is honoured
and Pro Audio bypasses the UCM mixer setup (a pre-7.1 kernel lost an owner's right
speakers this way, linux-surface#1590). WirePlumber 0.5 has no property to hide a
profile, so `guard-pro-audio.lua` (loaded from the conf.d snippet) matches the card by
`X1E80100` or `Romulus` in its names and (a) replaces a selected `pro-audio` with the
best other profile before it is applied, which also defeats a stored Pro Audio choice at
boot, and (b) reverts it if something sets Pro Audio on a running card. The profile still
appears in a mixer UI; selecting it is undone at once (a momentary switch is possible).
This is a belt and braces measure; never run a kernel without the 7.1 volume cap.

### 7. Firmware installer

```
sudo omarchy-surface-sl7-firmware --from-msi SurfaceLaptop7_ARM_Win11_26100_26.091.9400.0.msi
sudo omarchy-surface-sl7-firmware --from /path/to/stage      # stage/qcom/x1e80100/microsoft/...
omarchy-surface-sl7-firmware --status
```

Installs uncompressed into `/usr/lib/firmware/updates/qcom/x1e80100/microsoft/`: the zap
shader `qcdxkmsuc8380.mbn` (in `microsoft/`, not `Romulus/`, required) and the Iris video
firmware `Romulus/qcvss8380.mbn` (optional, see 7b). `updates/` is searched before
`/usr/lib/firmware`, so the kernel finds it at `qcom/x1e80100/microsoft/Romulus/qcvss8380.mbn`.

The DSP files, `Romulus/{qcadsp8380.mbn,adsp_dtbs.elf,qccdsp8380.mbn,cdsp_dtbs.elf}` and
`Romulus/{adspr,adsps,adspua,battmgr,cdspr}.jsn`, come from Omarchy's
`microsoft-surface-laptop-7-firmware` (a dependency since pkgrel 72), compressed as `.xz` under
`/usr/lib/firmware/qcom/x1e80100/microsoft/`. Its recipe pins each one to the same sha256 as our
list, so the bytes are the same (linux-sl7 has `CONFIG_FW_LOADER_COMPRESS_XZ`). The installer
skips such a file while the packaged copy decompresses to the pinned sha256 and installs it as
before otherwise (status: `ok (microsoft-surface-laptop-7-firmware)`). The upgrade to pkgrel 72
runs `omarchy-surface-sl7-firmware --retire-duplicates`. It moves our earlier `updates/` copies
of those nine files to `/var/lib/omarchy-surface-sl7/retired-firmware/`, but only the ones that
match the pinned sha256 and only when the packaged copy matches too. To put them back:
`sudo cp -a /var/lib/omarchy-surface-sl7/retired-firmware/. /usr/lib/firmware/updates/qcom/x1e80100/microsoft/`.

Two files stay ours, in `updates/`, ahead of the package's. The zap shader: the package
installs the Surface Pro 11's copy (`c89711a6...`), ours is the Surface Laptop 7's
(`b526e365...`). `qcvss8380.mbn`: the package's (`d52c2887...`) comes from the newer MSI
26.101.6391.0 and has not been tested with linux-sl7's Iris driver. Ours (`121d6864...`) is the
one hardware decode and encode were verified with (7b).

The offline installer ISO carries no Microsoft firmware, so it cannot carry that package. Its
offline mirror holds an empty placeholder of the same name, version 0
(`installer/placeholder-pkgs/`, never published to the omarchy-sl7 repository), which
satisfies the dependency. A fresh offline install then runs on the files
`qcom-firmware-extract` installed from the install stick into `updates/`, all of them, as
before pkgrel 72. The first online `omarchy update` (a `pacman -Syu`) sees Omarchy's
`microsoft-surface-laptop-7-firmware` as a newer version and replaces the placeholder; the two
own no common files. Our `updates/` copies of the DSP files stay where they are (same bytes,
loaded first) until the next omarchy-surface-sl7 upgrade retires them. `sl7-doctor` prints an
INFO line while the placeholder is installed.
Each file is checked against an embedded sha256 list (identical in MSI 26.091.9400.0 and
26.053.36539.0, the two known packages) before
anything is installed (all-or-nothing); `--allow-unverified` overrides for a newer MSI.
Microsoft replaces the driver MSI from time to time and the old URL then returns 404; `--help`
lists the known MSIs and their sha256, and a manually downloaded MSI that matches one of them
is accepted with `--from-msi`.
`--from-msi` first hashes a private copy of the MSI against the known sha256 values and refuses a
different file before `msiextract` parses it (unless `--allow-unverified`), then extracts as the
unprivileged user `nobody` into a directory only that user can write and takes ownership of the
result before reading it. It needs `msiextract` (msitools); pymsi is not supported. Afterwards it runs
`limine-mkinitcpio`, or `mkinitcpio -P`, unless `--no-rebuild`. Omarchy's own
`qcom-firmware-extract` (installed by Omarchy 4.5 on aarch64-qualcomm) takes the firmware names
from the running device tree and reads a Windows driver store, not the MSI; this tool needs no
Windows partition and checks each file against a known sha256, so use it for the SL7 (whether
Omarchy's extractor now lays out the SL7 files correctly has not been tested here).

### 8. Power (small, safe, partly opt-in)

- `99-omarchy-surface-sl7-power.rules`: on `change` of `qcom-battmgr-bat`, `power-event`
  runs `udevadm trigger --action=change` on `qcom-battmgr-usb` and `qcom-battmgr-ac`
  (those that exist), because the firmware sends no event for charger plug/unplug and
  UPower's OnBattery otherwise goes stale (Omarchy's shell never switches profiles).
  Root-owned paths only.
- Wi-Fi power save on battery, on by default with the power mode (`WIFI_PS=yes`). Omarchy
  ships `/etc/NetworkManager/conf.d/omarchy-wifi-powersave.conf` (`wifi.powersave = 2`,
  disable), and NetworkManager applies it every time a connection (re)associates, so a
  bench run on battery (bench v2, 30 min idle) found `wlan0 power save: off` 100% of the time
  although `omarchy-sl7-powermode` had asked for `on`: it only runs at boot (possibly before
  `wlan0` exists), on a battery event and after resume, and NetworkManager undid it at the next
  association. Three parts now cooperate:
  - `/usr/lib/NetworkManager/conf.d/zz-omarchy-sl7-wifi-powersave.conf` sets `wifi.powersave = 3`
    (enable; 0 default, 1 ignore, 2 disable). NetworkManager reads conf.d from every directory
    sorted by file name and later files win, so the name must sort after Omarchy's
    `omarchy-wifi-powersave.conf`; a `50-` name would lose. Run `sudo nmcli general reload conf`
    or reconnect after installing.
  - `/usr/lib/NetworkManager/dispatcher.d/90-omarchy-sl7-wifi-powersave` runs on `up` and
    `dhcp4-change` (also `dhcp6-change`, `reapply`) of a wireless interface and sets
    `iw dev <wlan> set power_save on` on battery or with the `power-saver` profile and `off` on AC
    otherwise, when `power.conf` has
    `ENABLE=yes` and `WIFI_PS=yes`. NetworkManager applies its own value during activation,
    before `up`, so the dispatcher has the last word. On AC (without `power-saver`) power save is
    therefore off again right after connecting.
  - `sl7-doctor` warns when power save is not on while on battery or in `power-saver` (`WARN`, not `FAIL`).
  Trade-off: a sleeping radio adds latency, tens of milliseconds on the first packet after the
  link idled (SSH keystrokes, game input, the first request of a page load). Omarchy disables
  power save for that reason and for Intel BE200/BE211 link drops; ath12k (WCN7850) on this laptop
  has the DTIM fix (linux-sl7 patch 0085, DTIM policy stick mode: the station follows the AP's
  DTIM interval), which is what makes power save usable there. Opt out: `WIFI_PS=no` stops the dispatcher and powermode, and
  `sudo ln -sf /dev/null /etc/NetworkManager/conf.d/zz-omarchy-sl7-wifi-powersave.conf` masks the
  drop-in (then Omarchy's 2 applies again). The older opt-in `sudo omarchy-surface-sl7-power
  wifi-powersave enable` still works: it writes `wifi.powersave = 1` (ignore) to `/etc`, which
  sorts after the shipped drop-in and wins, and `power-event` applies `iw` by power source.
- **AC/battery power mode** (`omarchy-sl7-powermode`, config
  `/etc/omarchy-surface-sl7/power.conf`, enabled by default; `ENABLE=no` turns it off).
  `power-event` runs it as root on every battery change event, at boot
  (`omarchy-surface-sl7-powermode.service`) and shortly after resume. On battery it caps every
  cpufreq policy's `scaling_max_freq` (2188800 kHz), caps the GPU devfreq `max_freq` at the
  middle entry of `available_frequencies`, turns Wi-Fi power save on and sets the platform
  profile to `low-power` if the kernel exposes one (linux-sl7 builds `surface_platform_profile` as a
  module, `CONFIG_SURFACE_PLATFORM_PROFILE=m`, but whether the SL7 binds it under a device tree
  boot is unverified, so this is normally a no-op). On AC all of it returns to hardware maximum, Wi-Fi power save off,
  profile `balanced`. Writes are idempotent. The user part, a user service
  (`omarchy-sl7-powermode.service`, enabled globally for `graphical-session.target`) subscribes
  to UPower's `OnBattery` over D-Bus and to Hyprland's socket, and switches `eDP-1` to 60 Hz on
  battery and back to the original rate on AC with `hyprctl eval hl.monitor(...)`
  (`hyprctl keyword` does not work with the Lua parser). It never edits `monitors.lua`. It
  re-applies after a config reload, which would otherwise undo the 60 Hz mode. The refresh
  switch is opt-in (`REFRESH_ON_BATTERY=60`): on the SL7 a rate change is a full modeset and the
  panel blanks for a few seconds on every plug/unplug, so the default leaves it alone. Animations and
  blur can optionally be switched off on battery (`DISABLE_*_ON_BATTERY=yes`). When the kernel
  runs with `msm.vrr_enabled=1` (the default, section 11b) it also sets Hyprland's `misc.vrr`
  (`HYPRLAND_VRR`: 1 always, 2 fullscreen only, empty or 0 leaves it alone).
  **Power profiles.** power-profiles-daemon has no real backend on ARM (placeholder
  drivers), so changing its `ActiveProfile` alone changes nothing. `omarchy-sl7-powermode` now
  reads the profile (never sets it) and picks the knobs from the power source and the profile:
  `power-saver` (either source) is stricter (`CPU_MAX_FREQ_POWERSAVER`, default 1708800 kHz;
  GPU at its lowest frequency; Wi-Fi power save on; optional parking with `PARK_POWERSAVER=yes`;
  animations and blur off through the user part, `DISABLE_*_POWERSAVER`; the refresh rate is
  left alone by default because VRR already idles at 24 Hz, `REFRESH_POWERSAVER=60` opts into
  a 60 Hz switch; installs that kept an older `/etc/omarchy-surface-sl7/power.conf` with
  `REFRESH_POWERSAVER=60` set `REFRESH_POWERSAVER=` there to turn it off), `performance` (either source) is uncapped like AC, and `balanced`
  keeps the battery caps on battery and uncapped on AC. The root side is a long-running
  `omarchy-sl7-powermode --system watch` (`omarchy-surface-sl7-powermode.service`) that applies
  at start and on each `ActiveProfile` change from PPD's D-Bus `PropertiesChanged`; plug/unplug
  and resume still arrive through udev and the sleep hook. The user watcher also follows the
  profile. `PROFILE_AWARE=no` goes back to source-only switching. `omarchy-sl7-powermode status`
  prints the profile, the level (`saver`, `perf`, `battery`, `ac`) and checks the caps against
  it; the applied values are in `/run/omarchy-surface-sl7/{mode,profile,level}`. The
  `omarchy-sl7-battery` package (the battery app) is the usual way to change the profile. Restart
  the user part after editing the config:
  `systemctl --user restart omarchy-sl7-powermode`. Check with `omarchy-sl7-powermode status`
  or `sl7-doctor`. Wi-Fi: NetworkManager re-applies its own setting when a connection is
  re-activated; the shipped drop-in and dispatcher script (above) make that setting
  `enable` and put the power-source policy back right after.
  **Omarchy 4.5 and the CPU caps.** `omarchy-power-profiles-daemon` (Omarchy 4.5) ships a cpufreq
  driver that caps `scaling_max_freq` itself (60% power-saver, 75% balanced) and re-applies
  it on resume. Two writers would fight, so the package ships the drop-in
  `/usr/lib/systemd/system/power-profiles-daemon.service.d/50-omarchy-surface-sl7.conf`
  (`ExecStart=/usr/lib/power-profiles-daemon --block-driver=cpufreq`) and the scriptlet runs
  `try-restart` on the daemon. If the daemon still reports `CpuDriver` `cpufreq`,
  `omarchy-sl7-powermode` leaves the CPU caps alone, `status` and `sl7-doctor` name the owner,
  and the root watcher re-applies when the daemon's bus name reappears.
  `omarchy-sl7-preupdate-check` (read-only; `--fix` runs `pacman -D --asexplicit` on
  `systemd-ukify` and `python-gobject` if they are only dependencies) checks this, the
  explicit-install state and the Face Unlock lock overlay before an Omarchy update.
- **Bag guard** (`omarchy-sl7-bag-guard`, unit `omarchy-surface-sl7-bag-guard.service`, enabled by
  default, config `/etc/omarchy-surface-sl7/bag-guard.conf`). A backstop for a laptop that is
  awake in a bag: logind normally suspends on lid close, and this acts only when that did not
  happen. It polls every 15 s (sleeping in between, no wake-ups while suspended) and acts only
  while the lid is closed (logind `LidClosed`), no power source is online (any non-battery
  supply in `/sys/class/power_supply` with `online` set) and no external display is connected
  (a non-`eDP` connector with `status` `connected`), so docked or clamshell use is never
  touched. Anything it cannot read counts as "do not act". After `AWAKE_GRACE_S` (120) seconds
  awake in that state it runs `systemctl suspend`. After `MAX_SUSPEND_FAILS` (3) suspend
  attempts in a row that did not complete (`systemctl` error, or `/sys/power/suspend_stats/success`
  did not grow) it logs loudly and runs `systemctl poweroff` (there is no hibernation); a
  thermal zone above `TEMP_LIMIT_C` (60) for `TEMP_GRACE_S` (60) seconds in the same state
  powers off too. `ACTION_ON_FAIL=suspend-only` never powers off. Counters reset when the lid
  opens, a charger or external display appears, or a suspend succeeds. Every action and every
  change of decision is logged, not every poll. Check:
  `omarchy-sl7-bag-guard --check` (lid, power, displays, every thermal zone, the decision; it
  never acts; works as a normal user), `journalctl -t omarchy-sl7-bag-guard`, `sl7-doctor`.
  The unit runs sandboxed: `ProtectSystem=strict`, `NoNewPrivileges`, an empty
  `CapabilityBoundingSet`, `RestrictAddressFamilies=AF_UNIX`, `ProtectKernelTunables`,
  `ProtectControlGroups`, `LockPersonality`, `RestrictRealtime`, native syscalls only. It still
  reads `/sys` and `/proc` and asks logind and PID 1 over D-Bus (root is authorised by uid).
  Check that power off still works without capabilities:
  `sudo systemd-run --wait --pipe -p CapabilityBoundingSet= -p NoNewPrivileges=yes busctl call org.freedesktop.login1 /org/freedesktop/login1 org.freedesktop.login1.Manager CanPowerOff`
  should print `s "yes"`.
  `ENABLED=0` leaves the service running but idle; `systemctl disable --now
  omarchy-surface-sl7-bag-guard` removes it.
- **Low-battery poweroff** (`/etc/UPower/UPower.conf.d/50-sl7-low-battery.conf`, a conffile, and
  `/usr/lib/systemd/system-sleep/zz-low-battery-poweroff`). UPower's default
  `CriticalPowerAction=Auto` requested a plain suspend at 0%, and the machine then looped
  suspend/wake until it browned out (a brownout can leave the touchpad dead until an EC drain).
  The drop-in sets `PercentageLow=20`, `PercentageCritical=8`, `PercentageAction=5` and
  `CriticalPowerAction=PowerOff`. The hook runs after every resume and, when the battery is at or
  below 5% and `Discharging`, logs to the journal (`journalctl -t sl7-lowbatt`) and runs
  `systemctl --no-block poweroff`; it always exits 0. There is no RTC wake alarm and hibernate is
  untested on the SL7, so power off is the only critical action used. Dry run, changing nothing:
  `sh /usr/lib/systemd/system-sleep/zz-low-battery-poweroff check`, or with
  `LOWBATT_THRESH=100` to see `WOULD POWER OFF` while discharging. A real drain to 5% on battery
  has not been tested yet.

### 8f. Touchpad defaults (tap-to-click off)

Hyprland's default tap-to-click gave false left clicks and repeated right clicks (a
two-finger tap) during two-finger scrolls on the SL7. Omarchy's defaults
(`default/hypr/input.lua`) belong to `omarchy-settings` and `~/.config/hypr/input.lua` is the
user's own file, so there was no existing mechanism: `omarchy-sl7-touchpad-defaults` (run by
`omarchy-sl7-touchpad-defaults.service`, a user unit wanted by `graphical-session.target`, so
it covers new installs at first login and existing ones at the next login after the update)
appends

```
hl.config({ input = { touchpad = { tap_to_click = false } } })
```

to `~/.config/hypr/input.lua` under a comment, once, and applies it to the running Hyprland
with `hyprctl eval` (never a config reload). It does nothing while `input.lua` is missing
(retried at the next login) or when `input.lua` already sets `tap_to_click` itself, and after
the first run a state file (`~/.local/state/omarchy-surface-sl7/touchpad-defaults`) stops it
from ever editing the file again, so removing the block or setting `true` sticks. The block is
Lua in the user's file, so anything below it wins. Run it by hand with
`omarchy-sl7-touchpad-defaults`, preview with `--check`. `sl7-doctor` warns while it is pending.

### 8h. USB runtime PM (opt-in): `sl7-usb-rpm`

Off by default. The dwc3 core calls `pm_runtime_forbid()` at probe, so the three controllers sit
at `power/control = on` and never suspend. Awake that keeps their interconnect votes (the
`a400000` and `a800000` controllers each vote 1 GB/s average, 2.5 GB/s peak on DDR), their
GDSCs and their PHY and master clocks on. Setting `auto` lets `dwc3-qcom` runtime-suspend them
when nothing is attached or busy (its suspend path drops those votes and has wake IRQs on the
DP/DM/SS lines). The estimated gain is 50 to 200 mW for all three; not measured on the SL7.

```
sl7-usb-rpm status
sudo sl7-usb-rpm enable a400000 [--record]    # runtime only, until reboot
sudo sl7-usb-rpm enable a600000 --record --force  # USB-C from boot: see the finding below
sudo sl7-usb-rpm disable a400000 [--forget]   # write power/control=on again
sudo sl7-usb-rpm enable-all-tested            # what the udev rule does at boot
```

Controllers: `a400000.usb` is `usb_mp`, the USB-A port behind the PTN3222 repeater;
`a600000.usb` and `a800000.usb` are the two USB-C ports. Put a stick in each port and look at
`lsusb -t` to confirm which is which. The `.usb` suffix is optional.

- `enable` writes `power/control = auto` and `power/autosuspend_delay_ms` (default 2000, from
  `usb-rpm.conf`) for the controller and its xHCI child, one controller per call, after a
  `sync`. It changes nothing on disk.
- `--record` adds the controller to `USB_RPM_TESTED_OK` in `/etc/omarchy-surface-sl7/usb-rpm.conf`
  (a pacman backup file). Only listed controllers get `auto` at boot: the udev rule
  `80-omarchy-sl7-usb-rpm.rules` runs `sl7-usb-rpm udev-env` on the controller and xHCI platform
  devices (`add` and `bind`; `bind` comes after the probe that forbids runtime PM) and sets the
  attributes only when that prints a match. The shipped list is empty, so the rule does nothing
  until you opt in.
- `--record` is refused for the USB-C controllers (`a600000`, `a800000`) unless `--force` is also
  given; `--force --record` sets `USB_RPM_FORCE_TYPEC=1` in `usb-rpm.conf`. At boot (the udev rule
  and `enable-all-tested`) a listed USB-C controller is skipped, with a message in the journal,
  unless that variable is 1. Plain `enable` (until reboot) is always allowed.
- `disable` writes `on` (the rollback). `--forget` also drops it from the list. To turn it all off,
  empty `USB_RPM_TESTED_OK` and reboot.

**Warning.** Val Packett's Dell Latitude 7455 (same SoC family) shut the whole machine down with
runtime PM on all four of its controllers and was fine with three (lore
`20260221105245.19328-1-daniel@quora.org`, Linaro arm64-laptops issue 14). Never enable them all
at once to try. Save your work, enable one controller, use it (plug and unplug, a DP alt mode
monitor, charging and USB-C role swaps, wake from suspend by a USB keyboard), then `--record` it
and go on to the next. The SL7 has three dwc3 controllers in use (the fourth, `usb30_tert`, is
unused), which is not the 7455 layout, so nothing here says that all three are safe.

**Finding: USB-C from boot (SL7, kernel 7.2.8-17).** Runtime PM on a USB-C controller enabled at
runtime after boot works: wake on plug, idle and re-suspend were all verified on `a600000`. But
recording it so it applied from boot left both USB-C ports unable to enumerate, and one boot logged
`xHCI host controller not responding, assume dead` / `HC died` on `xhci-hcd.4.auto`. Forgetting it
(`sudo sl7-usb-rpm disable a600000 --forget`) and waking the controller restored both ports. USB-A
(`a400000`) from boot is fine. Hence the `--force` guard above: use plain `enable` for USB-C, or
accept that a forced record may leave the USB-C ports dead until you forget it.

Measuring one controller with `sl7-powermeter` (SYS rail, battery, same Wi-Fi, backlight pinned at
30%, nothing plugged into the ports being tested):

```
sl7-powermeter --log usb-a1.jsonl --seconds 180 --label usb-on     # baseline, control=on
sudo sl7-usb-rpm enable a400000
sleep 30                                                           # let it suspend
sl7-usb-rpm status                                                 # runtime_status must be suspended
sl7-powermeter --log usb-b1.jsonl --seconds 180 --label usb-auto
sudo sl7-usb-rpm disable a400000
sl7-powermeter --log usb-a2.jsonl --seconds 180 --label usb-on
sl7-powermeter --compare usb-a1.jsonl usb-b1.jsonl                 # then a2 against b1
```

Alternate A B A B for three rounds and treat a difference below about twice the run-to-run spread
as no change. If `runtime_status` stays `active`, something is holding the controller (a plugged
device that does not autosuspend, or a hub): unplug everything from that port and retry. Next
controller only after this one looks fine.

### 8i. Real refresh rate: `sl7-vrr-rate`

`hyprctl monitors` shows the mode rate (120) whether or not VRR works, and the kernel's vblank
counters stop when nobody holds a vblank reference. `sl7-vrr-rate` measures the rate at the panel
side of the pipe.

```
sl7-vrr-rate -s 10                 # vblank wait loop, no root
sudo sl7-vrr-rate --hw -s 10       # DPU hardware frame counter, read-only
sl7-vrr-rate --json -s 10          # one JSON object, for logs
```

- **vblank (default).** Loops `DRM_IOCTL_WAIT_VBLANK` (relative 1) on the eDP card and timestamps
  each return in userspace. The kernel's vblank timestamps assume the fixed mode rate, so only the
  userspace clock is used. It holds a vblank reference (the vsync IRQ stays on) but causes no
  commits. It finds the CRTC of eDP with read-only mode ioctls (`--crtc N` overrides). Output is
  the effective rate over the window plus the interval spread.
- **`--hw` (root).** Maps the eDP INTF block (INTF_5, physical `0x0AE3A000`) through `/dev/mem`
  with `PROT_READ` only and reads `INTF_FRAME_COUNT` (offset `0x0AC`) once a second; it also
  prints `INTF_AVR_CONTROL`, `INTF_AVR_MODE` and the AVR VTOTAL to VSYNC period ratio (about 5.0
  with AVR programmed). It never writes. It refuses to run unless the device tree has the DPU at
  `0x0ae01000` and an enabled eDP controller with an aux-bus panel at `0x0aea0000`, the DPU and
  its parent are runtime-active, eDP is connected and enabled, `INTF_VSYNC_PERIOD_F0` is non zero
  and the frame counter is enabled. Run it with the screen on: reading a powered-down DPU can
  hang the SoC. It needs `CONFIG_STRICT_DEVMEM` without `IO_STRICT_DEVMEM` (the ALARM config).

#### VRR test procedure

Plan: three readings of the refresh rate, an eyes-on flicker check, then a power A/B. All legs on
the default entry; the "off" comparison needs a boot without `msm.vrr_enabled=1` (see "Turning VRR
off" in section 11b).

1. Boot the normal linux-sl7 entry (VRR is on by default, section 11b). Check that
   `/sys/module/msm/parameters/vrr_enabled` is `Y`, `sl7-doctor` shows `vrr_capable=1`, and
   `hyprctl getoption misc:vrr` reads 1.
2. Kernel: `sudo sl7-vrr-rate --hw -s 10` hands-off. Expect `avr_ctrl` bit 0 = 1, mode 0, ratio
   about 5.0. If AVR is not programmed, the gating chain failed (`crtc_state->vrr_enabled`, the
   EDID monitor range). If it is programmed but idle still reads 120 Hz, look at bit 31 of
   `avr_ctrl` (status) and report it.
3. Live rate with `sl7-vrr-rate` (either method): hands-off, expect about 24 Hz with a blip a
   minute from the bar clock; with the mouse circling, about 120 Hz; `mpv --video-sync=display-resample`
   on a 24 fps file, 24 or 48 Hz; and one run with VRR turned off, 120 Hz.
4. Hyprland VRR on and off at runtime, never written to your config:

   ```
   hyprctl eval 'hl.config({ misc = { vrr = 0 } })'
   hyprctl eval 'hl.config({ misc = { vrr = 1 } })'
   hyprctl getoption misc:vrr -j | jq .int
   ```

   The user service of `omarchy-sl7-powermode` sets `misc.vrr` from `HYPRLAND_VRR` when
   `msm.vrr_enabled=1` is set and re-applies it after a config reload, so for the `vrr 0` legs set `HYPRLAND_VRR=` (empty)
   in `/etc/omarchy-surface-sl7/power.conf`, restart it (`systemctl --user restart
   omarchy-sl7-powermode`) and switch by hand. Use `vrr = 1` only: a VRR change is a full modeset
   (the panel blanks for a few seconds), and `vrr = 2` would modeset on every fullscreen toggle.
5. Flicker check at the low rate (eyes on the panel, the 24 Hz floor of an LCD can pulse in dark
   grey): with `vrr = 1`, hands-off, show a static dark grey full screen and a grey gradient, for
   example `mpv --fs --no-osc --keep-open=always 'av://lavfi:color=c=0x303030:s=2304x1536:d=0.1'`
   and the same with `gradients=s=2304x1536:speed=0`. While it is up, confirm with
   `sl7-vrr-rate` from another terminal that the rate really is low (move nothing). Look for
   flicker or brightness pulsing, black frames, cursor lag. If it flickers, the minimum rate
   needs raising (a kernel parameter clamp or an EDID override with a 30 or 40 Hz range; not
   part of this package yet).
6. Power A/B with `sl7-powermeter`, battery, backlight 30%, same Wi-Fi, nothing playing, three
   alternating rounds, the live rate logged next to each run:

   ```
   sl7-powermeter --log vrr-a1.jsonl --seconds 180 --label vrr0-120hz   # (a) misc.vrr 0, 120 Hz
   sl7-powermeter --log vrr-b1.jsonl --seconds 180 --label vrr0-60hz    # (b) misc.vrr 0, 60 Hz mode
   sl7-powermeter --log vrr-c1.jsonl --seconds 180 --label vrr1-120hz   # (c) misc.vrr 1, 120 Hz
   sl7-vrr-rate -s 20                                                   # beside each run
   sl7-powermeter --compare vrr-a1.jsonl vrr-c1.jsonl
   ```

   The 60 Hz leg is a modeset: use `REFRESH_ON_BATTERY=60` in `power.conf` with the machine on
   battery (the powermode service does the switch), and set it back to empty afterwards. Then one
   leg of (a) on the normal entry to check that patch 0024 costs nothing when off, then a
   30 minute `sl7-powertest idle` run of the winner against (a). Expect (c) to beat (a) by
   roughly 0.35 to 0.5 W if AVR works (an estimate from the 60 Hz difference, not a measurement).

### 8j. Cluster parking (opt-in): `sl7-park`

Off by default. With `PARK_ON_BATTERY=yes` in `/etc/omarchy-surface-sl7/power.conf`,
`omarchy-sl7-powermode` calls `sl7-park apply battery|ac` on every plug, unplug, boot and resume.
On battery it confines `user.slice` and `system.slice` to the CPUs of cluster 0 with systemd
`AllowedCPUs` (`systemctl set-property --runtime`, so nothing survives a reboot); on AC, or when
the option is `no`, it restores all CPUs. The cluster layout is read from sysfs (each cpufreq
policy's `related_cpus`), never hard-coded: an X1P-64-100 shows 0-3, 4-6 and 8-10 (CPU7 and
CPU11 fused off), an X1E-80-100 shows 0-3, 4-7 and 8-11. Kernel threads, IRQs and anything outside
the two slices keep their affinity.

```
sl7-park status                       # cluster map, park target, state, AllowedCPUs and effective cpuset
sudo sl7-park on                      # park now (manual test; ignores power source and config)
sudo sl7-park off                     # restore, only if sl7-park parked
sudo omarchy-sl7-powermode battery    # the normal path: honours PARK_ON_BATTERY
```

`omarchy-sl7-powermode status` prints a `park:` line. `omarchy-sl7-powermode auto` exits early when
`ENABLE=no` and then does not restore a manual park: run `sudo sl7-park off`.

Expected gain: about 0 at idle (the two idle clusters already sit in their deepest idle state,
RUNTIME-PLAN 4.6), up to about 0.3 W under bursty light load (browsing, chat, a terminal), where
the wakeups of three clusters collapse onto one [estimate]. Risk: latency under bursts. Everything
shares the 4 CPUs of cluster 0, so a build, many busy tabs or a
video call queues behind the rest where it would have spread over 10 cores. Turn it off with
`PARK_ON_BATTERY=no` and `sudo sl7-park off`.

Test (battery, backlight pinned, same Wi-Fi, same fixed light workload such as a looped browser
page or `mpv` of a local file, 10 minutes of warm-up):

```
sl7-powermeter --log unparked-1.jsonl --seconds 180 --label unparked   # three runs each, alternating
sudo sl7-park on
sl7-park status                                   # system.slice and user.slice effective cpuset = cluster 0
sl7-powermeter --log parked-1.jsonl --seconds 180 --label parked
sudo sl7-park off
sl7-powermeter --compare unparked-1.jsonl parked-1.jsonl
```

Compare `SYS` and `CPU_CLUSTER_0/1/2` (clusters 1 and 2 should fall), first at idle (expect no
difference) then under the workload. Also read the idle residency of the clusters in
`/sys/kernel/debug/pm_genpd/power-domain-cpu-cluster{1,2}/idle_states` (root) and watch for
latency: `sl7-proftop` while parked shows where the time goes.

### 8k. Front webcam: `sl7-camera-tuning`, `sl7-camera-check`

The front camera is an OmniVision OV02C10 (ACPI `MSHW0470`), 2 lanes on CSIPHY4, one mode,
1928x1092 at 30 fps, 10-bit Bayer. It reaches applications through libcamera's simple pipeline
and its software ISP (GPU debayer by default since libcamera 0.7.0), then PipeWire.

Out of the box libcamera has no tuning for this sensor, so the picture has no colour correction.
Microsoft ships a tuning for it in the Surface driver package. It is Microsoft's, so it is
never part of this package or this repository; `sl7-camera-tuning` reads it from the driver
package you downloaded and writes a libcamera tuning file on your machine only.

The tuning is generated automatically at install: `omarchy-surface-sl7-firmware` keeps the camera
file from your MSI and runs `sl7-camera-tuning --if-missing --quiet`, and the package scriptlet
does the same on install and upgrade when the kept file exists but the tuning does not. An
existing `/etc/libcamera/ipa/simple/ov02c10.yaml` is never overwritten. Run `sl7-camera-tuning`
yourself to regenerate it or to change the options below. Clean installs from the installer
stick need nothing: the stick carries the camera file from your MSI, the live system hands it to the
installer with the firmware, and `omarchy-surface-sl7-camera-stage.service` builds the tuning on first
boot and deletes the staged copy. If the stick was written without it, run
`sudo omarchy-surface-sl7-firmware --from-msi FILE` once.

Two parts:

1. **libcamera 0.7.2-4.3 or later from the omarchy-sl7 repository** (package `libcamera-sl7`
   builds the usual `libcamera`, `libcamera-ipa`, `libcamera-tools`, `gst-plugin-libcamera` and
   `python-libcamera`). It adds the OV02C10 camera sensor helper (analogue gain in 1/16 steps,
   10-bit black level 64, from upstream patch 28362), without which AGC does not run. It is a
   plain update: `omarchy update`. 4.2 adds a faster AGC start, a statistics window fix for the
   GPU path and reading the contrast and saturation defaults from the tuning file (see
   `pkgs/libcamera-sl7`); 4.1 is enough for colour correction alone. 4.3 stops libcamera from
   registering the infrared camera at all (see "The IR camera is not a libcamera camera" below).
2. **The tuning file**, built from the Microsoft driver package:

```
sudo omarchy-surface-sl7-firmware --from-msi SurfaceLaptop7_ARM_Win11_26100_26.091.9400.0.msi
                                  # also keeps the camera tuning in /var/lib/omarchy-surface-sl7/camera/
                                  # and generates the tuning file from it (skipped if one exists)
sudo sl7-camera-tuning            # regenerate or adjust: uses that copy (or: --from-msi FILE.msi, --bin FILE;
                                  # it never goes looking for an MSI in ~/Downloads or the current directory)
systemctl --user restart pipewire wireplumber
sl7-camera-check                  # frames, logs and a CPU/power sample into ~/sl7-camera-<time>/
                                  # (picks the RGB camera by id, not by `cam -c1`)
```

`sl7-camera-tuning` options:

| Option | Meaning |
|---|---|
| `--blend X` | Strength of Microsoft's colour matrices, 0 (none) to 1 (full). Default 0.6, chosen on the SL7 (0.7 left skin slightly reddish). Full strength gave a green tint and noise with libcamera's grey-world white balance on a comparable Dell sensor; 70% was the usable setting there. |
| `--set N` | Which illuminant set to use (default 1). `--list` shows what the file holds. |
| `--contrast X` | Default contrast, 0 to 2 (1 = none). Default 1.2. Written to the `Adjust` block; needs libcamera 0.7.2-4.2 or later (older versions ignore it). Applications that set the contrast control still win. |
| `--saturation X` | Default saturation, 0 to 2 (1 = none). Default 1.05, chosen on the SL7 with blend 0.6. Same rules as `--contrast`. |
| `--black-level N` | Override the black level (16-bit scale, 4096 = 64 of 1023). Default: the sensor helper's (4096). See below before changing it. |
| `--dry-run` | Print the tuning file to your terminal instead of writing it. |
| `--if-missing` | Do nothing (exit 0, one line) if the tuning file already exists. Used by the installers; never overwrites your file. |
| `--quiet` | Print only warnings and errors. |
| `--list` | Print the sets found with their colour temperature ranges and matrices. |
| `--status` | What is installed, the blend used, whether libcamera has the sensor helper. |
| `--from-msi FILE`, `--bin FILE` | The only sources besides the kept copy. The MSI must match the pinned sha256 and is extracted as `nobody`; the `.bin` must match the known sha256 before anything parses it. |
| `--allow-unverified` | Accept an MSI or `.bin` whose sha256 is not the pinned one (`--force` does this too, and also overwrites a tuning file not written by this tool). Without it the tool refuses. |
| `--remove` | Delete the tuning file (libcamera falls back to no correction); `--purge` also deletes the kept copy of Microsoft's file. |

Black level: dark frames from this sensor measured about 66 on the green and blue channels at
10 bits, a little above the helper's 64 (4096). Raising it to 4352 (68) would lift the blacks
slightly, but only do it after you have measured your own unit: run `sl7-camera-check` and cover
the lens with something opaque when it asks (tape works; a partly covered lens measures a scene,
not the black level). It prints the per-site mean of the dark raw frames at 10 bits (the `raw-dark`
lines in its summary). If the dark means sit at 66 or more on every site, then
`sudo sl7-camera-tuning --black-level 4352` is reasonable; otherwise leave the default.

Where it writes: `/etc/libcamera/ipa/simple/ov02c10.yaml`. libcamera 0.7.2 looks for
`<sensor model>.yaml` in `$LIBCAMERA_IPA_CONFIG_PATH`, then `/etc/libcamera/ipa/<ipa>/`, then
`/usr/share/libcamera/ipa/<ipa>/`, with `simple` as the IPA name of the software ISP. The file
lists `BlackLevel`, `Awb`, `Ccm`, `Adjust` and `Agc` (0.7.2 has no other keys for them: grey-world
white balance and the built-in exposure control). The software ISP's colour matrix has a CPU or
GPU cost, which is why libcamera only enables it for a tuned sensor.

How the colour matrices are taken from Microsoft's file: each colour temperature range has one
3x3 matrix; the matrices of a set are stored back to back, the ranges just in front. The tool
accepts a set only if every row sums to 1, the values are sane, the ranges form an increasing
chain from about 1 K to at least 8000 K, and there is one range per matrix, and it refuses to write
anything otherwise. The gaps between ranges are taken to be interpolation zones (the usual Chromatix layout);
the tool reproduces that by emitting each matrix at both ends of its range (flat inside, linear between). A black level and
white balance reference could not be identified in the file, so libcamera's own are used.

Known limits: libcamera's EGL (GPU) debayer has an open bug where the white balance gain does not
fully reach the blue channel on some sensors (libcamera issue 355); if the picture is yellow-green
under the GPU path but fine with `LIBCAMERA_SOFTISP_MODE=cpu`, it is that. To force the CPU path
for PipeWire: `systemctl --user edit wireplumber` and add
`[Service]` / `Environment=LIBCAMERA_SOFTISP_MODE=cpu`.

#### The IR camera is not a libcamera camera

The Surface Laptop 7 has two sensors on the same CAMSS media device: this OV02C10 and the VD55G0
infrared camera that `sl7-ir-bridge` streams on demand for face unlock. With libcamera
0.7.2-4.2 and older the simple pipeline registered both, so `cam -l` listed the IR camera too
(sometimes as camera 1), and PipeWire (WirePlumber's libcamera monitor) or a `cam -c1` run enabled
and held the IR media links. `sl7-ir-bridge` then failed every session with `enable link 1:1 ->
13:0: Device or resource busy` and face unlock (sudo, lock screen) stopped working until
`systemctl --user restart pipewire wireplumber` and `sudo systemctl restart sl7-ir-bridge`.

Two layers prevent that:

1. **libcamera-sl7 0.7.2-4.3** skips sensors named `vd55g*` in the simple pipeline handler
   (patch 0005), so nothing that uses libcamera can see or acquire the IR camera, and `cam -l`
   lists only the RGB camera. This is the real fix: a WirePlumber rule cannot stop libcamera
   itself from enumerating a sensor, and the enumeration is what sets up the links.
2. **`/usr/share/wireplumber/wireplumber.conf.d/51-omarchy-surface-sl7-ir-camera.conf`** (this
   package) is the second line of defence for any other libcamera build: `monitor.libcamera.rules`
   disables the device whose model is `vd55g*` (or whose id ends in `camera@10`), and
   `monitor.v4l2.rules` disables the PipeWire nodes of the `qcom-camss` video nodes (raw capture
   nodes; the RGB camera comes through libcamera) and of the `SL7 IR Camera` loopback. The loopback
   is hidden on purpose: v4l2loopback has one capture client, so a browser that opened it through
   PipeWire would start a bridge session (the IR emitter would flash) and howdy would then fail
   with EBUSY. howdy opens `/dev/v4l/by-id/sl7-ir-camera` directly; the rules do not affect it.
   Restart `pipewire wireplumber` (or log out and in) after the upgrade.

`sl7-doctor` flags a bridge that is stuck (section 11), and `omarchy-sl7-faceunlock status` shows
the same with the holders.

#### sl7-doctor and the IR emitter gate

`sl7-ir-bridge` refuses to arm the IR emitter unless the sensor's bound driver is one it trusts:
`linux-omarchy`'s `vd55g0` at a reviewed source (`/sys/module/vd55g0/srcversion` in the bridge's
list; that source holds the strobe to Windows' timing), or the safety-revised `vd55g` of
`omarchy-sl7-camera-dkms` (`/sys/module/vd55g/parameters/omarchy_sl7_ir_safety` at least 1). It
does not check on linux-sl7, whose own driver has the timing caps and which is recognised by
`/usr/lib/modules/<release>/pkgbase`. `sl7-doctor` mirrors this, warn only, with the same list
of reviewed sources (a test keeps the two in step):

- linux-sl7: one `INFO` line, nothing else is checked;
- any other kernel, with the running tree describing the IR sensor (`omarchy-sl7-dtbs`), the
  camera device tree of the DKMS route active (marker ends `+camera-dkms`) or an IR sensor
  subdevice present: `vd55g0` bound at CCI0 `0x10` at a reviewed srcversion, or `vd55g` bound
  there with the safety revision >= 1; with the sensor described but nothing bound, a warning
  that CAMSS holds back the front camera too;
- with `sl7-ir-bridge` installed: `/run/sl7-ir-bridge/untrusted-driver` (the bridge refused a
  session) is absent.

Read-only checks on the laptop, one at a time: `sl7-doctor | grep -i -E 'IR|vd55g'`,
then `cat /usr/lib/modules/$(uname -r)/pkgbase`, then `ls /run/sl7-ir-bridge/`.
`tests/doctor-provenance.sh` covers the cases with fixture trees.

#### Using the camera in a browser

The camera is a libcamera device behind PipeWire, so a browser has to use the PipeWire camera
portal, which needs `pipewire-libcamera`, `wireplumber` and `xdg-desktop-portal` (all part of an
Omarchy install except `pipewire-libcamera`: `sudo pacman -S pipewire-libcamera`, then
`systemctl --user restart pipewire wireplumber`). These settings were not verified on the SL7 yet.

- **Chromium:** open `chrome://flags/#enable-webrtc-pipewire-camera`, set it to Enabled and relaunch.
  Permanently: add `--enable-features=WebRtcPipeWireCamera` to `~/.config/chromium-flags.conf`.
- **Firefox:** `about:config`, set `media.webrtc.camera.allow-pipewire` to `true`, restart Firefox.
- **Zen** (Firefox based): the same `about:config` setting.

Choose **720p** in the web app's video settings (Meet, Teams, Jitsi and Zoom all have a resolution
or quality setting): the software ISP cost grows with the pixel count, and the sensor's single mode
is 1928x1092, so 720p is a downscale that saves power and CPU/GPU load. `sl7-camera-check` takes a
1920x1080 and a 1280x720 frame next to each other so you can see whether 720p crops or scales.

### 9. Upstream leaf

`surface-laptop-7.sh` (installed under `/usr/share/doc`) is an Omarchy-style
`install/hardware/microsoft/surface-laptop-7.sh` doing the same via drop-ins, for
upstreaming. The package does not run it.

### 7b. Hardware video (Iris)

linux-sl7 7.2.8-13 and later (7.2.15-31 now) enable the Iris codec (patch 0086) with the Microsoft signed
`qcom/x1e80100/microsoft/Romulus/qcvss8380.mbn`. Get it with `omarchy-surface-sl7-firmware`
(the file is optional there, so a staging directory made before it existed still installs); the
installer kit stages it too. It is not in the initramfs hook on purpose: `iris` is a module that
loads after the root filesystem is mounted, like the ADSP and CDSP images that the hook also
leaves out. Generic Qualcomm images (`qcom/vpu/vpu30_p4.mbn` and friends) may exist in
`linux-firmware-qcom`; they are signed for other boards and the SL7 uses the OEM signed file, as
Surface firmware is OEM signed.

The result is two V4L2 stateful (memory-to-memory) devices, `qcom-iris-decoder` and
`qcom-iris-encoder`. Decode: H.264, HEVC, VP9, AV1. Encode: H.264, HEVC. It is not VA-API, so
apps need a V4L2 path. Examples (copy mode, because the frames go back to system memory):

```
mpv --hwdec=v4l2m2m-copy clip.mp4
ffmpeg -c:v h264_v4l2m2m -i clip.mp4 -f null -          # decode (also hevc_v4l2m2m)
ffmpeg -i clip.mp4 -c:v h264_v4l2m2m -b:v 8M out.mp4    # encode (also hevc_v4l2m2m)
gst-launch-1.0 filesrc location=clip.mp4 ! qtdemux ! h264parse ! v4l2h264dec ! fakesink
gst-launch-1.0 videotestsrc num-buffers=300 ! video/x-raw,format=NV12 ! v4l2h264enc ! h264parse ! fakesink
```

(`h264_v4l2m2m` and `hevc_v4l2m2m` need an ffmpeg built with `--enable-v4l2-m2m`; Arch Linux ARM's
is. Use `v4l2h265dec` and `v4l2h265enc` for HEVC in GStreamer. AV1 and VP9 decode need a
GStreamer or ffmpeg build whose V4L2 decoder lists those formats.) Browsers: Firefox has an
ffmpeg V4L2-M2M decode path (since 116, written for the Raspberry Pi); Mozilla bug 1852765
reports it listed as supported but not used with the Qualcomm Venus decoder, so assume software
decode in Firefox until `about:support` shows otherwise. Chromium's V4L2 video decoder is
a ChromeOS feature: on ARM Linux it is not officially supported and needs your own build with
`use_v4l2_codec=true`. Do not expect browser hardware decode on the SL7 today; mpv, ffmpeg and
GStreamer are the way to use it. Status: untested on hardware.

### 11. `sl7-doctor`

Read-only check (`/usr/bin/sl7-doctor`): the boot loader (FAIL unless it is Limine: Omarchy
4.6's `omarchy-boot-backend`, or `limine.conf` on older Omarchy; a switch to systemd-boot would
drop `BOOT_ORDER`, the command line and VRR drop-in, the UKI device trees and the test entries,
so do not use Setup > Security > Secure Boot or `omarchy-boot-switch` on the SL7),
running kernel and DT, 3 cpufreq policies, SAM
modules in the initramfs (from `/boot/initramfs-linux-sl7*.img`, or with a UKI from its
`.initrd` PE section, copied to a temp file for `lsinitcpio`; INFO when the UKI cannot be read
as this user or has no `.initrd`), Omarchy's generated initramfs drop-ins (item 1: WARN when one
is missing and our fallback is in use, FAIL when one lacks a module we dropped), firmware (the zap shader must be the SL7's in `updates/`: WARN when only the packaged Surface Pro 11 copy is there; the DSP images from either place), iptsd units, `BOOT_ORDER` (PASS when `linux-sl7` and `linux-omarchy`, where installed, are named before the `*` that also matches the `linux-aarch64` rescue entry, and it says which is the default; WARN when the first kernel named is not installed, the rescue kernel would come first, a wildcard leads, or an installed one is left to the `*`; INFO when the running kernel is not the default; with `linux-omarchy` first also WARN for a missing `linux-omarchy-dtbs` tree or `v4l2loopback` module; `omarchy-surface-sl7-kernel`, 3c), uki.conf (the device tree block
must list romulus13; while `linux-sl7` is installed it must be `/boot/dtbs/qcom`'s copy, identical
to the newest linux-sl7's when readable, and `DeviceTree=` must be in that directory, else FAIL),
with `linux-omarchy` installed the kernel trial (3b: each UKI's device tree, the
`linux-omarchy` copy of uki.conf, and on that kernel `iommu.passthrough=0` and the running
QSPI binding; warn only), no active
`surface_device_modules.conf`, the Wi-Fi and Bluetooth addresses (item 5), Pro Audio guard, and the power mode (current source, caps
applied, whether they match the source), PSR state (`msm.psr_enabled`, whether this boot
used the PSR test entry, PSR debugfs nodes and dmesg lines when readable; informational only)
and VRR state (`msm.vrr_enabled` in the running kernel and on the default entry's command line, the
eDP `vrr_capable` property from `modetest`, debugfs `vrr_enabled`, Hyprland's `vrr`; INFO, WARN
when the default entry lacks `msm.vrr_enabled=1`),
the Iris firmware file, the video-codec node status and the iris V4L2 decoder/encoder devices
(INFO, or WARN when the firmware is missing or the devices fail to appear; never a failure),
the pending tap-to-click default (8f) and, from the journal, how often iptsd's mode watchdog had to
re-enable touchpad multitouch this boot (warn only),
and whether `sl7-ir-bridge` is stuck in EBUSY (FAIL, with the fix command and the processes that
hold the IR camera path; `/run/sl7-ir-bridge/ebusy` is written by the bridge after 30 s of failed
session starts and removed at the next successful session or when the service stops).
Omarchy 4.5/4.6 state is reported read-only: the platform from `omarchy-hw-platform` (PASS for
`aarch64-qualcomm`, WARN for another answer, INFO when the detector is absent), whether Limine
migration 1791898365 has run for the desktop user and what `limine.conf` holds (INFO). The
migration only sets `timeout: 1` when `limine.conf` has no uncommented `timeout:` of its own and
adds `quiet: yes` when `quiet:` is missing; entries, command lines, `BOOT_ORDER` and the test
entries are not touched, so it is safe on the SL7 and the next `omarchy update` runs it. With
`quiet: yes` the menu stays hidden: press a key during the boot timeout to pick a test entry.
Also reported: the number of device trees in uki.conf's `DeviceTreeAuto` (INFO; WARN if an `-el2`
tree is listed), hibernation (INFO: configured when there is a swap file in `/proc/swaps`,
`resume=` on `/proc/cmdline` and `omarchy-qualcomm-hibernate.service` is enabled, as Omarchy's
`qualcomm/hibernation.sh` sets it up; then also a WARN on linux-sl7, because a
hibernate/restore cycle there has not been tested with the IR camera path and the DSPs, which
the service handles only for Wi-Fi and the DSP drivers: avoid Hibernate in the system menu
until it is tested), and whether mpv has a `hwdec` setting (INFO). OWE Wi-Fi and the RGB camera wiring
are not checked here; `sl7-camera-check` covers the camera.
Exit 1 on any failure.

### 11b. Optional kernel test entries (`omarchy-sl7-test-entry`)

Extra Limine entries that boot the same UKI with extra kernel parameters, for experiments that
must not be in the normal command line. The default entry, `default_entry` and `BOOT_ORDER` are
never touched. All are disabled by default.

```
sudo omarchy-sl7-test-entry enable psr|clk-unused|NAME [PARAMS...]   # add "linux-sl7 (NAME test)"
sudo omarchy-sl7-test-entry disable NAME                      # remove it
omarchy-sl7-test-entry list                                   # presets, state, and what is in limine.conf
sudo omarchy-sl7-test-entry cleanup                           # remove every test entry and its state
omarchy-sl7-test-entry status [NAME]
```

Presets: `psr` = `msm.psr_enabled=1`, `clk-unused` = `-clk_ignore_unused
-pd_ignore_unused clk_unused_defer` (a leading `-` removes the word from the entry's cmdline, see below).
Any other NAME needs PARAMS.
`omarchy-sl7-psr-entry enable|disable|status` still works (it calls the `psr` preset). The old r6
`psr-entry.enabled` state file, hook and block are removed on upgrade (`cleanup --legacy`);
PSR is not carried over. The former `vrr` preset is gone: VRR is on by default now, and an old
"linux-sl7 (VRR test)" entry is removed on upgrade (`cleanup --legacy`, with a copy of `limine.conf`
in `/etc/omarchy-surface-sl7/limine.conf.pre-vrr-entry-removal`). `enable vrr` only prints that. The former `usbc-flip` preset is gone the same way: linux-sl7
7.2.8-18 makes the USB-C reverse-plug fix (patch 0090) the default, and an old "linux-sl7 (USBC-FLIP
test)" entry is removed on upgrade (`cleanup --legacy`, copy of `limine.conf` in
`/etc/omarchy-surface-sl7/limine.conf.pre-usbc-flip-entry-removal`). `enable usbc-flip` only prints that. The former `ir-test` preset (IR emitter test boot) is gone
too: face unlock works on the normal boot (section 11c), and an old "linux-sl7 (IR test)" entry is
removed on upgrade (`cleanup --legacy`, copy of `limine.conf` in
`/etc/omarchy-surface-sl7/limine.conf.pre-ir-test-entry-removal`). `enable ir-test` only prints that.

How it works: limine-entry-tool has no per-entry command line variants, and it rewrites
`limine.conf` on every UKI rebuild. So `omarchy-sl7-test-entry` copies the live linux-sl7 entry
(same UKI path and hash, same `cmdline:`) into marked blocks
(`### BEGIN/END omarchy-sl7-test-entry NAME`) directly after it, with the parameters appended.
`/etc/boot/hooks/post.d/80-omarchy-sl7-test-entry` (a limine-entry-tool post hook; it runs
before `90-limine-enroll-config`) re-creates the blocks after every regeneration, so the hash
and cmdline stay in sync. The `cmdline:` line overrides the UKI's embedded command line
through systemd-stub load options, which it honours while Secure Boot is off (the SL7 setup).
If the override were ignored, `sl7-doctor` shows "normal boot entry" after choosing a test
entry. If `ENABLE_ENROLL_LIMINE_CONFIG=yes`, `enable`/`disable` re-enroll the config.

Fallback if an entry misbehaves: in the Limine menu press `e` on the normal entry and append
the parameter to the cmdline for one boot (the editor is disabled when a config hash is
enrolled).

#### PSR (`psr`): KNOWN BROKEN

The Sharp LQ138P1JX61 reports PSR1 support (eDP DPCD 0x070 = 01), but with `msm.psr_enabled=1`
the panel turns off (black) when the screen is idle and comes back only when something paints.
Tested on real hardware via the "linux-sl7 (PSR test)" entry. Do not enable PSR in the normal
command line. The entry stays only to retest after a kernel update.

#### VRR: on by default

linux-sl7 patch 0024 (scuggo's `msm-vrr-avr.patch`, rebased) adds eDP variable refresh to the
msm driver: the eDP connector gets `vrr_capable`, the DPU INTF Adaptive Refresh block is
programmed for the EDID range (24-120 Hz) and the DP link sets MSA timing ignore. It is behind
`msm.vrr_enabled`, which the limine drop-in `/etc/limine-entry-tool.d/omarchy-surface-sl7.conf`
adds to the normal entry's command line. Needs linux-sl7 `7.2.8-2` or later. Measured on the SL7:
the panel runs at 24 Hz idle and about 116 Hz under motion with no flicker. Chip-rail power is
unchanged; battery power is not measurable yet.

Checks:

1. `sl7-doctor` shows `msm.vrr_enabled=1` (running kernel, command line and default entry) and
   `eDP vrr_capable=1`. With `vrr_capable=0` or missing, the kernel did not expose VRR
   (`dmesg | grep -i -E 'dp|dpu|msm'`).
2. Hyprland needs `misc.vrr` at runtime (0 off, 1 always, 2 fullscreen only). The power mode user
   service sets it (`HYPRLAND_VRR=1` in `power.conf`; 2 for fullscreen only, empty or 0 to leave
   Hyprland alone). By hand: `hyprctl eval 'hl.config({ misc = { vrr = 1 } })'` (back:
   `vrr = 0`). It is a runtime setting, never written to your config.
3. Observe: `hyprctl monitors -j | jq '.[] | {name, vrr, refreshRate}'` (`refreshRate` is the mode
   rate, not the instantaneous VRR rate), as root `grep -r vrr_enabled /sys/kernel/debug/dri/*/state`,
   and `sl7-vrr-rate` for the real rate (section 8i).
4. Look for flicker or brightness pulsing at low rates, black frames or blanking (check `dmesg`),
   cursor lag, resume failures.

Upgrade: the new command line reaches the normal entry when the package regenerates the UKI and
`limine.conf` (post-upgrade `limine-mkinitcpio`); reboot to use it. An unmodified drop-in is
replaced by pacman; if you had edited it, merge the `.pacnew` (`sl7-doctor` warns when the default
entry lacks `msm.vrr_enabled=1`).

Turning VRR off: delete the `msm.vrr_enabled=1` line in
`/etc/limine-entry-tool.d/omarchy-surface-sl7.conf`, run `sudo limine-mkinitcpio` and reboot. Also
set `HYPRLAND_VRR=` in `power.conf` only if Hyprland's own `misc.vrr` should stay untouched with
the parameter present.

#### Unused clocks and domains (`clk-unused`): EXPERIMENTAL

```
sudo omarchy-sl7-test-entry enable clk-unused     # entry "linux-sl7 (CLK-UNUSED test)"
```

Boots linux-sl7 without `clk_ignore_unused pd_ignore_unused` and with `clk_unused_defer`.
Omarchy's `qualcomm-snapdragon.conf` drop-in puts the two ignore flags on every Snapdragon
cmdline (we do not set them, section 3); they stay on the normal entry. With the flag, linux-sl7
patches 0087 and 0088 (Johan Hovold's deferred disabling, see the linux-sl7 README) wait 30 s
before they disable unused clocks and power domains, so dispcc, gpucc and msm can claim theirs
first. Without `clk_unused_defer` the kernel behaves as before, so the normal entry is unchanged.

The preset's PARAMS contain two words that start with `-`: such a word **removes** that word from
the copied entry's `cmdline:` (limine-entry-tool offers no per-entry removal, so the script edits
its own copy; the normal entry and the regeneration hook are untouched). `omarchy-sl7-test-entry
status clk-unused` checks the running `/proc/cmdline` for the added word and the absence of the
removed ones.

RISK (medium): the Dell XPS 13 owner saw one boot in five freeze without the deferral
(#12441 in the plan's notes). The deferral is meant to fix that, but it is not proven on the SL7. A
frozen or garbled boot is the failure mode; the fallback is choosing the normal `linux-sl7` entry
in the Limine menu (the default entry and `BOOT_ORDER` are never changed). Needs linux-sl7
7.2.8-15 or newer: on an older kernel the unknown `clk_unused_defer` is ignored, and the entry
just has no ignore flags and no deferral, which is the risky case, so check `dmesg | grep -E
'clk: |genpd: '` for "Deferring" before trusting it.

Test: boot the entry; `cat /proc/cmdline` (no ignore flags, `clk_unused_defer` present); after 30
s `dmesg | grep -E 'clk: |genpd: '` shows "Disabling unused clocks" and "Disabling unused power
domains"; the screen stays up. A/B: three `sl7-powermeter --log FILE --seconds 180` runs on each
entry after 10 minutes idle, alternating, then `sl7-powermeter --compare`; expected 10 to 50 mW
awake [estimate]. `sl7-sleepstats --suspend-test` covers the suspend side. Done: `sudo
omarchy-sl7-test-entry disable clk-unused`.

### 11c. IR camera and emitter: `sl7-ir-lab`, `sl7-ir-emitter-test --status`

Face unlock works on the **normal boot**; there is no IR test boot entry any more. The IR emitter
is lit by the `vd55g` sensor's GPIO 1 strobe, driven through `sl7-ir-bridge` for every camera
session at Windows' timing (linux-sl7 7.2.8-22, patch 0098: exposure at most 100 lines, frame
length at least 1750 lines, whatever user space asks; the `illuminator` module parameter defaults
to 1). The earlier PMIC flash LED path (`leds-qcom-flash`, `ir:flash-14` / `ir:flash-23`) proved
to have no load (open circuit) and is retired.

- **`sl7-ir-lab`** (Omarchy launcher "SL7 IR Lab", run as your normal user): a simple live view of
  the IR camera through the bridge loopback, with the frame mean and maximum, `LIT` or `dark`
  (frame maximum), the bridge's own report for the session (`emitter ON: led_mode=flash
  exposure=100 ...`, read from its journal when your user may read it), a 10 s graph of the mean,
  Snapshot (PNG under `~/sl7-ir-lab/<timestamp>/`) and Status. Needs v4l-utils, gtk4,
  python-gobject and python-cairo (optional dependencies).
- **`sl7-ir-emitter-test --status`**: read-only, no root: the bridge state, the `vd55g`
  `illuminator` parameter, whether `leds_qcom_flash` is loaded and how many `ir:flash-*` LEDs exist
  (expected 0). Every other option exits 2: the PMIC emitter tests (`--led ir`, `--channel`,
  `--stage`, `--watch`, `--remove-snapshot`) are retired together with the approval file
  `/etc/omarchy-surface-sl7/ir-stage-b-approved` (delete it if you created it).
- **`/usr/lib/modprobe.d/omarchy-surface-sl7-ir.conf`**: keeps `leds_qcom_flash` unloaded on every
  boot (`install leds_qcom_flash /bin/true`), as before, so the IR LEDs never bind. The driver also
  refuses the IR LED nodes by itself unless its `ir_test` parameter is set.
- **Upgrading**: a leftover "linux-sl7 (IR test)" entry is removed by the package upgrade
  (`omarchy-sl7-test-entry cleanup --legacy`), with a copy of `limine.conf` in
  `/etc/omarchy-surface-sl7/limine.conf.pre-ir-test-entry-removal`. `enable ir-test` only prints
  that the entry is no longer needed.

### 12b. Camera probe: `sl7-ir-probe` (Phase A of IR face unlock)

Read-only check of the camera stack on a `linux-sl7` 7.2.8-3 or later kernel on the 13.8 inch
model (`romulus13`): CAMSS, CCI0/1, CSIPHY0/4 and camcc probe state, the IR sensor (ST VD55G0,
i2c `0x10` on CCI0: the driver reads model id `0x53354730` and applies the firmware patch before
it binds), the front RGB OV02C10 (i2c `0x36` on CCI1), the kernel messages about both,
`media-ctl -p`, and then a 30 frame IR capture (Y8/GREY 644x604 when the sensor offers `Y8_1X8`, else
Y10/Y10P; the codes come from the sensor subdev) with per-frame statistics, followed by a 10 frame
raw RGB capture through CSID1 and VFE1 RDI0 (`/dev/video4`, OV02C10 `SGRBG10_1X10` 1928x1092 as
`pgAA`) that is reported as INFO only, since libcamera already drives the RGB camera. Everything
goes to `~/sl7-ir-test/` (`probe-*.txt`, `media-ctl-p.txt`, `dmesg.txt`, `ir.raw`) and ends with
a `SUMMARY` of PASS/FAIL/INFO lines. It never writes to an LED class device, a flash strobe or a
sensor GPIO: the illuminator is not described in this release and is not touched. It needs
`v4l-utils` (optdepends) and re-runs itself with `sudo` for `dmesg`.

```
sl7-ir-probe                       # probe, topology, capture 30 frames
sl7-ir-probe --no-capture          # probe state and topology only
sl7-ir-probe --frames 100 --out ~/ir
sudo sl7-ir-probe --sweep-mclk     # also look for the camera master clock (see below)
sudo sl7-ir-probe --mclk-hz 24000000   # rebind the sensor with another MCLK rate, then capture
sl7-ir-probe --y10                 # force the 10 bit IR format (Y10_1X10 / Y10P)
sudo sl7-ir-probe --debug          # dynamic debug, vb2 debug=2 and interrupt deltas around the captures
```

The capture builds on `media-ctl -r` (reset links), sets the format pad by pad and checks it on the
RDI source pad before streaming. It reads the real `bytesperline` and `sizeimage` from `v4l2-ctl
--get-fmt-video`, and counts a capture as PASS only when `v4l2-ctl` printed no `returned -1`,
`timeout` or `VIDIOC_` error and the file holds at least frames x sizeimage bytes. The kernel log
shown is only what appeared since the capture began, with the media graph walk and pipeline debug
lines (`walk:` and friends) filtered out; they stay in the raw `dmesg.txt`. The IR section also
prints the `vd55g` clock tree line (linux-sl7 7.2.8-7 and later, logged at each stream start) and
every `vd55g` error from the capture (`enable streams: <step> failed`, `poll reg ... timed out`,
`s_ctrl ... failed`). `--debug` enables dynamic debug for
`qcom_camss`, `phy_qcom_mipi_csi2`, `vd55g`, `mc-entity.c` and `v4l2-subdev.c`, sets
`videobuf2_common` debug=2, lists the `csid|vfe|csiphy|ace4000` interrupt counter deltas in the
report and turns everything off again. If frames time out, the next MCLK to try is 24 MHz (Windows
says 24 MHz): `sudo sl7-ir-probe --mclk-hz 24000000`. `--mclk-hz` keeps `mclk_index=-1` (the device tree
clock), writes the `mclk_hz` module parameter and rebinds the sensor; with linux-sl7 7.2.8-7 and
later the driver then retunes the device tree clock to that rate (the parameter is read at probe,
no module reload). `mclk_hz=0`, the default, leaves the device tree rate alone.

The IR module's master clock is not named by any Windows resource. The device tree starts with
MCLK0 (gpio96) at 19.2 MHz. `--sweep-mclk` is the only mode that changes anything: it sets the
`vd55g` module parameters `mclk_index` (0 to 3 for MCLK0..3 on gpio96..99, -2 for no clock) and
`mclk_hz`, rebinds the sensor for each candidate and stops at the first that answers; if none does
it restores `mclk_index=-1`. By hand: `echo 1 | sudo tee /sys/module/vd55g/parameters/mclk_index`,
then unbind and bind `/sys/bus/i2c/drivers/vd55g/<bus>-0010`. Nothing is persistent: a reboot
returns to the device tree values.

### 12. Measuring power: `sl7-powertest`

Run as your user, on battery, charger unplugged, battery between 30% and 90%. It only reads
sysfs. For the run it pins the backlight (`brightnessctl`, default 30%, `--brightness PCT`)
and holds an idle/sleep inhibitor so hypridle does not dim or lock; both are restored on exit
and on Ctrl-C.

```
sl7-powertest idle --minutes 20 --label before
sl7-powertest video clip.mp4 --minutes 30 --hwdec no --label sw
sl7-powertest suspend            # prints the procedure, changes nothing
sl7-powertest compare A.jsonl B.jsonl
```

**What the gauge does, measured on the SL7.** `qcom_battmgr` has no cache: every sysfs read is a
live `BATTMGR_BAT_STATUS` request. The firmware now reports `energy_now` quantized to whole
percent of `energy_full` (49590000 uWh full, so one step is about 496 mWh; at 2.4 W idle a step
comes every 12 minutes). `power_now` is not quantized: it varies continuously and is fresh on
every read. Two 25-minute idle runs both reported exactly 2.380 W, which is one step over 25
minutes, an artifact of the quantization and not a measurement. Earlier firmware (7.2.8-5) stepped
in about 10 mWh and the old method (start and stop the clock on a gauge step) relied on that.

**The method.** The headline watts are the time integral of `power_now` (absolute value,
trapezoid over the samples, one every 2 s), reported as the mean with its standard error. The
error is the sample spread over the square root of the effective sample count (reduced by the
lag-1 autocorrelation, so slow drift is not counted as many independent samples). It covers
sampling noise only; it cannot see a bias in the gauge's `power_now`. The clock starts
immediately and stops at the end of the window, with a closing sample; nothing waits for a gauge
step and nothing aborts on a stale gauge.

The `energy_now` delta is the cross-check, the only reading that does not depend on
`power_now`. The step size is detected from the run (the smallest nonzero change; snapped to
`energy_full`/100 when it matches whole percent). The gauge figure is printed with its true bound,
+/- one step over the window: about +/-1.5 W for 20 minutes at 496 mWh. With fewer than 3 steps
seen (a 20-minute idle run sees one or two) it is labelled "too coarse for this window" and is
left out of the verdict. Use a run of 40 minutes or more (3 steps at 2.4 W) when you want the
cross-check to mean something; the bound is then still about +/-0.75 W, so it only catches gross
disagreement. `--gauge-sync` restores the old start-and-stop-on-a-step mode for
firmware with small steps; with whole-percent steps it can wait up to 300 s and abort.

**Accuracy.** For A/B work, the standard error of the `power_now` integral (typically a few mW over
20 minutes, depending on how much the load moves) sets the resolution; `compare` calls a
difference real when it exceeds twice the combined standard error. Run-to-run variation
(temperature, background activity) is larger than that, so keep repeating each setting three times.

`power_now` is the gauge's own instantaneous reading, so a gain error in it is not caught by this
method; the long-window gauge cross-check, and the overnight `sl7-sleepstats --suspend-test`,
are the independent checks. Each sample records `energy_now`, `power_now`, capacity, per-policy
`scaling_cur_freq`, cpuidle time and entry deltas, GPU devfreq `cur_freq` and the eDP mode; once a
minute the top 5 CPU processes and Wi-Fi power save. The first record is the configuration (refresh
rate, governor and caps, Wi-Fi power save, brightness, kernel command line, monitors, Bluetooth,
power mode) with a hash; `compare` lists what differs, shows the gauge cross-check per run and
reads the summary's `gauge_step_mwh`, `gauge_steps`, `gauge_watts` and `gauge_error_w` fields.
Output goes to `~/.local/state/sl7-powertest/` (JSONL plus a `.summary.json`). Summaries from the
older gauge-only method still load in `compare` and are marked as legacy.

Before/after a change (for example the power mode):

```
# 1. baseline: ENABLE=no in power.conf, then: sudo omarchy-sl7-powermode ac
sl7-powertest idle --minutes 20 --label before
# 2. change one thing (ENABLE=yes, then: sudo omarchy-sl7-powermode battery)
sl7-powertest idle --minutes 20 --label after
sl7-powertest compare ~/.local/state/sl7-powertest/*-before.jsonl ~/.local/state/sl7-powertest/*-after.jsonl
```

Change one variable per run, repeat each setting three times in alternating order, and keep
the same Wi-Fi network. While the power mode is enabled, plug/unplug events and resume re-apply it by themselves;
that is why the baseline sets `ENABLE=no` first. The user part also holds 60 Hz: for a
"before" run at 120 Hz, `systemctl --user stop omarchy-sl7-powermode` as well and run
`omarchy-sl7-powermode ac`.

### 12d. Live power rails: `sl7-powermeter`

Needs linux-sl7 7.2.8-12 or newer. Runs as your user, no root, and only reads the hwmon device
`qcom_pld_power`: a read-only view of the SoC firmware's power ring (the region Windows feeds to
its Energy Meter). The kernel driver is ItsLucas's, carried as linux-sl7 patches 0082 and 0083
(see the linux-sl7 README).

```
sl7-powermeter                               # live view, refreshed every second like watch
sl7-powermeter --once                        # one snapshot
sl7-powermeter --log idle-a.jsonl --seconds 120 --label a
sl7-powermeter --log idle-b.jsonl --seconds 120 --label b
sl7-powermeter --compare idle-a.jsonl idle-b.jsonl
sl7-powermeter --describe                    # the rails and the accuracy limits
```

`--log` samples once a second (`-n S`, at least 0.5) and prints mean, standard deviation, min and
max per rail; `--compare` prints the difference per rail with a noise threshold (twice the standard
error, floored at 0.01 W) and the configuration differences. It also records the battery gauge's
`power_now` while on battery, so SYS can be checked against the gauge. A log file is never
overwritten.

The rails, as the source defines them:

| Rail | What it is |
|---|---|
| `CPU_CLUSTER_0`, `_1`, `_2` | CPUs 0-3, 4-7 and 8-11, mapped by affinity loads on a 15 inch X1E-80-100. On an X1P-64-100 cluster 2 should be the 3-core one (unconfirmed) |
| `GPU` | Adreno GPU. In the Windows metadata; response under a dedicated GPU load not yet validated |
| `PSU_USB` | Power input side. Semantics unverified; equalled SYS on external power with the battery not charging |
| `USBC_TOTAL` | USB-C ports total. Semantics unverified |
| `SYS` | The firmware's system power figure, the nearest thing to a whole-machine number |
| `CPU_SUM` | Derived by the tool: the three clusters added. Nothing else is summed |

There is no DDR, CX or MX rail: the ring has exactly these seven channels. SYS overlaps the others
in unknown ways, so do not add rails to it or to each other.

What the readings mean and how far to trust them:

- The values are the firmware's one-second averages in 10 mW steps (the driver does not expose the
  firmware's 100 ms ring). Nothing faster than one second is visible, and sampling faster than
  that only repeats values.
- Absolute accuracy is not known: it is not established whether the firmware measures the rails or
  models them, and nobody has compared them with an external meter. Treat them as relative, good
  for an A/B of a setting in one to two minutes, and calibrate SYS against the gauge on battery.
- In the source's test the one-second values matched its 100 ms ring to about 0.02 W mean error.
  Cluster mapping and the SYS = PSU_USB observation come from one 15 inch machine (BIOS 175.235.235);
  the 13.8 inch is expected to match because the region belongs to the SoC firmware, not the board,
  but that is unproven until a Romulus13 capture exists.
- Reads fail with `ENODATA` until the firmware counter advances, for a few seconds after load and
  after resume, and with `EIO` on a torn read; the tool shows `n/a` or skips those samples. Whether
  the ring is populated on a cold Linux-only boot is unknown.

Next to the battery gauge (`sl7-powertest`): the two are independent readers and can run together.
The gauge gives watts from the integral of `power_now` over 20 to 30 minutes (its `energy_now`
is only whole-percent, see section 12); the meter gives firmware power each second. The loaded driver already refreshes its cache once a second whether or not
anything reads it, so reading adds nothing there, but a live `sl7-powermeter` wakes a CPU every
second and can raise an idle reading. For gauge runs use `sl7-powertest idle --rails` instead: it
adds `rails_w` to each 2 s record and `rails_mean_w` to the summary (shown by `compare`), with no
extra process. The watts in the summary stay the gauge's `power_now` integral.

### 12e. Who uses CPU and wakes up at idle: `sl7-proftop`

Read-only, no root, like `pidstat`. It reads `/proc/<pid>/task/<tid>/stat` (user and system ticks)
twice, N seconds apart, and reports CPU% per process, plus the wakeups of each: `runs/s` from
`schedstat` (how often the task was put on a CPU) and `vcsw/s` (voluntary context switches, how
often it blocked by itself). It also prints per-CPU busy percent and the busiest interrupt lines of
the window.

```
sl7-proftop                               # 30 s, top 15 by CPU and the top wakers
sl7-proftop -n 60 -t 25 --group           # 60 s, merge same-named processes (two iptsd@ instances)
sl7-proftop --threads                     # per thread (Hyprland's and quickshell's threads)
sl7-proftop --watch 'iptsd|Hyprland|quickshell'   # always listed, even outside the top rows
sl7-proftop --json
```

At idle the CPU% column is near zero for everything, and the waker table is the interesting one: a
daemon that polls, a compositor frame callback or a shell animation timer shows up as thousands of
`runs/s` for almost no CPU, and every wakeup can pull a cluster out of its idle state. The SPI
lines in the interrupt list (`88c000.spi`, `a88000.spi`) show whether the touch sensors stream
while nobody touches them (RUNTIME-PLAN 4.7).

With the power meter, to attribute watts (idle desktop, battery, backlight pinned):

```
sl7-powermeter --log idle.jsonl --seconds 60 --label idle &
sl7-proftop -n 60 --group
wait
```

Repeat while scrolling on the touchpad to see iptsd under touch. A process that exits during the
window is not counted; one that starts counts from its birth. `sl7-proftop` itself uses some CPU
while it samples (not measured), which is part of the idle reading: do not run it during a
gauge-grade A/B (section 12d), only next to it for attribution.

### 12c. Finding what blocks SoC sleep: `sl7-sleepstats --trace`

`sudo sl7-sleepstats` prints the `qcom_stats` counters (`cxsd`, `ddr` and `aosd` should count in
a deep suspend). When they stay at 0, run the guided capture on battery:

```
sudo sl7-sleepstats --trace --minutes 10
sudo sl7-sleepstats --trace --unload-suspects      # same, with the cheap holders removed
```

It writes `~/sl7-sleeptrace-<date>/` (owned by you, not root): an awake snapshot (cmd-db,
`qcom_stats` including `ddr_stats`, `interconnect_summary` and its ALWAYS/untagged-with-bandwidth
filter, `clk_summary` and its enabled filter, regulators, power domains, runtime-PM and
wakeup-enabled devices, remoteprocs, `lspci -tv`), then arms the `rpmh`, `interconnect`, `clk`,
`rpm` and `power:suspend_resume` tracepoints plus dynamic debug on `rpmh.c` and runs
`systemctl suspend`. Keep the lid closed for N minutes (default 8) and wake it with the power
button or lid. Afterwards the tracing state is restored (also on Ctrl-C) and `ANALYSIS.txt` is
printed: (a) the final RPMh sleep set with BCM votes decoded (nonzero `MC0`/`SH0`/`ACV` means DDR
is held), (b) `skipping RPMH req` addresses (`xo.lvl`/`cx.lvl` flagged), (c) `qcom_stats` and
`ddr_stats` deltas with the ADSP and CDSP wake rates, (d) ALWAYS interconnect votes that never
dropped to 0, (e) whether the two UARTs runtime-suspended, (f) whether PCIe re-initialised.

`sudo sl7-sleepstats --suspend-test` runs one measured suspend: snapshot, `systemctl suspend`, wake
it with the power button, then counter deltas, hours asleep and watts. `power_now` cannot be sampled
while suspended, so watts come from the `energy_now` delta, and the SL7 firmware quantizes that to
whole percent of `energy_full` (about 496 mWh per step; see section 12). The clock therefore starts
on the current reading and stops on the first reading after the resume, with no waiting for a gauge
step. The tool checks that both readings sit on the whole-percent grid, takes the step from
`energy_full`/100 (assuming 10 mWh when they do not), and prints the bound: one step over the
window, about +/-0.05 W over 9 h and +/-0.25 W over 2 h. Under 2 h it warns that the window is too
short for the step. Use an overnight run. `--gauge-sync` restores the old start and stop on a gauge step (small-step firmware
only, waits up to 300 s per end); `--no-sync` is still accepted and is now the default.

`--unload-suspects` (also valid with `--suspend-test`) stops `bluetooth.service`, removes
`qcrypto`, `hci_uart`, `btqca`, `ath12k_wifi7` and `ath12k`, and disables USB wakeup for the run, then
reloads `ath12k_wifi7` and `hci_uart`, starts Bluetooth again if it was running, and restores the
wakeup values, also after a failure. Wi-Fi and Bluetooth are off, and USB devices cannot wake the
laptop, until it finishes. `lspci` comes from the optional `pciutils`.

### 10. Scriptlet

`post_install`/`post_upgrade`: remove the legacy keyboard-neutralise unit link, update the DTBs and UKI
block, put linux-sl7 first in BOOT_ORDER unless it is already named there (3c), warn about `ENABLE_UKI=no`, print the firmware instructions when the zap
shader is absent from `updates/`, retire the DSP copies that `microsoft-surface-laptop-7-firmware`
duplicates (item 7), then rebuild with `limine-mkinitcpio` (or `mkinitcpio -P`). The rebuild
is skipped in a chroot (pacstrap/mkarchiso; the installer builds the image) and when
`OMARCHY_SL7_SKIP_REBUILD` is set. Failures never fail the transaction.

## The omarchy-sl7 package repository

`/etc/pacman.d/omarchy-sl7.conf` defines `[omarchy-sl7]` (GitHub Release `repo-aarch64`,
`SigLevel = Required DatabaseOptional`). `/etc/pacman.conf` carries
`Include = /etc/pacman.d/omarchy-sl7.conf` above `[core]`, so `linux-sl7`, `iptsd` and
this package win over `[alarm]` and `[omarchy]`. Keeping that line is automated:

- `omarchy-sl7-repo-ensure` (idempotent; `--check` reports only) inserts or repairs it, but only
  once the signing key is trusted: a signed database from an unknown key breaks `pacman -Sy`.
- `80-omarchy-sl7-repo.hook` runs it after `omarchy`, `omarchy-settings` and `pacman` change.
- `omarchy-sl7-repo.service` runs it at boot. This is what enables the repository on a clean
  install: Omarchy's installer replaces the offline pacman.conf (which defines `[omarchy-sl7]`
  as a local directory) with its online one after our package is installed.
- `omarchy refresh pacman` (also run by a channel switch, Update > Channel): in Omarchy 4.6 it
  copies a freshly rendered `/etc/pacman.conf` over the old one, which drops the Include, then
  runs `omarchy-hook pre-refresh-pacman` as the user who started it and only then the
  `pacman -Syyuu`. Omarchy has no system-wide or root hook location (`omarchy-hook` reads only
  `~/.config/omarchy/hooks/<name>.d/` of that user), so the package ships `10-omarchy-sl7-repo`
  in `/etc/skel` and the ensure script provisions it for existing users (`--provision-users`,
  run at install/upgrade and boot). The hook puts the Include back before the upgrade, so the
  omarchy-sl7 builds are not replaced by stock ones; no root hook is needed. A plain
  `omarchy update` does not rewrite `pacman.conf`. Root never writes
  inside a home directory: each user's copy is installed by that user (`runuser`, clean
  environment), and the install is refused when any directory below `~` on the way is a symlink
  or not owned by the user, so a user cannot turn the boot service into a root file write.
- Opt out with `touch /etc/pacman.d/omarchy-sl7.disabled`.

`sl7-doctor` checks that the repository is configured and first in order, that the key is
trusted, and that the desktop user has the `omarchy refresh pacman` hook (under sudo or pkexec
it checks the invoking user, not root; run as root without one it only prints an INFO). When the
hook is missing it warns with the command to run as that user: `omarchy-sl7-repo-ensure --user-hook`.

## Order for an installer

`pacstrap` with `linux-sl7`, this package (pulls `iptsd`, `linux-firmware-qcom`),
then Omarchy's hardware stage, then firmware (`omarchy-surface-sl7-firmware`), then one
initramfs/UKI build.

## Verified vs untested

Verified here (x86 host, no SL7):
- Every module in item 1 exists in the `linux-sl7-7.2.8-1` package, as a module.
- `omarchy-surface-sl7-firmware`: `--from` and `--from-msi` (stubbed `msiextract` over the
  real extracted MSI tree), checksum pass/fail, all-or-nothing install, against the real
  hashes. `tests/firmware.sh`: skipping the files `microsoft-surface-laptop-7-firmware` ships
  (`.xz`, same bytes), `--retire-duplicates`, and the doctor's firmware block, on fake files.
- The nine DSP sha256 values in `microsoft-surface-laptop-7-firmware` 20261115-1's recipe
  equal ours; the zap shader and `qcvss8380.mbn` differ (item 7).
- `update-uki-dtbs` (`tests/update-uki-dtbs.sh`: copy, Omarchy's writer pinned to
  `/boot/dtbs/qcom`, the boot pre-hook's caller filter and exit 0, the fallback block), the neutraliser,
  `restart-iptsd` hidraw matching and the `sl7-firmware` hook's file selection, all
  against fake trees. `tests/initramfs.sh`: what `zz-omarchy-surface-sl7.conf` and the hook add
  with and without Omarchy's two generated drop-ins.
- `sl7-doctor` blocks (`tests/doctor-provenance.sh`): device-tree provenance, the IR gate,
  the boot loader, the refresh hook, the UKI device trees, hibernation, the initramfs
  check on a UKI's `.initrd` section (a synthetic PE file), and Omarchy's generated
  initramfs drop-ins (fixtures copied from Omarchy 4.6's installers).
- `shellcheck` on all scripts; `luac -p` on the WirePlumber script; PKGBUILD packaging.

Untested on hardware:
- That `limine-mkinitcpio`/ukify turns `DeviceTreeAuto` plus the SMBIOS hwids into a UKI
  that boots (ukify's automatic `.hwids` embedding is assumed, as in Omarchy's own path).
- Hook ordering against `90-mkinitcpio-install` and the limine hook on a real upgrade.
- The resume restart actually fixing the static touchpad (timing, 2 s delay).
- Omarchy's `microsoft-surface-snapdragon-addresses` on the SL7 (tested by Omarchy on the
  Surface Pro 11), and its interplay with NetworkManager's per-network MAC settings.
- The WirePlumber guard script (no SL7 card here; syntax only).
- The power rule and the Wi-Fi power save policy (latency impact unmeasured).
- `sl7-powermeter` and `sl7-powertest --rails`: syntax-checked only, never run. Not exercised: the hwmon
  device itself (the kernel patches 0082-0083 are compile-checked only), the live view, `--log` and
  `--compare` on real data.
- `sl7-usb-rpm` and its udev rule: shellchecked only, never run (not on the SL7, and the rule never
  applied). `sl7-vrr-rate`: syntax-checked only; the DRM ioctl layouts and register offsets are from
  the kernel headers and `dpu_hw_intf.c`, not exercised on the panel.
- `omarchy-sl7-powermode`, `sl7-powertest`: logic exercised against fake sysfs trees with
  stubbed `iw`, `hyprctl`, `brightnessctl`, `gdbus` and `mpv` (caps, idempotency, restore,
  display switch and restore, watcher events, gauge sync, Ctrl-C restore, compare; that was the
  earlier gauge-delta `sl7-powertest`: the `power_now` integral, step detection and immediate-start
  rewrite of pkgrel 31 is syntax-checked only, as is the `sl7-sleepstats` step bound). Not run on
  the SL7: that the udev change events arrive on plug/unplug and after resume, that the SCMI
  firmware honours `scaling_max_freq` below the sustained frequency on all three clusters,
  the GPU devfreq node name and OPP list, the real UPower signal and the `hl.monitor`
  refresh switch on the 2304x1536 panel (other monitor attributes such as bit depth are not
  carried over), and the gauge's real update cadence.
- Iris hardware video (patch 0086, firmware `qcvss8380.mbn`, the `sl7-doctor` Iris lines, the
  installer-kit staging): syntax and shellcheck only. Whether the Microsoft image loads and
  authenticates, and each codec, is unknown until run on the SL7.
- Not covered by this package: the ADSP late-start service, board-2 for Wi-Fi, the romulus13
  cpu fusing DTB hook.
