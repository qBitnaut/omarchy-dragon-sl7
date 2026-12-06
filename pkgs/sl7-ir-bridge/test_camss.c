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

int main(void)
{
	test_irq_parsing();
	test_candidates();
	test_retry_policy();
	if (fails) {
		fprintf(stderr, "test_camss: %d check(s) failed\n", fails);
		return 1;
	}
	printf("test_camss: all checks passed\n");
	return 0;
}
