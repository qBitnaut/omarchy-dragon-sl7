/* SPDX-License-Identifier: MIT */
#ifndef IR_SLEEP_H
#define IR_SLEEP_H

#include <stdbool.h>
#include <stdint.h>

/* System sleep (suspend, hibernate) state machine. The vd55g driver has no
 * system-sleep PM ops, so the sensor must not be streaming when the system
 * goes down. logind announces sleep with PrepareForSleep(true) and waits for
 * delay inhibitors (InhibitDelayMaxSec, 5 s by default); after resume it sends
 * PrepareForSleep(false).
 *
 * This file holds only the decisions; the bus is behind ir_sleep_ops so that
 * test_sleep.c can drive it with a fake. ir_logind.c is the real bus layer. */

struct ir_sleep_ops {
	/* Take a logind "sleep" delay inhibitor. Returns the fd that holds it
	 * (closing it releases it) or -errno. */
	int (*inhibit)(void *ctx);
	/* Release the inhibitor held by <fd>. */
	void (*release)(void *ctx, int fd);
	/* Stop the active camera session now (emitter off, stream off, sensor
	 * released). Returns true when a session was running. */
	bool (*stop_session)(void *ctx);
	/* Back from sleep: sessions are allowed again (resync the consumer). */
	void (*resumed)(void *ctx);
};

struct ir_sleep {
	const struct ir_sleep_ops *ops;
	void *ctx;
	bool enabled;		/* the bus layer is up and subscribed */
	bool sleeping;		/* between PrepareForSleep(true) and (false) */
	bool refused_logged;	/* a refused session was logged in this sleep */
	int inhibit_fd;		/* -1: no inhibitor held */
	unsigned inhibit_failures;	/* consecutive failed Inhibit calls */
};

void ir_sleep_init(struct ir_sleep *s, const struct ir_sleep_ops *ops, void *ctx);

/* The bus layer is up and subscribed to PrepareForSleep. <preparing> is
 * logind's PreparingForSleep property at that moment: true starts in the
 * sleeping state (the bridge was started or reconnected while the system is
 * going down), false takes the delay inhibitor. */
void ir_sleep_enable(struct ir_sleep *s, bool preparing);

/* The bus layer is gone: drop the inhibitor and fail open (sessions are
 * allowed again; only sleep protection is lost). */
void ir_sleep_disable(struct ir_sleep *s, const char *why);

/* logind's PrepareForSleep(<start>). */
void ir_sleep_prepare(struct ir_sleep *s, bool start);

/* May a new camera session start now? false while sleeping (logged once per
 * sleep). */
bool ir_sleep_session_allowed(struct ir_sleep *s);

#endif
