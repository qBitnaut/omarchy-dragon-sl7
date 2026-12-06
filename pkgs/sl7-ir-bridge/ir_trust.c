/* SPDX-License-Identifier: MIT */
/*
 * The bound-driver gate for the IR emitter.
 *
 * The bridge asks the sensor driver to light the emitter, and the driver holds
 * the strobe to Windows' timing. That holds only for drivers known to do so:
 * the safety-revised vd55g of omarchy-sl7-camera-dkms, linux-omarchy's own
 * vd55g0 at a reviewed source (Omarchy patch 3006), and linux-sl7's own driver,
 * which the caller recognises separately. Any other driver that answers to the
 * sensor node (vd55g1, a vd55g0 of another source, an older build, a future
 * upstream vd55g) is not trusted: it may take led_mode with no timing caps
 * behind it.
 *
 * Chains, all through sysfs, one of them required in full:
 *   <sysroot>/dev/char/<major>:<minor>/device/driver  -> .../bus/i2c/drivers/vd55g
 *   <that>/module                                     -> .../module/vd55g
 *   <that>/parameters/omarchy_sl7_ir_safety           -> integer >= 1
 * or
 *   <sysroot>/dev/char/<major>:<minor>/device/driver  -> .../bus/i2c/drivers/vd55g0
 *   <that>/module                                     -> .../module/vd55g0
 *   <that>/srcversion                                 -> in IR_VD55G0_TRUSTED_SRCVERSIONS
 * The sensor subdev's parent is the i2c client, so "device" is the client.
 */
#define _GNU_SOURCE
#include "ir_trust.h"

#include <errno.h>
#include <limits.h>
#include <stdarg.h>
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

/* linux-sl7's release is "<upstream>-<pkgrel>-sl7-ARCH": the PKGBUILD writes
 * localversion "-<pkgrel>" and "-sl7" (pkgbase minus "linux") and config.alarm
 * has CONFIG_LOCALVERSION="-ARCH". Anything else, e.g. "-sl7-extra-ARCH" or
 * "-omarchy", does not match. */
int ir_release_is_linux_sl7(const char *release)
{
	static const char tail[] = "-sl7-ARCH";
	size_t len, i, d;

	if (!release)
		return 0;
	len = strlen(release);
	if (len <= sizeof(tail) - 1 || strcmp(release + len - (sizeof(tail) - 1), tail))
		return 0;
	len -= sizeof(tail) - 1;
	for (d = 0; d < len && release[len - 1 - d] >= '0' && release[len - 1 - d] <= '9'; d++)
		;
	if (d == 0 || d >= len || release[len - 1 - d] != '-')
		return 0;
	len -= d + 1;
	if (release[0] < '0' || release[0] > '9')
		return 0;
	for (i = 0; i < len; i++) {
		char c = release[i];

		if (!((c >= '0' && c <= '9') || (c >= 'A' && c <= 'Z') || (c >= 'a' && c <= 'z') ||
		      c == '.' || c == '_' || c == '+' || c == '~' || c == '-'))
			return 0;
	}
	return 1;
}

static void note(char *how, size_t how_len, const char *fmt, ...) __attribute__((format(printf, 3, 4)));

static void note(char *how, size_t how_len, const char *fmt, ...)
{
	va_list ap;

	if (!how || !how_len)
		return;
	va_start(ap, fmt);
	vsnprintf(how, how_len, fmt, ap);
	va_end(ap);
}

int ir_is_linux_sl7(const char *modules_root, const char *release, char *how, size_t how_len)
{
	char path[PATH_MAX], line[64];
	FILE *f;
	int err;

	if (!modules_root || !release || !*release || strchr(release, '/')) {
		note(how, how_len, "no usable kernel release");
		return 0;
	}
	if (snprintf(path, sizeof(path), "%s/%s/pkgbase", modules_root, release) >= (int)sizeof(path)) {
		note(how, how_len, "pkgbase path too long");
		return 0;
	}
	f = fopen(path, "re");
	if (f) {
		line[0] = '\0';
		if (fgets(line, sizeof(line), f))
			line[strcspn(line, "\n")] = '\0';
		fclose(f);
		/* Readable: the package's own word is final either way. */
		if (!strcmp(line, "linux-sl7")) {
			note(how, how_len, "pkgbase is linux-sl7");
			return 1;
		}
		note(how, how_len, "pkgbase says \"%s\", not linux-sl7", line);
		return 0;
	}
	/* Unreadable (a sandbox may hide /usr/lib/modules): fall back to the
	 * release string, which the running kernel itself reports. */
	err = errno;
	if (ir_release_is_linux_sl7(release)) {
		note(how, how_len, "release %s has linux-sl7's form; pkgbase unreadable: %s", release,
		     strerror(err));
		return 1;
	}
	note(how, how_len, "pkgbase %s unreadable (%s) and release %s is not linux-sl7's form", path,
	     strerror(err), release);
	return 0;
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

int ir_vd55g0_srcversion_trusted(const char *srcversion)
{
	const char *p = IR_VD55G0_TRUSTED_SRCVERSIONS;
	size_t n;

	if (!srcversion || !*srcversion)
		return 0;
	n = strlen(srcversion);
	while (*p) {
		size_t len = strcspn(p, " ");

		if (len == n && !strncmp(p, srcversion, n))
			return 1;
		p += len;
		p += strspn(p, " ");
	}
	return 0;
}

/* The module's srcversion: one line of upper case hex digits, as the kernel
 * writes it. */
static int read_srcversion(const char *path, char *out, size_t len)
{
	char buf[64];
	FILE *f = fopen(path, "re");
	size_t n, i;

	if (!f)
		return -errno;
	n = fread(buf, 1, sizeof(buf) - 1, f);
	fclose(f);
	buf[n] = '\0';
	if (n >= 2 && buf[n - 1] == '\n')
		buf[--n] = '\0';
	if (n == 0 || n >= len)
		return -EINVAL;
	for (i = 0; i < n; i++) {
		if (!((buf[i] >= '0' && buf[i] <= '9') || (buf[i] >= 'A' && buf[i] <= 'F')))
			return -EINVAL;
	}
	memcpy(out, buf, n + 1);
	return 0;
}

/* <drv>: the resolved driver directory, an i2c driver called vd55g0. */
static int vd55g0_check(const char *drv, char *why, size_t why_len, char *how, size_t how_len)
{
	char path[PATH_MAX], mod[PATH_MAX], src[40];
	int rc;

	if (snprintf(path, sizeof(path), "%s/module", drv) >= (int)sizeof(path) || !realpath(path, mod))
		return DENY(why, why_len, "driver vd55g0 has no module link");
	if (!has_suffix(mod, "/module/vd55g0"))
		return DENY(why, why_len, "driver vd55g0 belongs to module \"%s\", not vd55g0", mod);
	if (snprintf(path, sizeof(path), "%s/srcversion", mod) >= (int)sizeof(path))
		return DENY(why, why_len, "sysfs path too long");
	rc = read_srcversion(path, src, sizeof(src));
	if (rc == -ENOENT)
		return DENY(why, why_len, "vd55g0 has no srcversion (its source cannot be told)");
	if (rc < 0)
		return DENY(why, why_len, "vd55g0 srcversion unreadable or malformed");
	if (!ir_vd55g0_srcversion_trusted(src))
		return DENY(why, why_len,
			    "vd55g0 srcversion %s is not a reviewed source (strobe limits not known to be there)",
			    src);
	note(how, how_len, "linux-omarchy's vd55g0, reviewed source (srcversion %s)", src);
	return 0;
}

int ir_sensor_is_vd55g0(const char *sysroot, dev_t rdev)
{
	char path[PATH_MAX], drv[PATH_MAX];

	if (!sysroot || snprintf(path, sizeof(path), "%s/dev/char/%u:%u/device/driver", sysroot,
				 major(rdev), minor(rdev)) >= (int)sizeof(path))
		return 0;
	if (!realpath(path, drv))
		return 0;
	return has_suffix(drv, "/bus/i2c/drivers/vd55g0");
}

int ir_sensor_driver_check(const char *sysroot, dev_t rdev, char *why, size_t why_len, char *how,
			   size_t how_len)
{
	char path[PATH_MAX], drv[PATH_MAX], mod[PATH_MAX], param[PATH_MAX];
	long rev = 0;
	int rc;

	if (snprintf(path, sizeof(path), "%s/dev/char/%u:%u/device/driver", sysroot, major(rdev),
		     minor(rdev)) >= (int)sizeof(path))
		return DENY(why, why_len, "sysfs path too long");
	if (!realpath(path, drv))
		return DENY(why, why_len, "the sensor node has no bound driver (%s)", path);
	if (has_suffix(drv, "/bus/i2c/drivers/vd55g0"))
		return vd55g0_check(drv, why, why_len, how, how_len);
	if (!has_suffix(drv, "/bus/i2c/drivers/vd55g")) {
		const char *base = strrchr(drv, '/');

		return DENY(why, why_len, "sensor bound to driver \"%s\", not vd55g or vd55g0",
			    base ? base + 1 : drv);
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
	note(how, how_len, "the safety-revised vd55g (revision %ld)", rev);
	return 0;
}
