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

/* 0 when the character device <rdev> (the sensor subdev node) is bound to the
 * i2c driver vd55g, that driver belongs to the module vd55g, and the module's
 * read-only parameter omarchy_sl7_ir_safety is an integer >= IR_MIN_SAFETY_REV.
 * Otherwise -EPERM, with the reason in <why>. */
int ir_sensor_driver_check(const char *sysroot, dev_t rdev, char *why, size_t why_len);

#endif
