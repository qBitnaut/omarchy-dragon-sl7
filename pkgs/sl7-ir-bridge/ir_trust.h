/* SPDX-License-Identifier: MIT */
#ifndef IR_TRUST_H
#define IR_TRUST_H

#include <stddef.h>
#include <sys/types.h>

/* Which driver is bound to the IR sensor, and may the bridge light the emitter
 * behind it? Pure functions with the sysfs and modules roots passed in, so the
 * unit test (test_trust.c) can use fixture trees. Production passes "/sys" and
 * "/usr/lib/modules". See ir_emitter.c for where they are used.
 *
 * The safety revision is the read-only parameter omarchy_sl7_ir_safety of
 * omarchy-sl7-camera-dkms' vd55g (its README: "Safety revision"). */
#define IR_MIN_SAFETY_REV 1

/* linux-omarchy's own vd55g0 driver, by source. Omarchy patch 3006 (in
 * linux-omarchy from 7.3.6-26) holds the strobe to Windows' timing while
 * led_mode is on: exposure manual and at most 100 lines, frame at least 1750
 * lines, limits first and strobe last at stream start and mid-stream. Every
 * entry below is the srcversion (modinfo -F srcversion, the MD4 of the
 * module's own source files; the kernel's CONFIG_MODULE_SRCVERSION_ALL=y
 * exposes it as /sys/module/vd55g0/srcversion) of a vd55g0 build whose source
 * was reviewed for that behaviour. A kernel update that keeps the source keeps
 * the srcversion; any change to the driver's source changes it, and the gate
 * refuses that driver until it is reviewed and added here. Space separated.
 *   D8D774DA3503A5F69364596  linux-omarchy 7.3.6-29 (omacom/omarchy-pkgs
 *                            b8959d8, vd55g0.c with patches 2167, 2168, 3006) */
#define IR_VD55G0_TRUSTED_SRCVERSIONS "D8D774DA3503A5F69364596"

/* 1 when the running kernel <release> is the linux-sl7 package's, 0 otherwise
 * (the gate then applies: fail closed). <how> (may be NULL) receives the
 * reason either way, for the log.
 *  - <modules_root>/<release>/pkgbase readable: it must hold exactly the line
 *    "linux-sl7"; that answer is final, whatever the release says.
 *  - pkgbase unreadable (missing, or hidden by a service sandbox such as
 *    ProtectKernelModules=yes): fall back to ir_release_is_linux_sl7(). */
int ir_is_linux_sl7(const char *modules_root, const char *release, char *how, size_t how_len);

/* 1 when <release> has the exact shape of linux-sl7's utsname release:
 * "<version>-<pkgrel>-sl7-ARCH", e.g. "7.2.15-31-sl7-ARCH". */
int ir_release_is_linux_sl7(const char *release);

/* 0 when the character device <rdev> (the sensor subdev node) is bound to
 * either
 *  - the i2c driver vd55g of the module vd55g, whose read-only parameter
 *    omarchy_sl7_ir_safety is an integer >= IR_MIN_SAFETY_REV
 *    (omarchy-sl7-camera-dkms), or
 *  - the i2c driver vd55g0 of the module vd55g0, whose srcversion is one of
 *    IR_VD55G0_TRUSTED_SRCVERSIONS (linux-omarchy's own driver, reviewed).
 * Otherwise -EPERM, with the reason in <why>. On success <how> (may be NULL)
 * says which of the two it was. */
int ir_sensor_driver_check(const char *sysroot, dev_t rdev, char *why, size_t why_len, char *how,
			   size_t how_len);

/* 1 when the character device <rdev> (the sensor subdev node) is bound to the
 * i2c driver vd55g0 (linux-omarchy's own driver), whatever its module or
 * source, else 0. Not a trust decision (that is ir_sensor_driver_check()): it
 * only selects the quick first-frame restarts in sl7-ir-bridge.c, which are
 * measured on that driver alone. */
int ir_sensor_is_vd55g0(const char *sysroot, dev_t rdev);

/* 1 when <srcversion> (no trailing newline) is listed in
 * IR_VD55G0_TRUSTED_SRCVERSIONS, else 0. */
int ir_vd55g0_srcversion_trusted(const char *srcversion);

#endif
