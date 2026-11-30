/* SPDX-License-Identifier: MIT */
/*
 * The bound-driver gate for the IR emitter (omarchy-sl7-camera-dkms contract).
 *
 * The bridge asks the sensor driver to light the emitter, and the driver holds
 * the strobe to Windows' timing. That holds only for the safety-revised vd55g
 * of omarchy-sl7-camera-dkms (and for linux-sl7's own driver, which the caller
 * recognises separately). Any other driver that answers to the sensor node
 * (stock vd55g0/vd55g1, an older build, a future upstream vd55g) is not
 * trusted: it may take led_mode with no timing caps behind it.
 *
 * Chain, all through sysfs and all of it required:
 *   <sysroot>/dev/char/<major>:<minor>/device/driver  -> .../bus/i2c/drivers/vd55g
 *   <that>/module                                     -> .../module/vd55g
 *   <that>/parameters/omarchy_sl7_ir_safety           -> integer >= 1
 * The sensor subdev's parent is the i2c client, so "device" is the client.
 */
#define _GNU_SOURCE
#include "ir_trust.h"

#include <errno.h>
#include <limits.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/sysmacros.h>

/* Record the reason (printf style, literal format) and return -EPERM. */
#define DENY(why, len, ...)                                      \
	((why) && (len) ? (void)snprintf((why), (len), __VA_ARGS__) : (void)0, -EPERM)

static int has_suffix(const char *s, const char *suffix)
{
	size_t ls = strlen(s), lx = strlen(suffix);

	return ls >= lx && !strcmp(s + ls - lx, suffix);
}

int ir_is_linux_sl7(const char *modules_root, const char *release)
{
	char path[PATH_MAX], line[64];
	FILE *f;
	int is = 0;

	if (!modules_root || !release || !*release || strchr(release, '/'))
		return 0;
	if (snprintf(path, sizeof(path), "%s/%s/pkgbase", modules_root, release) >= (int)sizeof(path))
		return 0;
	f = fopen(path, "re");
	if (!f)
		return 0;
	if (fgets(line, sizeof(line), f)) {
		line[strcspn(line, "\n")] = '\0';
		is = !strcmp(line, "linux-sl7");
	}
	fclose(f);
	return is;
}

static int read_rev(const char *path, long *rev)
{
	char buf[32], *end;
	FILE *f = fopen(path, "re");
	size_t n;

	if (!f)
		return -errno;
	n = fread(buf, 1, sizeof(buf) - 1, f);
	fclose(f);
	buf[n] = '\0';
	if (n == 0 || buf[0] < '0' || buf[0] > '9')
		return -EINVAL;
	errno = 0;
	*rev = strtol(buf, &end, 10);
	if (errno || (*end != '\0' && *end != '\n') || (*end == '\n' && end[1] != '\0'))
		return -EINVAL;
	return 0;
}

int ir_sensor_driver_check(const char *sysroot, dev_t rdev, char *why, size_t why_len)
{
	char path[PATH_MAX], drv[PATH_MAX], mod[PATH_MAX], param[PATH_MAX];
	long rev = 0;
	int rc;

	if (snprintf(path, sizeof(path), "%s/dev/char/%u:%u/device/driver", sysroot, major(rdev),
		     minor(rdev)) >= (int)sizeof(path))
		return DENY(why, why_len, "sysfs path too long");
	if (!realpath(path, drv))
		return DENY(why, why_len, "the sensor node has no bound driver (%s)", path);
	if (!has_suffix(drv, "/bus/i2c/drivers/vd55g")) {
		const char *base = strrchr(drv, '/');

		return DENY(why, why_len, "sensor bound to driver \"%s\", not vd55g", base ? base + 1 : drv);
	}
	if (snprintf(path, sizeof(path), "%s/module", drv) >= (int)sizeof(path) || !realpath(path, mod))
		return DENY(why, why_len, "driver vd55g has no module link");
	if (!has_suffix(mod, "/module/vd55g"))
		return DENY(why, why_len, "driver vd55g belongs to module \"%s\", not vd55g", mod);
	if (snprintf(param, sizeof(param), "%s/parameters/omarchy_sl7_ir_safety", mod) >= (int)sizeof(param))
		return DENY(why, why_len, "sysfs path too long");
	rc = read_rev(param, &rev);
	if (rc == -ENOENT)
		return DENY(why, why_len,
			    "vd55g has no omarchy_sl7_ir_safety parameter (not the safety-revised build)");
	if (rc < 0)
		return DENY(why, why_len, "omarchy_sl7_ir_safety unreadable or not an integer");
	if (rev < IR_MIN_SAFETY_REV) {
		return DENY(why, why_len, "vd55g safety revision %ld is below the required %d", rev,
			    IR_MIN_SAFETY_REV);
	}
	return 0;
}
