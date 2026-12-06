/* SPDX-License-Identifier: MIT */
/* Unit tests for the CAMSS route policy and the interrupt parsing in
 * ir_camss.c: candidate routes, the no-frame retry before a route is set
 * aside, and /sys/kernel/irq parsing. No media device, no camera.
 * Run with: make check */
#define _GNU_SOURCE
#include "ir_camss.h"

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

/* The SL7 (x1e80100) CAMSS graph names that matter for routing. */
static const char *const graph[] = {
	"msm_csiphy0", "msm_csiphy4", "msm_csid0", "msm_csid1", "msm_csid2", "msm_csid3",
	"msm_vfe0_rdi0", "msm_vfe0_rdi1", "msm_vfe1_rdi0", "msm_vfe1_rdi1", "msm_vfe2_rdi0",
	"msm_vfe3_rdi0", "msm_vfe0_video0", "vd55g0 12-0010", "ov02c10 15-0036",
};
#define NGRAPH (sizeof(graph) / sizeof(graph[0]))

static int is(const struct ir_route *r, const char *csid, const char *rdi)
{
	return !strcmp(r->csid, csid) && !strcmp(r->rdi, rdi);
}

static void test_irq_parsing(void)
{
	CHECK(ir_irq_action_match("acb7000.isp_msm_csid1\n", "msm_csid1"));
	CHECK(!ir_irq_action_match("acb7000.isp_msm_csid10\n", "msm_csid1"));
	CHECK(!ir_irq_action_match("acb7000.isp_msm_csid1\n", "msm_csid10"));
	CHECK(!ir_irq_action_match("acb7000.ispmsm_csid1\n", "msm_csid1"));
	CHECK(ir_irq_action_match("other,acb7000.isp_msm_vfe1\n", "msm_vfe1"));
	CHECK(ir_irq_action_match("msm_csiphy0", "msm_csiphy0"));
	CHECK(!ir_irq_action_match("", "msm_csid1"));
	CHECK(!ir_irq_action_match("x_msm_csid1", ""));

	CHECK(ir_irq_sum("0,4,0,0,0,0,0,0,0,0,0,0\n") == 4);
	CHECK(ir_irq_sum("7") == 7);
	CHECK(ir_irq_sum("1,2,x\n") == -1);
	CHECK(ir_irq_sum("") == -1);
	CHECK(ir_irq_sum(NULL) == -1);
}

static void test_candidates(void)
{
	struct ir_route r[32];
	unsigned n, i;

	ir_camss_configure(NULL, NULL);
	n = ir_camss_route_candidates(graph, NGRAPH, 0, r, 32);
	/* the configured route, the other full pair, then the lite pairs */
	CHECK(n == 4);
	CHECK(n > 0 && is(&r[0], "msm_csid1", "msm_vfe1_rdi0"));
	CHECK(n > 1 && is(&r[1], "msm_csid0", "msm_vfe0_rdi0"));
	CHECK(n > 2 && is(&r[2], "msm_csid3", "msm_vfe3_rdi0"));
	CHECK(n > 3 && is(&r[3], "msm_csid2", "msm_vfe2_rdi0"));
	/* never a crossed pair: CSID N passes buf-done to VFE N only */
	for (i = 0; i < n; i++)
		CHECK(r[i].csid[8] == r[i].rdi[7]);

	/* an explicit crossed setting is honoured, first; the rest stay paired */
	ir_camss_configure("1", "3");
	n = ir_camss_route_candidates(graph, NGRAPH, 0, r, 32);
	CHECK(n == 5);
	CHECK(n > 0 && is(&r[0], "msm_csid1", "msm_vfe3_rdi0"));
	CHECK(n > 1 && is(&r[1], "msm_csid1", "msm_vfe1_rdi0"));
	ir_camss_configure("msm_csid1", "msm_vfe1_rdi0");
}

static void test_retry_policy(void)
{
	struct ir_route r[32];
	const int64_t t0 = 1000000;
	unsigned n, i;

	/* one empty session is not enough to give up on a route */
	CHECK(ir_camss_route_failed("msm_csid1", "msm_vfe1_rdi0", t0) == 0);
	CHECK(!ir_camss_route_bad("msm_csid1", "msm_vfe1_rdi0", t0));
	n = ir_camss_route_candidates(graph, NGRAPH, t0, r, 32);
	CHECK(n > 0 && is(&r[0], "msm_csid1", "msm_vfe1_rdi0"));

	/* a frame clears the count: two more empty sessions still retry */
	ir_camss_route_ok("msm_csid1", "msm_vfe1_rdi0");
	CHECK(ir_camss_route_failed("msm_csid1", "msm_vfe1_rdi0", t0) == 0);
	CHECK(ir_camss_route_failed("msm_csid1", "msm_vfe1_rdi0", t0) == 0);
	/* the IR_ROUTE_BAD_AFTER-th in a row sets it aside */
	CHECK(IR_ROUTE_BAD_AFTER == 3);
	CHECK(ir_camss_route_failed("msm_csid1", "msm_vfe1_rdi0", t0) == 1);
	CHECK(ir_camss_route_bad("msm_csid1", "msm_vfe1_rdi0", t0));
	n = ir_camss_route_candidates(graph, NGRAPH, t0, r, 32);
	CHECK(n == 3);
	CHECK(n > 0 && is(&r[0], "msm_csid0", "msm_vfe0_rdi0"));
	for (i = 0; i < n; i++)
		CHECK(!is(&r[i], "msm_csid1", "msm_vfe1_rdi0"));

	/* not for the life of the daemon: back after the hold */
	CHECK(ir_camss_route_bad("msm_csid1", "msm_vfe1_rdi0", t0 + IR_ROUTE_BAD_HOLD_MS - 1));
	CHECK(!ir_camss_route_bad("msm_csid1", "msm_vfe1_rdi0", t0 + IR_ROUTE_BAD_HOLD_MS));
	n = ir_camss_route_candidates(graph, NGRAPH, t0 + IR_ROUTE_BAD_HOLD_MS, r, 32);
	CHECK(n > 0 && is(&r[0], "msm_csid1", "msm_vfe1_rdi0"));
	/* tried again after the hold: a fresh count, one failure only retries */
	CHECK(ir_camss_route_failed("msm_csid1", "msm_vfe1_rdi0", t0 + IR_ROUTE_BAD_HOLD_MS) == 0);
	ir_camss_route_ok("msm_csid1", "msm_vfe1_rdi0");
	CHECK(!ir_camss_route_bad("msm_csid1", "msm_vfe1_rdi0", t0));

	/* every candidate set aside: all of them come back, configured first */
	for (i = 0; i < IR_ROUTE_BAD_AFTER; i++) {
		ir_camss_route_failed("msm_csid1", "msm_vfe1_rdi0", t0);
		ir_camss_route_failed("msm_csid0", "msm_vfe0_rdi0", t0);
		ir_camss_route_failed("msm_csid2", "msm_vfe2_rdi0", t0);
		ir_camss_route_failed("msm_csid3", "msm_vfe3_rdi0", t0);
	}
	n = ir_camss_route_candidates(graph, NGRAPH, t0, r, 32);
	CHECK(n == 4);
	CHECK(n > 0 && is(&r[0], "msm_csid1", "msm_vfe1_rdi0"));

	/* bad input is ignored */
	CHECK(ir_camss_route_failed("", "msm_vfe1_rdi0", t0) == 0);
	CHECK(ir_camss_route_failed(NULL, NULL, t0) == 0);
	ir_camss_route_ok(NULL, NULL);
}

/* A silent sensor on a route that delivered frames before is not the route's
 * fault: it is not counted. On a route never seen working it still is. */
static void test_sensor_silent(void)
{
	const char *cs = "msm_csid7", *rd = "msm_vfe7_rdi0";

	/* never delivered: counted, whatever the interrupts */
	CHECK(!ir_camss_route_proven(cs, rd));
	CHECK(!ir_camss_sensor_silent(cs, rd, 0));
	CHECK(!ir_camss_sensor_silent(cs, rd, -1));
	/* a no-frame count alone does not prove it */
	CHECK(ir_camss_route_failed(cs, rd, 0) == 0);
	CHECK(!ir_camss_route_proven(cs, rd));
	CHECK(!ir_camss_sensor_silent(cs, rd, 0));

	ir_camss_route_ok(cs, rd);
	CHECK(ir_camss_route_proven(cs, rd));
	CHECK(IR_CSID_SILENT_MAX == 4);
	CHECK(ir_camss_sensor_silent(cs, rd, 0));
	CHECK(ir_camss_sensor_silent(cs, rd, IR_CSID_SILENT_MAX));
	/* the CSID counting means data arrived: the CSID/VFE side, counted */
	CHECK(!ir_camss_sensor_silent(cs, rd, IR_CSID_SILENT_MAX + 1));
	CHECK(!ir_camss_sensor_silent(cs, rd, 70));
	/* unknown interrupts: counted, as before */
	CHECK(!ir_camss_sensor_silent(cs, rd, -1));
	/* proven survives a later failure and a set-aside: it is per run */
	CHECK(ir_camss_route_failed(cs, rd, 0) == 0);
	CHECK(ir_camss_route_proven(cs, rd));
	/* another route is not proven by this one */
	CHECK(!ir_camss_route_proven("msm_csid8", "msm_vfe8_rdi0"));
	CHECK(!ir_camss_sensor_silent("msm_csid8", "msm_vfe8_rdi0", 0));
	CHECK(!ir_camss_route_proven(NULL, NULL));
	CHECK(!ir_camss_sensor_silent(NULL, rd, 0));
}

/* Quick first-frame restarts: vd55g0 only, at most IR_QUICK_ATTEMPTS per
 * consumer start, all ending within IR_QUICK_BUDGET_MS, well under
 * howdy-next's 4 s. */
static void test_first_frame_timeout(void)
{
	unsigned i, quick = 0;
	long long t = 0, lit = 0, end = 0;

	/* other drivers (linux-sl7's and the DKMS vd55g): the 2 s as before */
	CHECK(ir_first_frame_timeout(0, 0, 0) == IR_FIRST_FRAME_MS);
	CHECK(IR_FIRST_FRAME_MS == 2000);
	/* vd55g0: quick, with a wide margin over the 3-5 ms good first frame */
	CHECK(ir_first_frame_timeout(1, 0, 0) == IR_FIRST_FRAME_QUICK_MS);
	CHECK(IR_FIRST_FRAME_QUICK_MS >= 50 * 5);
	CHECK(ir_first_frame_timeout(1, IR_QUICK_ATTEMPTS - 1, 0) == IR_FIRST_FRAME_QUICK_MS);
	CHECK(ir_first_frame_timeout(1, IR_QUICK_ATTEMPTS, 0) == IR_FIRST_FRAME_MS);
	CHECK(ir_first_frame_timeout(1, 100, 0) == IR_FIRST_FRAME_MS);
	/* past the budget: the slow path */
	CHECK(ir_first_frame_timeout(1, 0, IR_QUICK_BUDGET_MS - IR_FIRST_FRAME_QUICK_MS) ==
	      IR_FIRST_FRAME_QUICK_MS);
	CHECK(ir_first_frame_timeout(1, 0, IR_QUICK_BUDGET_MS - IR_FIRST_FRAME_QUICK_MS + 1) ==
	      IR_FIRST_FRAME_MS);
	CHECK(ir_first_frame_timeout(1, 0, -5) == IR_FIRST_FRAME_QUICK_MS);

	/* a consumer start where every quick attempt fails, with a 200 ms
	 * session setup: the quick attempts end within the budget, and their
	 * total lit time stays below the one 2 s no-frame session of before */
	for (i = 0; i < 10; i++) {
		int ms;

		t += 200; /* setup to STREAMON, where the timeout is chosen */
		ms = ir_first_frame_timeout(1, quick, t);
		if (ms != IR_FIRST_FRAME_QUICK_MS)
			break;
		t += ms;
		end = t;
		lit += ms;
		quick++;
		t += IR_QUICK_SETTLE_MS;
	}
	CHECK(quick == IR_QUICK_ATTEMPTS);
	CHECK(end <= IR_QUICK_BUDGET_MS);
	CHECK(IR_QUICK_BUDGET_MS < 4000 - 1000);
	CHECK(lit < IR_FIRST_FRAME_MS);
	CHECK(IR_QUICK_SETTLE_MS >= 100 && IR_QUICK_SETTLE_MS < IR_FIRST_FRAME_QUICK_MS);
}

int main(void)
{
	test_irq_parsing();
	test_candidates();
	test_retry_policy();
	test_sensor_silent();
	test_first_frame_timeout();
	if (fails) {
		fprintf(stderr, "test_camss: %d check(s) failed\n", fails);
		return 1;
	}
	printf("test_camss: all checks passed\n");
	return 0;
}
