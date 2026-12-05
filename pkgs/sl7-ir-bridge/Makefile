# SPDX-License-Identifier: MIT
CC ?= cc
CFLAGS ?= -O2 -g
CFLAGS += -std=gnu11 -Wall -Wextra -Wshadow -Wformat=2
PREFIX ?= /usr
# sd-bus (libsystemd, from systemd-libs) for logind's PrepareForSleep
LDLIBS += -lsystemd

OBJS = sl7-ir-bridge.o ir_common.o ir_camss.o ir_emitter.o ir_selftest.o ir_repack.o ir_trust.o \
	ir_sleep.o ir_logind.o

all: sl7-ir-bridge

sl7-ir-bridge: $(OBJS)
	$(CC) $(CFLAGS) $(LDFLAGS) -o $@ $(OBJS) $(LDLIBS)

%.o: %.c
	$(CC) $(CFLAGS) $(CPPFLAGS) -c -o $@ $<

test_repack: test_repack.c ir_repack.c ir_repack.h
	$(CC) $(CFLAGS) $(CPPFLAGS) $(LDFLAGS) -o $@ test_repack.c ir_repack.c

test_trust: test_trust.c ir_trust.c ir_trust.h
	$(CC) $(CFLAGS) $(CPPFLAGS) $(LDFLAGS) -o $@ test_trust.c ir_trust.c

# the state machine only, against a fake bus: no libsystemd, no D-Bus
test_sleep: test_sleep.c ir_sleep.c ir_sleep.h ir_common.c ir_common.h
	$(CC) $(CFLAGS) $(CPPFLAGS) $(LDFLAGS) -o $@ test_sleep.c ir_sleep.c ir_common.c

check: test_repack test_trust test_sleep
	sh ./test_unit.sh
	./test_repack
	./test_trust
	./test_sleep

install: sl7-ir-bridge
	install -Dm755 sl7-ir-bridge $(DESTDIR)$(PREFIX)/bin/sl7-ir-bridge

clean:
	rm -f sl7-ir-bridge test_repack test_trust test_sleep *.o

.PHONY: all check install clean
