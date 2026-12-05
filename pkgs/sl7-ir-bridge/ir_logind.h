/* SPDX-License-Identifier: MIT */
#ifndef IR_LOGIND_H
#define IR_LOGIND_H

#include <stdbool.h>

/* The real bus layer behind ir_sleep.h: sd-bus on the system bus
 * (/run/dbus/system_bus_socket), logind's PrepareForSleep signal, its
 * PreparingForSleep property and its Inhibit method. */

struct ir_logind;

/* Connect and subscribe to PrepareForSleep; <on_prepare> is called from
 * ir_logind_process(). NULL on failure, with the reason logged. */
struct ir_logind *ir_logind_open(void (*on_prepare)(void *ctx, bool start), void *ctx);
void ir_logind_close(struct ir_logind *l);

/* For poll(): the bus fd, the events to wait for, and the timeout in ms
 * (-1: none). */
int ir_logind_fd(struct ir_logind *l);
short ir_logind_events(struct ir_logind *l);
int ir_logind_timeout_ms(struct ir_logind *l);

/* Handle everything queued on the bus. 0, or -errno when the connection is
 * gone. */
int ir_logind_process(struct ir_logind *l);

/* logind's PreparingForSleep property: 1, 0, or -errno. */
int ir_logind_preparing(struct ir_logind *l);

/* Take a "sleep" delay inhibitor (who "sl7-ir-bridge"). The fd that holds
 * it (O_CLOEXEC; close it to release), or -errno. */
int ir_logind_inhibit(struct ir_logind *l);

#endif
