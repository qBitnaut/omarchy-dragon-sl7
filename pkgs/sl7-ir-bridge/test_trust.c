/* SPDX-License-Identifier: MIT */
/* Unit tests for the bound-driver gate and the linux-sl7 recognition, against
 * fixture sysfs and modules trees in a temporary directory. They touch nothing
 * outside it. Run with: make check */
#define _GNU_SOURCE
#include "ir_trust.h"

#include <errno.h>
#include <ftw.h>
#include <limits.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <sys/sysmacros.h>
#include <unistd.h>

static int fails;

#define CHECK(c)                                                         \
	do {                                                             \
		if (!(c)) {                                              \
			fprintf(stderr, "FAIL %s:%d: %s\n", __FILE__,    \
				__LINE__, #c);                           \
			fails++;                                         \
		}                                                        \
	} while (0)

#define RDEV makedev(81, 3)

static char root[PATH_MAX];

static void path_of(char *out, const char *rel)
{
	snprintf(out, PATH_MAX, "%s/%s", root, rel);
}

static void mk(const char *rel)
{
	char cmd[PATH_MAX];

	path_of(cmd, rel);
	/* mkdir -p, one level at a time */
	for (char *p = cmd + strlen(root) + 1; *p; p++) {
		if (*p == '/') {
			*p = '\0';
			mkdir(cmd, 0755);
			*p = '/';
		}
	}
	mkdir(cmd, 0755);
}

static void ln(const char *target, const char *rel)
{
	char p[PATH_MAX];

	path_of(p, rel);
	if (symlink(target, p) < 0)
		perror("symlink");
}

static void put(const char *rel, const char *content)
{
	char p[PATH_MAX];
	FILE *f;

	path_of(p, rel);
	f = fopen(p, "w");
	if (!f) {
		perror("fopen");
		return;
	}
	fputs(content, f);
	fclose(f);
}

static int rm_cb(const char *p, const struct stat *st, int flag, struct FTW *w)
{
	(void)st;
	(void)flag;
	(void)w;
	return remove(p);
}

static void fresh(void)
{
	snprintf(root, sizeof(root), "/tmp/test_trust.XXXXXX");
	if (!mkdtemp(root)) {
		perror("mkdtemp");
		exit(2);
	}
}

static void drop(void)
{
	nftw(root, rm_cb, 16, FTW_DEPTH | FTW_PHYS);
}

/* The sensor node's sysfs entry: dev/char/81:3 -> .../video4linux/v4l-subdev3,
 * whose "device" is the i2c client 0-0010. drv is the client's bound driver
 * (a directory <bus>/drivers/<drv>), or NULL for none, or "dangling". */
static void node(const char *bus, const char *drv)
{
	mk("devices/i2c-0/0-0010/video4linux/v4l-subdev3");
	ln("../..", "devices/i2c-0/0-0010/video4linux/v4l-subdev3/device");
	mk("dev/char");
	ln("../../devices/i2c-0/0-0010/video4linux/v4l-subdev3", "dev/char/81:3");
	if (drv && !strcmp(drv, "dangling")) {
		ln("../../../bus/i2c/drivers/nothing", "devices/i2c-0/0-0010/driver");
	} else if (drv) {
		char d[PATH_MAX], t[PATH_MAX];

		snprintf(d, sizeof(d), "bus/%s/drivers/%s", bus, drv);
		mk(d);
		snprintf(t, sizeof(t), "../../../%s", d);
		ln(t, "devices/i2c-0/0-0010/driver");
	}
}

/* module <name>: module/<name>/parameters, with the driver's module link. */
static void module(const char *bus, const char *drv, const char *mod, const char *param)
{
	char d[PATH_MAX], t[PATH_MAX], pf[PATH_MAX];

	snprintf(d, sizeof(d), "module/%s/parameters", mod);
	mk(d);
	if (param) {
		snprintf(pf, sizeof(pf), "%s/omarchy_sl7_ir_safety", d);
		put(pf, param);
	}
	snprintf(d, sizeof(d), "bus/%s/drivers/%s/module", bus, drv);
	snprintf(t, sizeof(t), "../../../../module/%s", mod);
	ln(t, d);
}

/* srcversion <mod> <content>: module/<mod>/srcversion. */
static void srcversion(const char *mod, const char *content)
{
	char f[PATH_MAX];

	snprintf(f, sizeof(f), "module/%s", mod);
	mk(f);
	snprintf(f, sizeof(f), "module/%s/srcversion", mod);
	put(f, content);
}

static int check_fixture(void)
{
	char why[200];

	return ir_sensor_driver_check(root, RDEV, why, sizeof(why), NULL, 0);
}

/* linux-omarchy's vd55g0: trusted only at a reviewed srcversion. */
static void test_vd55g0(void)
{
	char why[200], how[200];

	/* the reviewed 7.3.6-29 source: trusted, with or without the newline */
	CHECK(ir_vd55g0_srcversion_trusted("D8D774DA3503A5F69364596") == 1);
	fresh();
	node("i2c", "vd55g0");
	module("i2c", "vd55g0", "vd55g0", NULL);
	srcversion("vd55g0", "D8D774DA3503A5F69364596\n");
	how[0] = '\0';
	CHECK(ir_sensor_driver_check(root, RDEV, why, sizeof(why), how, sizeof(how)) == 0);
	CHECK(strstr(how, "vd55g0") && strstr(how, "D8D774DA3503A5F69364596"));
	CHECK(ir_sensor_driver_check(root, RDEV, NULL, 0, NULL, 0) == 0);
	drop();

	fresh();
	node("i2c", "vd55g0");
	module("i2c", "vd55g0", "vd55g0", NULL);
	srcversion("vd55g0", "D8D774DA3503A5F69364596");
	CHECK(check_fixture() == 0);
	drop();

	/* another source, a prefix or an extension of the reviewed one, lower
	 * case, junk, empty, two lines: not trusted */
	static const char *const bad[] = {
		"0123456789ABCDEF0123456\n", "D8D774DA3503A5F6936459\n", "D8D774DA3503A5F693645960\n",
		"d8d774da3503a5f69364596\n", "D8D774DA3503A5F69364596 \n", " D8D774DA3503A5F69364596\n",
		"D8D774DA3503A5F69364596\n\n", "D8D774DA3503A5F69364596\nX\n", "", "\n",
		"D8D774DA3503A5F69364596 D8D774DA3503A5F69364596\n",
	};

	for (size_t i = 0; i < sizeof(bad) / sizeof(bad[0]); i++) {
		fresh();
		node("i2c", "vd55g0");
		module("i2c", "vd55g0", "vd55g0", NULL);
		srcversion("vd55g0", bad[i]);
		CHECK(check_fixture() == -EPERM);
		drop();
	}
	CHECK(ir_vd55g0_srcversion_trusted("") == 0);
	CHECK(ir_vd55g0_srcversion_trusted(NULL) == 0);
	CHECK(ir_vd55g0_srcversion_trusted("D8D774DA3503A5F") == 0);

	fresh();
	node("i2c", "vd55g0");
	module("i2c", "vd55g0", "vd55g0", NULL);
	srcversion("vd55g0", "0123456789ABCDEF0123456\n");
	CHECK(ir_sensor_driver_check(root, RDEV, why, sizeof(why), NULL, 0) == -EPERM);
	CHECK(strstr(why, "not a reviewed source") != NULL);
	drop();

	/* no srcversion file */
	fresh();
	node("i2c", "vd55g0");
	module("i2c", "vd55g0", "vd55g0", NULL);
	CHECK(ir_sensor_driver_check(root, RDEV, why, sizeof(why), NULL, 0) == -EPERM);
	CHECK(strstr(why, "no srcversion") != NULL);
	drop();

	/* driver vd55g0 of another module, even one with the reviewed srcversion */
	fresh();
	node("i2c", "vd55g0");
	module("i2c", "vd55g0", "vd55g0_other", NULL);
	srcversion("vd55g0_other", "D8D774DA3503A5F69364596\n");
	CHECK(check_fixture() == -EPERM);
	drop();

	/* driver vd55g0 without a module link (built in), module dir present */
	fresh();
	node("i2c", "vd55g0");
	srcversion("vd55g0", "D8D774DA3503A5F69364596\n");
	CHECK(check_fixture() == -EPERM);
	drop();

	/* a driver called vd55g0 on another bus */
	fresh();
	node("platform", "vd55g0");
	module("platform", "vd55g0", "vd55g0", NULL);
	srcversion("vd55g0", "D8D774DA3503A5F69364596\n");
	CHECK(check_fixture() == -EPERM);
	drop();

	/* the safety parameter of the DKMS vd55g does not make vd55g0 trusted,
	 * and the reviewed srcversion does not make vd55g1 or vd55g trusted */
	fresh();
	node("i2c", "vd55g0");
	module("i2c", "vd55g0", "vd55g0", "1\n");
	CHECK(check_fixture() == -EPERM);
	drop();

	fresh();
	node("i2c", "vd55g1");
	module("i2c", "vd55g1", "vd55g1", NULL);
	srcversion("vd55g1", "D8D774DA3503A5F69364596\n");
	CHECK(check_fixture() == -EPERM);
	drop();

	fresh();
	node("i2c", "vd55g");
	module("i2c", "vd55g", "vd55g", NULL);
	srcversion("vd55g", "D8D774DA3503A5F69364596\n");
	CHECK(check_fixture() == -EPERM);
	drop();
}

static void test_driver_gate(void)
{
	char why[200];

	char how[200];

	/* vd55g with the parameter at 1 or more: trusted */
	fresh();
	node("i2c", "vd55g");
	module("i2c", "vd55g", "vd55g", "1\n");
	CHECK(ir_sensor_driver_check(root, RDEV, why, sizeof(why), NULL, 0) == 0);
	how[0] = '\0';
	CHECK(ir_sensor_driver_check(root, RDEV, why, sizeof(why), how, sizeof(how)) == 0);
	CHECK(strstr(how, "safety-revised vd55g (revision 1)") != NULL);
	drop();

	fresh();
	node("i2c", "vd55g");
	module("i2c", "vd55g", "vd55g", "2");
	CHECK(check_fixture() == 0);
	drop();

	/* revision 0, negative, junk, empty, trailing junk, no file */
	static const char *const bad[] = { "0\n", "-1\n", "abc\n", "", "\n", "1x\n", "1\n\n", " 1\n", "1 \n" };

	for (size_t i = 0; i < sizeof(bad) / sizeof(bad[0]); i++) {
		fresh();
		node("i2c", "vd55g");
		module("i2c", "vd55g", "vd55g", bad[i]);
		CHECK(check_fixture() == -EPERM);
		drop();
	}
	fresh();
	node("i2c", "vd55g");
	module("i2c", "vd55g", "vd55g", NULL);
	CHECK(ir_sensor_driver_check(root, RDEV, why, sizeof(why), NULL, 0) == -EPERM);
	CHECK(strstr(why, "no omarchy_sl7_ir_safety") != NULL);
	drop();

	/* stock driver names: not trusted, even when a module of that name exists
	 * and a vd55g module with the parameter is loaded as well */
	fresh();
	node("i2c", "vd55g0");
	module("i2c", "vd55g0", "vd55g0", NULL);
	mk("module/vd55g/parameters");
	put("module/vd55g/parameters/omarchy_sl7_ir_safety", "1\n");
	CHECK(ir_sensor_driver_check(root, RDEV, why, sizeof(why), NULL, 0) == -EPERM);
	CHECK(strstr(why, "vd55g0") != NULL);
	drop();

	fresh();
	node("i2c", "vd55g1");
	module("i2c", "vd55g1", "vd55g1", "1\n");
	CHECK(check_fixture() == -EPERM);
	drop();

	test_vd55g0();

	/* driver vd55g, but its module is another one */
	fresh();
	node("i2c", "vd55g");
	module("i2c", "vd55g", "vd55g_other", "1\n");
	CHECK(check_fixture() == -EPERM);
	drop();

	/* driver vd55g without a module link (built in) */
	fresh();
	node("i2c", "vd55g");
	mk("module/vd55g/parameters");
	put("module/vd55g/parameters/omarchy_sl7_ir_safety", "1\n");
	CHECK(check_fixture() == -EPERM);
	drop();

	/* a driver called vd55g on another bus */
	fresh();
	node("platform", "vd55g");
	module("platform", "vd55g", "vd55g", "1\n");
	CHECK(check_fixture() == -EPERM);
	drop();

	/* unbound, dangling, no sysfs entry at all */
	fresh();
	node("i2c", NULL);
	CHECK(check_fixture() == -EPERM);
	drop();

	fresh();
	node("i2c", "dangling");
	CHECK(check_fixture() == -EPERM);
	drop();

	fresh();
	CHECK(check_fixture() == -EPERM);
	drop();

	/* a different device number is not found */
	fresh();
	node("i2c", "vd55g");
	module("i2c", "vd55g", "vd55g", "1\n");
	CHECK(ir_sensor_driver_check(root, makedev(81, 4), why, sizeof(why), NULL, 0) == -EPERM);
	/* NULL reason buffer is allowed */
	CHECK(ir_sensor_driver_check(root, makedev(81, 4), NULL, 0, NULL, 0) == -EPERM);
	drop();
}

static void kernel(const char *rel, const char *content)
{
	char dir[PATH_MAX], file[PATH_MAX];

	snprintf(dir, sizeof(dir), "%s", rel);
	mk(dir);
	if (content) {
		snprintf(file, sizeof(file), "%s/pkgbase", rel);
		put(file, content);
	}
}

static void test_linux_sl7(void)
{
	char how[256];

	fresh();
	kernel("7.2.15-sl7", "linux-sl7\n");
	kernel("7.2.15-sl7-nonl", "linux-sl7");
	kernel("7.3.6-1-omarchy", "linux-omarchy\n");
	kernel("7.3.6-2-omarchy", "linux-sl7-extra\n");
	kernel("7.3.6-3-omarchy", "xlinux-sl7\n");
	kernel("7.3.6-4-omarchy", "");
	kernel("7.3.6-5-omarchy", NULL);
	CHECK(ir_is_linux_sl7(root, "7.2.15-sl7", how, sizeof(how)) == 1);
	CHECK(strstr(how, "pkgbase is linux-sl7"));
	CHECK(ir_is_linux_sl7(root, "7.2.15-sl7-nonl", how, sizeof(how)) == 1);
	CHECK(ir_is_linux_sl7(root, "7.3.6-1-omarchy", how, sizeof(how)) == 0);
	CHECK(strstr(how, "pkgbase says \"linux-omarchy\""));
	CHECK(ir_is_linux_sl7(root, "7.3.6-2-omarchy", how, sizeof(how)) == 0);
	CHECK(ir_is_linux_sl7(root, "7.3.6-3-omarchy", how, sizeof(how)) == 0);
	CHECK(ir_is_linux_sl7(root, "7.3.6-4-omarchy", how, sizeof(how)) == 0);
	CHECK(ir_is_linux_sl7(root, "7.3.6-5-omarchy", how, sizeof(how)) == 0);
	CHECK(strstr(how, "unreadable") && strstr(how, "not linux-sl7's form"));
	CHECK(ir_is_linux_sl7(root, "no-such-kernel", how, sizeof(how)) == 0);
	CHECK(ir_is_linux_sl7(root, "", how, sizeof(how)) == 0);
	CHECK(ir_is_linux_sl7(root, "../7.2.15-sl7", how, sizeof(how)) == 0);
	CHECK(ir_is_linux_sl7(NULL, "7.2.15-sl7", how, sizeof(how)) == 0);
	CHECK(ir_is_linux_sl7(root, NULL, how, sizeof(how)) == 0);
	CHECK(ir_is_linux_sl7(root, "7.2.15-sl7", NULL, 0) == 1);

	/* pkgbase unreadable (ProtectKernelModules=yes hides /usr/lib/modules):
	 * the release decides. The real laptop case first. */
	CHECK(ir_is_linux_sl7("/nonexistent-modules-root", "7.2.15-31-sl7-ARCH", how, sizeof(how)) == 1);
	CHECK(strstr(how, "linux-sl7's form") && strstr(how, "pkgbase unreadable"));
	CHECK(ir_is_linux_sl7(root, "7.2.15-31-sl7-ARCH", how, sizeof(how)) == 1); /* dir present, no file */
	CHECK(ir_is_linux_sl7("/nonexistent-modules-root", "7.2.15-31-sl7-ARCH", NULL, 0) == 1);
	CHECK(ir_is_linux_sl7("/nonexistent-modules-root", "7.2.15-sl7", how, sizeof(how)) == 0);
	CHECK(strstr(how, "unreadable") && strstr(how, "No such file"));
	CHECK(ir_is_linux_sl7("/nonexistent-modules-root", "7.3.6-4-omarchy", how, sizeof(how)) == 0);
	CHECK(ir_is_linux_sl7("/nonexistent-modules-root", "7.2.15-4-omarchy", how, sizeof(how)) == 0);
	/* a readable pkgbase is final even when the release looks like linux-sl7 */
	kernel("7.2.15-31-sl7-ARCH", "linux-omarchy\n");
	CHECK(ir_is_linux_sl7(root, "7.2.15-31-sl7-ARCH", how, sizeof(how)) == 0);
	CHECK(strstr(how, "pkgbase says \"linux-omarchy\""));

	/* release shape */
	CHECK(ir_release_is_linux_sl7("7.2.15-31-sl7-ARCH") == 1);
	CHECK(ir_release_is_linux_sl7("7.2.15-1-sl7-ARCH") == 1);
	CHECK(ir_release_is_linux_sl7("7.3.0-rc1-2-sl7-ARCH") == 1);
	CHECK(ir_release_is_linux_sl7("7.2.15-sl7-ARCH") == 0);
	CHECK(ir_release_is_linux_sl7("7.2.15--sl7-ARCH") == 0);
	CHECK(ir_release_is_linux_sl7("7.2.15-31-sl7") == 0);
	CHECK(ir_release_is_linux_sl7("7.2.15-31-sl7-extra-ARCH") == 0);
	CHECK(ir_release_is_linux_sl7("7.2.15-31-xsl7-ARCH") == 0);
	CHECK(ir_release_is_linux_sl7("-31-sl7-ARCH") == 0);
	CHECK(ir_release_is_linux_sl7("-sl7-ARCH") == 0);
	CHECK(ir_release_is_linux_sl7("sl7-ARCH") == 0);
	CHECK(ir_release_is_linux_sl7("7.2.15-4-omarchy") == 0);
	CHECK(ir_release_is_linux_sl7("7.2.15-31-sl7-ARCH ") == 0);
	CHECK(ir_release_is_linux_sl7("7.2.15/../31-sl7-ARCH") == 0);
	CHECK(ir_release_is_linux_sl7("") == 0);
	CHECK(ir_release_is_linux_sl7(NULL) == 0);
	drop();
}

/* ir_sensor_is_vd55g0: the bound driver's name and bus only, not trust. */
static void test_is_vd55g0(void)
{
	fresh();
	node("i2c", "vd55g0");
	CHECK(ir_sensor_is_vd55g0(root, RDEV) == 1);
	/* no module link or srcversion needed: an untrusted vd55g0 is still one */
	module("i2c", "vd55g0", "vd55g0", NULL);
	srcversion("vd55g0", "0123456789ABCDEF0123456\n");
	CHECK(ir_sensor_is_vd55g0(root, RDEV) == 1);
	CHECK(ir_sensor_is_vd55g0(root, makedev(81, 4)) == 0);
	CHECK(ir_sensor_is_vd55g0(NULL, RDEV) == 0);
	drop();

	/* linux-sl7's and the DKMS driver are vd55g: not vd55g0 */
	fresh();
	node("i2c", "vd55g");
	module("i2c", "vd55g", "vd55g", "1\n");
	CHECK(ir_sensor_is_vd55g0(root, RDEV) == 0);
	drop();

	fresh();
	node("i2c", "vd55g1");
	CHECK(ir_sensor_is_vd55g0(root, RDEV) == 0);
	drop();

	fresh();
	node("platform", "vd55g0");
	CHECK(ir_sensor_is_vd55g0(root, RDEV) == 0);
	drop();

	fresh();
	node("i2c", NULL);
	CHECK(ir_sensor_is_vd55g0(root, RDEV) == 0);
	drop();

	fresh();
	node("i2c", "dangling");
	CHECK(ir_sensor_is_vd55g0(root, RDEV) == 0);
	drop();

	fresh();
	CHECK(ir_sensor_is_vd55g0(root, RDEV) == 0);
	drop();
}

int main(void)
{
	test_driver_gate();
	test_is_vd55g0();
	test_linux_sl7();
	if (fails) {
		fprintf(stderr, "%d check(s) failed\n", fails);
		return 1;
	}
	puts("test_trust: all checks passed");
	return 0;
}
