/* SPDX-License-Identifier: MIT */
/* System sleep state machine; see ir_sleep.h. */
#define _GNU_SOURCE
#include "ir_sleep.h"
#include "ir_common.h"

#include <string.h>

void ir_sleep_init(struct ir_sleep *s, const struct ir_sleep_ops *ops, void *ctx)
{
	memset(s, 0, sizeof(*s));
	s->ops = ops;
	s->ctx = ctx;
	s->inhibit_fd = -1;
}

static void take_inhibitor(struct ir_sleep *s)
{
	int fd;

	if (s->inhibit_fd >= 0)
		return;
	fd = s->ops->inhibit(s->ctx);
	if (fd < 0) {
		/* Sessions still stop on PrepareForSleep(true); logind just does
		 * not wait for it. Say it once per failure streak. */
		ir_log(s->inhibit_failures ? IR_LOG_DEBUG : IR_LOG_WARN,
		       "sleep: cannot take the logind delay inhibitor: %s (the camera is "
		       "still stopped on sleep, but logind will not wait for it)", strerror(-fd));
		s->inhibit_failures++;
		return;
	}
	s->inhibit_fd = fd;
	s->inhibit_failures = 0;
	ir_log(IR_LOG_DEBUG, "sleep: delay inhibitor taken (fd %d)", fd);
}

static void drop_inhibitor(struct ir_sleep *s)
{
	if (s->inhibit_fd < 0)
		return;
	s->ops->release(s->ctx, s->inhibit_fd);
	s->inhibit_fd = -1;
}

void ir_sleep_enable(struct ir_sleep *s, bool preparing)
{
	s->enabled = true;
	if (preparing) {
		/* started (or reconnected) while the system is going down: no
		 * inhibitor now, logind is already past waiting for them */
		ir_log(IR_LOG_INFO, "sleep: the system is preparing for sleep, no sessions until resume");
		ir_sleep_prepare(s, true);
		return;
	}
	if (s->sleeping) {
		/* reconnected after the PrepareForSleep(false) we missed */
		ir_sleep_prepare(s, false);
		return;
	}
	take_inhibitor(s);
	if (s->inhibit_fd >= 0)
		ir_log(IR_LOG_INFO, "sleep: watching logind PrepareForSleep, delay inhibitor held");
	else
		ir_log(IR_LOG_INFO, "sleep: watching logind PrepareForSleep, no delay inhibitor");
}

void ir_sleep_disable(struct ir_sleep *s, const char *why)
{
	if (!s->enabled)
		return;
	drop_inhibitor(s);
	s->enabled = false;
	if (s->sleeping) {
		s->sleeping = false;
		ir_log(IR_LOG_WARN, "sleep: %s while sleeping; sessions allowed again (fail open)", why);
	} else {
		ir_log(IR_LOG_WARN, "sleep: %s; no sleep protection from now on", why);
	}
}

void ir_sleep_prepare(struct ir_sleep *s, bool start)
{
	int64_t t0 = ir_now_ms();

	if (start) {
		bool stopped;

		if (s->sleeping) {
			ir_log(IR_LOG_DEBUG, "sleep: PrepareForSleep(true) while already sleeping");
			return;
		}
		/* Refuse first, so nothing can start between the stop and the
		 * release of the inhibitor. */
		s->sleeping = true;
		s->refused_logged = false;
		stopped = s->ops->stop_session(s->ctx);
		if (stopped)
			ir_log(IR_LOG_INFO, "sleep: stopped session in %lld ms",
			       (long long)(ir_now_ms() - t0));
		else
			ir_log(IR_LOG_INFO, "sleep: no session active");
		if (s->inhibit_fd >= 0) {
			drop_inhibitor(s);
			ir_log(IR_LOG_INFO, "sleep: delay inhibitor released %lld ms after "
			       "PrepareForSleep, sessions refused until resume",
			       (long long)(ir_now_ms() - t0));
		} else {
			ir_log(IR_LOG_INFO, "sleep: sessions refused until resume");
		}
		return;
	}
	if (!s->sleeping) {
		ir_log(IR_LOG_DEBUG, "sleep: PrepareForSleep(false) while not sleeping");
		/* still make sure the inhibitor is held for the next sleep */
		take_inhibitor(s);
		return;
	}
	s->sleeping = false;
	take_inhibitor(s);
	ir_log(IR_LOG_INFO, "resume: sessions allowed again, delay inhibitor %s",
	       s->inhibit_fd >= 0 ? "re-taken" : "not held");
	s->ops->resumed(s->ctx);
}

bool ir_sleep_session_allowed(struct ir_sleep *s)
{
	if (!s->sleeping)
		return true;
	if (!s->refused_logged) {
		s->refused_logged = true;
		ir_log(IR_LOG_INFO, "sleep: a consumer wants frames, session refused until resume");
	}
	return false;
}
