/* SPDX-License-Identifier: MIT */
#ifndef IR_EMITTER_H
#define IR_EMITTER_H

#include "ir_camss.h"

/* IR emitter control. See ir_emitter.c.
 *
 * ir_emitter_configure() is called once at start with the value of IR_EMITTER
 * ("on" when unset). It returns 1 if the emitter is used, 0 if it stays off. */
int ir_emitter_configure(const char *setting);
/* Called after the links and formats are set, before anything is armed or
 * streamed. Requires the sensor's bound driver to be the safety-revised vd55g
 * (omarchy-sl7-camera-dkms), except on the linux-sl7 kernel, where it passes
 * without a check (the kernel's own driver holds the timing). Returns 0 to go
 * ahead, a negative errno to refuse the session, with the reason in <why>
 * (also logged). */
int ir_emitter_gate(const struct ir_camss *c, char *why, size_t why_len);
/* Called after the gate, immediately before STREAMON. With the emitter on it
 * sets Windows' sensor settings and led_mode=flash; with it off it makes sure
 * led_mode is none. Returns 0 when the session may stream: lit within
 * Windows' timing, or unlit with led_mode confirmed none (or no led_mode
 * control on this kernel). Returns a negative errno, after logging, when that
 * cannot be said (sensor node will not open, led_mode=none not confirmed): the
 * caller must not stream. */
int ir_emitter_pre_stream(struct ir_camss *c);
/* Called BEFORE STREAMOFF (the emitter goes dark first), and on every error
 * path after pre_stream ran. Sets led_mode back to none. */
void ir_emitter_post_stream(struct ir_camss *c);

#endif
