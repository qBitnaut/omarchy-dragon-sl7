/* SPDX-License-Identifier: MIT */
/* Unit tests for the system sleep state machine (ir_sleep.c) with a fake bus
 * layer: no D-Bus, no camera. Run with: make check */
#define _GNU_SOURCE
#include "ir_sleep.h"

#include <errno.h>
#include <stdio.h>
#include <string.h>

static int fails;

#define CHECK(c)                                                         \
	do {                                                             \
		if (!(c)) {                                              \
			fprintf(stderr, "FAIL %s:%d: %s\n", __FILE__,    \
				__LINE__, #c);                           \
			fails++;                                         \
		}                                                        \
	} while (0)

/* The fake bus and camera. */
struct fake {
	int next_fd;		/* fd the next inhibit returns */
	int inhibit_err;	/* when non-zero, inhibit fails with -inhibit_err */
	int inhibits, releases, stops, resumes;
	int held;		/* inhibitors held right now */
	int last_released;
	bool running;		/* a camera session is active */
	bool held_at_stop;	/* an inhibitor was held when the session stopped */
	int stops_with_session;
};

static int fake_inhibit(void *ctx)
{
	struct fake *f = ctx;

	f->inhibits++;
	if (f->inhibit_err)
		return -f->inhibit_err;
	f->held++;
	return f->next_fd++;
}

static void fake_release(void *ctx, int fd)
{
	struct fake *f = ctx;

	f->releases++;
	f->held--;
	f->last_released = fd;
}

static bool fake_stop(void *ctx)
{
	struct fake *f = ctx;
	bool was = f->running;

	f->stops++;
	f->held_at_stop = f->held > 0;
	if (was)
		f->stops_with_session++;
	f->running = false;
	return was;
}

static void fake_resumed(void *ctx)
{
	((struct fake *)ctx)->resumes++;
}

static const struct ir_sleep_ops ops = {
	.inhibit = fake_inhibit,
	.release = fake_release,
	.stop_session = fake_stop,
	.resumed = fake_resumed,
};

static void setup(struct ir_sleep *s, struct fake *f)
{
	memset(f, 0, sizeof(*f));
	f->next_fd = 10;
	ir_sleep_init(s, &ops, f);
}

/* Before the bus is up (or with no bus at all): no inhibitor, sessions
 * allowed, a PrepareForSleep never arrives. */
static void test_no_bus(void)
{
	struct ir_sleep s;
	struct fake f;

	setup(&s, &f);
	CHECK(!s.enabled);
	CHECK(s.inhibit_fd == -1);
	CHECK(ir_sleep_session_allowed(&s));
	CHECK(f.inhibits == 0);
}

/* The full cycle: inhibitor at start, session stopped and refused on sleep
 * while the inhibitor is still held, released after the stop, re-taken on
 * resume. */
static void test_cycle(void)
{
	struct ir_sleep s;
	struct fake f;
	int cycle;

	setup(&s, &f);
	ir_sleep_enable(&s, false);
	CHECK(s.enabled);
	CHECK(f.inhibits == 1);
	CHECK(s.inhibit_fd == 10);
	CHECK(f.held == 1);
	CHECK(ir_sleep_session_allowed(&s));

	for (cycle = 0; cycle < 3; cycle++) {
		int fd = s.inhibit_fd;

		f.running = true;
		ir_sleep_prepare(&s, true);
		CHECK(s.sleeping);
		CHECK(!f.running);
		CHECK(f.held_at_stop);	/* logind still waits while we stop */
		CHECK(f.held == 0);	/* ... and no longer after */
		CHECK(f.last_released == fd);
		CHECK(s.inhibit_fd == -1);
		CHECK(!ir_sleep_session_allowed(&s));
		CHECK(!ir_sleep_session_allowed(&s));
		CHECK(f.resumes == cycle);

		ir_sleep_prepare(&s, false);
		CHECK(!s.sleeping);
		CHECK(ir_sleep_session_allowed(&s));
		CHECK(f.held == 1);
		CHECK(s.inhibit_fd >= 0 && s.inhibit_fd != fd);
		CHECK(f.resumes == cycle + 1);
	}
	CHECK(f.inhibits == 4);
	CHECK(f.releases == 3);
	CHECK(f.stops_with_session == 3);
}

/* Sleep with no session active: nothing to stop, still refused, inhibitor
 * still released. */
static void test_idle_sleep(void)
{
	struct ir_sleep s;
	struct fake f;

	setup(&s, &f);
	ir_sleep_enable(&s, false);
	ir_sleep_prepare(&s, true);
	CHECK(f.stops == 1);
	CHECK(f.stops_with_session == 0);
	CHECK(f.held == 0);
	CHECK(!ir_sleep_session_allowed(&s));
}

/* Duplicate signals change nothing. */
static void test_duplicates(void)
{
	struct ir_sleep s;
	struct fake f;

	setup(&s, &f);
	ir_sleep_enable(&s, false);
	ir_sleep_prepare(&s, true);
	ir_sleep_prepare(&s, true);
	CHECK(f.stops == 1);
	CHECK(f.releases == 1);
	CHECK(s.sleeping);
	ir_sleep_prepare(&s, false);
	ir_sleep_prepare(&s, false);
	CHECK(f.inhibits == 2);
	CHECK(f.held == 1);
	CHECK(f.resumes == 1);
	CHECK(!s.sleeping);
}

/* logind refuses the inhibitor: sessions are still stopped and refused on
 * sleep, and the inhibitor is tried again on resume. */
static void test_inhibit_fails(void)
{
	struct ir_sleep s;
	struct fake f;

	setup(&s, &f);
	f.inhibit_err = EACCES;
	ir_sleep_enable(&s, false);
	CHECK(s.inhibit_fd == -1);
	CHECK(s.inhibit_failures == 1);
	f.running = true;
	ir_sleep_prepare(&s, true);
	CHECK(!f.running);
	CHECK(f.releases == 0);
	CHECK(!ir_sleep_session_allowed(&s));
	f.inhibit_err = 0;
	ir_sleep_prepare(&s, false);
	CHECK(f.inhibits == 2);
	CHECK(s.inhibit_fd >= 0);
	CHECK(s.inhibit_failures == 0);
	CHECK(ir_sleep_session_allowed(&s));
}

/* Started (or reconnected) while logind is already preparing for sleep:
 * sleeping at once, no inhibitor until resume. */
static void test_start_while_preparing(void)
{
	struct ir_sleep s;
	struct fake f;

	setup(&s, &f);
	ir_sleep_enable(&s, true);
	CHECK(s.sleeping);
	CHECK(f.inhibits == 0);
	CHECK(f.stops == 1);
	CHECK(!ir_sleep_session_allowed(&s));
	ir_sleep_prepare(&s, false);
	CHECK(!s.sleeping);
	CHECK(f.inhibits == 1);
	CHECK(f.held == 1);
	CHECK(ir_sleep_session_allowed(&s));
}

/* Reconnected after a resume that was missed: the resume path runs. */
static void test_reconnect_after_missed_resume(void)
{
	struct ir_sleep s;
	struct fake f;

	setup(&s, &f);
	ir_sleep_enable(&s, false);
	ir_sleep_prepare(&s, true);
	ir_sleep_enable(&s, false);	/* PreparingForSleep is false again */
	CHECK(!s.sleeping);
	CHECK(f.resumes == 1);
	CHECK(f.held == 1);
	CHECK(ir_sleep_session_allowed(&s));
}

/* The bus goes away: the inhibitor is dropped and the bridge fails open. */
static void test_disable(void)
{
	struct ir_sleep s;
	struct fake f;

	setup(&s, &f);
	ir_sleep_enable(&s, false);
	ir_sleep_disable(&s, "test: bus gone");
	CHECK(!s.enabled);
	CHECK(f.held == 0);
	CHECK(s.inhibit_fd == -1);
	CHECK(ir_sleep_session_allowed(&s));

	setup(&s, &f);
	ir_sleep_enable(&s, false);
	ir_sleep_prepare(&s, true);
	ir_sleep_disable(&s, "test: bus gone");
	CHECK(!s.sleeping);
	CHECK(ir_sleep_session_allowed(&s));
	CHECK(f.releases == 1);

	/* disabling twice, or before enabling, is harmless */
	ir_sleep_disable(&s, "test: again");
	CHECK(f.releases == 1);
}

int main(void)
{
	test_no_bus();
	test_cycle();
	test_idle_sleep();
	test_duplicates();
	test_inhibit_fails();
	test_start_while_preparing();
	test_reconnect_after_missed_resume();
	test_disable();
	if (fails) {
		fprintf(stderr, "test_sleep: %d failure(s)\n", fails);
		return 1;
	}
	printf("test_sleep: all checks passed\n");
	return 0;
}
