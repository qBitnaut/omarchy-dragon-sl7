/* SPDX-License-Identifier: MIT */
/* logind over sd-bus (libsystemd); see ir_logind.h. Every call is
 * synchronous with a short timeout, and the only asynchronous input is the
 * PrepareForSleep signal, handled from the daemon's poll loop. */
#define _GNU_SOURCE
#include "ir_logind.h"
#include "ir_common.h"

#include <errno.h>
#include <fcntl.h>
#include <stdlib.h>
#include <string.h>
#include <systemd/sd-bus.h>
#include <time.h>
#include <unistd.h>

#define LOGIND_DEST "org.freedesktop.login1"
#define LOGIND_PATH "/org/freedesktop/login1"
#define LOGIND_IFACE "org.freedesktop.login1.Manager"
/* Method calls block the daemon's loop: keep them short. Inhibit is called at
 * start and right after resume, never on the way down. */
#define CALL_TIMEOUT_USEC (2 * 1000 * 1000ULL)

struct ir_logind {
	sd_bus *bus;
	sd_bus_slot *slot;
	void (*on_prepare)(void *ctx, bool start);
	void *ctx;
};

static int on_prepare_for_sleep(sd_bus_message *m, void *userdata, sd_bus_error *ret_error)
{
	struct ir_logind *l = userdata;
	int start, r;

	(void)ret_error;
	r = sd_bus_message_read(m, "b", &start);
	if (r < 0) {
		ir_log(IR_LOG_WARN, "sleep: bad PrepareForSleep signal: %s", strerror(-r));
		return 0;
	}
	l->on_prepare(l->ctx, start != 0);
	return 0;
}

struct ir_logind *ir_logind_open(void (*on_prepare)(void *ctx, bool start), void *ctx)
{
	struct ir_logind *l = calloc(1, sizeof(*l));
	int r;

	if (!l)
		return NULL;
	l->on_prepare = on_prepare;
	l->ctx = ctx;
	r = sd_bus_open_system(&l->bus);
	if (r < 0) {
		ir_log(IR_LOG_WARN, "sleep: cannot connect to the system bus: %s", strerror(-r));
		goto fail;
	}
	r = sd_bus_set_method_call_timeout(l->bus, CALL_TIMEOUT_USEC);
	if (r < 0)
		ir_log(IR_LOG_DEBUG, "sleep: cannot set the bus call timeout: %s", strerror(-r));
	r = sd_bus_match_signal(l->bus, &l->slot, LOGIND_DEST, LOGIND_PATH, LOGIND_IFACE,
				"PrepareForSleep", on_prepare_for_sleep, l);
	if (r < 0) {
		ir_log(IR_LOG_WARN, "sleep: cannot subscribe to logind PrepareForSleep: %s",
		       strerror(-r));
		goto fail;
	}
	return l;
fail:
	ir_logind_close(l);
	return NULL;
}

void ir_logind_close(struct ir_logind *l)
{
	if (!l)
		return;
	sd_bus_slot_unref(l->slot);
	sd_bus_flush_close_unref(l->bus);
	free(l);
}

int ir_logind_fd(struct ir_logind *l)
{
	return sd_bus_get_fd(l->bus);
}

short ir_logind_events(struct ir_logind *l)
{
	int e = sd_bus_get_events(l->bus);

	return e < 0 ? 0 : (short)e;
}

int ir_logind_timeout_ms(struct ir_logind *l)
{
	struct timespec ts;
	uint64_t until, now;

	if (sd_bus_get_timeout(l->bus, &until) < 0 || until == UINT64_MAX)
		return -1;
	clock_gettime(CLOCK_MONOTONIC, &ts);
	now = (uint64_t)ts.tv_sec * 1000000ULL + (uint64_t)ts.tv_nsec / 1000;
	if (until <= now)
		return 0;
	until = (until - now + 999) / 1000;
	return until > 60000 ? 60000 : (int)until;
}

int ir_logind_process(struct ir_logind *l)
{
	int r;

	do {
		r = sd_bus_process(l->bus, NULL);
	} while (r > 0);
	if (r < 0)
		return r;
	return sd_bus_is_open(l->bus) > 0 ? 0 : -ENOTCONN;
}

int ir_logind_preparing(struct ir_logind *l)
{
	sd_bus_error err = SD_BUS_ERROR_NULL;
	int v = 0, r;

	r = sd_bus_get_property_trivial(l->bus, LOGIND_DEST, LOGIND_PATH, LOGIND_IFACE,
					"PreparingForSleep", &err, 'b', &v);
	if (r < 0) {
		ir_log(IR_LOG_DEBUG, "sleep: PreparingForSleep: %s",
		       err.message ? err.message : strerror(-r));
		sd_bus_error_free(&err);
		return r;
	}
	return v != 0;
}

int ir_logind_inhibit(struct ir_logind *l)
{
	sd_bus_error err = SD_BUS_ERROR_NULL;
	sd_bus_message *reply = NULL;
	int fd, r;

	r = sd_bus_call_method(l->bus, LOGIND_DEST, LOGIND_PATH, LOGIND_IFACE, "Inhibit", &err,
			       &reply, "ssss", "sleep", "sl7-ir-bridge",
			       "stop the IR camera before sleep", "delay");
	if (r < 0) {
		if (err.message)
			ir_log(IR_LOG_DEBUG, "sleep: Inhibit: %s: %s", err.name, err.message);
		sd_bus_error_free(&err);
		return r;
	}
	r = sd_bus_message_read(reply, "h", &fd);
	if (r >= 0) {
		/* the message owns its fd: keep our own copy */
		r = fcntl(fd, F_DUPFD_CLOEXEC, 3);
		if (r < 0)
			r = -errno;
	}
	sd_bus_message_unref(reply);
	return r;
}
