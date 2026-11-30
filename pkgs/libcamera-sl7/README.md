# libcamera-sl7

Arch Linux ARM's `libcamera` 0.7.2 rebuilt for the Surface Laptop 7, with a camera sensor
helper for the front camera (OmniVision OV02C10), six software ISP changes, and a pipeline handler
patch that hides the infrared camera. It builds the same split packages
(`libcamera`, `libcamera-ipa`, `libcamera-tools`, `gst-plugin-libcamera`, `python-libcamera`),
so the omarchy-sl7 repository replaces Arch's with a plain `sudo pacman -Syu`.

## Why

Without a helper for the sensor, libcamera's software ISP cannot run AGC for it and logs
`Failed to create camera sensor helper for ov02c10`. The helper
([patch 28362](https://patchwork.libcamera.org/patch/28362/), François Roux, under review
upstream) declares the analogue gain as `AnalogueGainLinear{ 1, 0, 0, 16 }` (the driver's codes
0x10 to 0xf8 are 1x to 15.5x in 1/16 steps) and a black level of 4096 (64 at 10 bits). It is
carried unmodified as `0001-ipa-libipa-camera_sensor_helper-add-ov02c10.patch` until it is
released.

## The IR camera is hidden (0005)

The qcom-camss media device of the Surface Laptop 7 carries a second sensor, the VD55G0 infrared
camera that `sl7-ir-bridge` drives for face unlock. The simple pipeline handler registered it as a
camera, enabled its media links while enumerating and let any client (PipeWire through
WirePlumber, `cam`, a browser) acquire it. The bridge then failed with `enable link ... Device or
resource busy` and face unlock broke until PipeWire was restarted. Patch
`0005-pipeline-simple-ignore-the-vd55g-infrared-sensor` makes `SimplePipelineHandler::locateSensors()`
skip entities whose name starts with `vd55g` (the prefix `sl7-ir-bridge` itself uses), so the IR
sensor is never opened, its links are never touched, and `cam -l` lists only the RGB camera. A
WirePlumber rule in `omarchy-surface-sl7` backs this up for other libcamera builds. The IR
camera is not usable by libcamera here anyway (mono, no tuning, no software ISP path).

## Software ISP fixes (0002 to 0004, 0006 to 0008)

Found by reading a debug capture from the laptop (libcamera 0.7.2, software ISP with the Adreno
EGL debayer; 0006 and 0007 from raw frames of a bright scene; 0008 from raw frames of a dim room). Each is a separate patch against
0.7.2, in the style of an upstream submission.

| Patch | What it does and why |
|---|---|
| `0002-ipa-simple-agc-converge-quickly-after-stream-start` | The AGC corrects the exposure by at most about 10% per statistics update, so the first seconds of a stream are badly exposed. For the first six updates it scales the total exposure (exposure time times gain) by the squared ratio of the optimal to the measured mean sample value (limited to 0.25 to 4) and splits the result in one go: exposure time first up to its maximum, the remainder as gain (when darkening, gain first, then exposure time). Afterwards the existing proportional step applies, capped at +-15% both ways. A black frame (MSV 0) takes the maximum step; a non-finite MSV is ignored. |
| `0003-libcamera-software_isp-debayer_egl-compute-stats-on-the-displayed-area` | `DebayerEGL::configure()` set the statistics window to `Rectangle(window_.size())`, origin 0,0, but the EGL path passes the whole input buffer to `SwStatsCpu::processFrame()` (the CPU debayer passes only the part it processes, so there 0,0 is right). When the output is smaller than the sensor frame, such as 720p, AGC and AWB measured the top left corner instead of the displayed area. The patch passes `window_` with its offset. |
| `0004-ipa-simple-adjust-read-default-gamma-contrast-saturation-from-tuning` | `Adjust::init()` ignored its tuning data. It now reads optional `gamma`, `contrast` and `saturation` keys from the `Adjust` block and uses them as the defaults, also in the control info; controls set by an application still override them. A tuning file without the keys behaves as before. `sl7-camera-tuning` writes contrast 1.2 and saturation 1.15. |
| `0006-ipa-simple-awb-exclude-clipped-pixels-from-grey-world` | The software ISP AWB is a plain grey world that counts clipped pixels. In bright scenes (outdoors, windows, sky in frame) a fifth or more of the green samples clip while red and blue mostly do not, so the red and blue gains come out too low and the picture is green (issue #11). `SwStatsCpu` now also sums R/G/B over the 2x2 Bayer blocks in which no sample reaches 97% of full scale (clip level 247 for the 8-bit data of packed 10/12-bit formats, 992 for unpacked 10-bit, 3972 for unpacked 12-bit) and counts the sampled and the unclipped blocks; the CPU and the EGL debayer both use `SwStatsCpu`, so both get it. AWB uses the unclipped sums (black level removed per unclipped block) once at least 15% of the blocks are unclipped, the all-block sums below 5% (the old behaviour), and blends the two gain estimates in between. Gains stay capped at 4, and after the first update they move halfway to the new estimate to avoid hunting. Scenes without clipping give the same gains as before. |
| `0007-ipa-simple-agc-lower-exposure-when-blocks-clip` | The MSV is a mean, so the AGC accepts a frame with a quarter of its blocks clipped. It now adds `4 * (clipped block ratio - 0.10)` to the measured MSV, capped at 0.8, so the exposure settles lower when highlights clip; the penalty is zero up to 10% clipped blocks. Needs 0006 for the block counts. Backlit scenes (a window behind the face) may expose somewhat darker; to drop the penalty, remove 0007 from `source`, `sha256sums`, `prepare()` and `.SRCINFO`. |
| `0008-ipa-simple-agc-lengthen-the-frame-in-low-light-by-raising-vblank` | In a dim room the OV02C10 AGC sits at its maximum exposure time (about 33 ms, set by the 30 fps frame length of the driver) and maximum gain, and the picture stays dark. Once both are at their limits and the frame is still too dark, the AGC now raises the sensor VBLANK so that the exposure time limit grows with it (the driver ties the two), up to a frame duration of 66 ms (15 fps); the exposure time follows the usual proportional steps. The extension is a multiple of 64 lines, lowered only when the exposure time needs two steps less than it provides, and dropped when the exposure time falls below 85% of the normal limit or the gain below 90% of its maximum. When the scene brightens, the extended exposure time is shortened before the gain is reduced. The simple pipeline handler registers VBLANK with `DelayedControls` (sensor VBLANK delay, written ahead of the other controls) when the sensor has it, and so reports the VBLANK in effect to the IPA; without that value the IPA never touches VBLANK, so a sensor without the control behaves as before. Needs 0002 and 0007. **Untested on hardware** and not compiled when written. To disable it, remove 0008 from `source`, `sha256sums`, `prepare()` and `.SRCINFO` (and bump pkgrel). Debug log: `LIBCAMERA_LOG_LEVELS=IPASoftExposure:DEBUG` prints the VBLANK extension with each AGC step. |

0006 to 0008 are by Chris McLaughlin (Signed-off-by in each patch). Upstream status: not
submitted. The thresholds (97% clip level, 15% and 5% blend limits, 0.5 smoothing, AGC constants
0.10, 4 and 0.8, the 66 ms frame limit, the 64 line step and the 85% and 90% release points of 0008) are first choices and have not been tuned beyond short indoor and outdoor tests.
Debug logging for the AGC penalty: `LIBCAMERA_LOG_LEVELS=IPASoftExposure:DEBUG`.

Not done: the first one or two frames are still rendered with the debayer's built-in defaults
(black level 0, gamma 1, identity matrix, white balance gains 1) because `SoftwareIsp::process()`
uses the parameters saved from the previous frame and the IPA computes them asynchronously.
Seeding them needs values from the IPA before the first frame and a change in the pipeline
handler's flow, which is not a small patch.

Long term: libcamera master (0.8) replaces the simple pipeline's AGC with libipa's shared AGC
(the one the Raspberry Pi and other pipelines use). When 0.8 reaches Arch, drop 0002 and re-check
whether 0003 and 0004 are still needed.

## Differences from the ALARM package

| | |
|---|---|
| Version | `0.7.2-4.7`: pkgrel 4.7 sorts above ALARM's 4 and the earlier 4.4 to 4.6 (4.5 was a local build of 0006 and 0007 only; 4.6 was the CI-built set without 0008). A later ALARM pkgrel (5 or more) would win again; bump ours when that happens. |
| Patches | the OV02C10 helper; the software ISP fixes above (0002 to 0004, 0006 to 0008); the IR camera hiding patch (0005); ALARM's Python 3.14 fix, with trailing whitespace stripped |
| Not built | `libcamera-docs` (it needs TeX Live), tests and `check()` |
| Unchanged | dependencies, build options, split packages, the signed IPA modules |

IPA modules are signed at build time with a per-build key whose public half is embedded in
`libcamera.so`, so `libcamera` and `libcamera-ipa` must come from the same build. They do: both
are published by the same workflow run.

## Not included

libcamera issue 355 (the EGL debayer does not fully apply the AWB blue gain on some sensors) is
not patched: the shader code reads correctly and the report does not identify the cause.
`LIBCAMERA_SOFTISP_MODE=cpu` avoids the GPU path.

## Tuning

This package carries no tuning. `sl7-camera-tuning` in `omarchy-surface-sl7` builds the colour
tuning on your machine from Microsoft's driver package (see its README, section 8k).

## Updating

Change `pkgver`, the tag in `source`, and re-check that the patches still apply in order
(`git apply --check`, applying each one before checking the next). Compare with ALARM's `extra/libcamera/PKGBUILD`. Keep `.SRCINFO` in step
(the workflow diffs it against `makepkg --printsrcinfo`).
