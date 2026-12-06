/* SPDX-License-Identifier: MIT */
#ifndef IR_CAMSS_H
#define IR_CAMSS_H

#include <stddef.h>
#include <stdint.h>

#define IR_NBUF 4
#define IR_MAX_HOPS 8
#define IR_ROUTE_NAME 32
/* No-frame sessions in a row before a route is set aside, and for how long. */
#define IR_ROUTE_BAD_AFTER 3
#define IR_ROUTE_BAD_HOLD_MS (5 * 60 * 1000)
/* A no-frame session whose CSID raised at most this many interrupts got no
 * data from the sensor (the CSID interrupts once per frame). */
#define IR_CSID_SILENT_MAX 4

/* First-frame timeouts. A session that has no frame this long after STREAMON
 * is stopped. IR_FIRST_FRAME_MS is the default. On linux-omarchy's vd55g0 a
 * cold start intermittently delivers nothing (CSID ~0 interrupts) while a
 * good start has its first frame 3-5 ms after STREAMON, so there the first
 * IR_QUICK_ATTEMPTS sessions of a consumer start wait IR_FIRST_FRAME_QUICK_MS
 * only and are restarted IR_QUICK_SETTLE_MS after STREAMOFF, as long as the
 * attempt ends within IR_QUICK_BUDGET_MS of the consumer start (howdy-next
 * gives up after 4 s). */
#define IR_FIRST_FRAME_MS 2000
#define IR_FIRST_FRAME_QUICK_MS 300
#define IR_QUICK_SETTLE_MS 150
#define IR_QUICK_ATTEMPTS 4
#define IR_QUICK_BUDGET_MS 2500

/* One candidate IR route: the CSID and the VFE RDI entity the path may use. */
struct ir_route {
	char csid[IR_ROUTE_NAME];
	char rdi[IR_ROUTE_NAME];
};

struct ir_hop {
	uint32_t src_ent, src_pad, sink_ent, sink_pad;
	uint32_t flags;
	int we_enabled; /* we turned this link on, so we turn it off again */
};

/* One IR capture path through the qcom-camss media graph:
 * vd55g sensor -> msm_csiphy0 -> msm_csidN -> msm_vfeM_rdi0 -> video node,
 * by default csid1 / vfe1 (libcamera's RGB route is csid0 / vfe0; csid2+ and
 * vfe2+ are lite blocks that deliver no frames). Nothing
 * outside this path is touched (no media-ctl -r equivalent). */
struct ir_camss {
	int media_fd;
	int video_fd;
	char media_path[128];
	char video_path[128];
	char sensor_node[128]; /* the sensor subdev, for the emitter hook */
	char csid_name[32];    /* the route in use, for the log */
	char rdi_name[32];
	char phy_name[32];     /* the sensor's CSIPHY, for the no-frame diagnosis */
	long long irq_start[3]; /* CSIPHY, CSID, VFE interrupt counts at STREAMON */
	unsigned width, height, stride, sizeimage;
	struct ir_hop hops[IR_MAX_HOPS];
	unsigned nhops;
	void *map[IR_NBUF];
	size_t maplen[IR_NBUF];
	unsigned nbuf;
	int streaming;
};

void ir_camss_init(struct ir_camss *c);
/* Set the preferred CSID and VFE RDI entity (IR_CSID, IR_VFE_RDI): a full
 * entity name, or just the number. NULL or empty keeps the default
 * (msm_csid1, msm_vfe1_rdi0). If the route is taken by another camera, the
 * next free CSID N / VFE N pair is used. */
void ir_camss_configure(const char *csid, const char *rdi);
/* A session on route csid / rdi set up but delivered no frames. Returns 0
 * when the route gets another try (fewer than IR_ROUTE_BAD_AFTER no-frame
 * sessions in a row), 1 when it has just been set aside: then it is not
 * picked for IR_ROUTE_BAD_HOLD_MS unless no other candidate is left, and a
 * WARN names it. */
int ir_camss_route_failed(const char *csid, const char *rdi, int64_t now);
/* The route delivered a frame: clear its no-frame count and any bad mark,
 * and remember it for ir_camss_route_proven(). */
void ir_camss_route_ok(const char *csid, const char *rdi);
/* Has the route delivered a frame at any time in this daemon run? */
int ir_camss_route_proven(const char *csid, const char *rdi);
/* A no-frame session on route csid / rdi whose CSID raised csid_irqs
 * interrupts (-1: unknown): 1 when it is not to be counted against the route
 * (ir_camss_route_failed()), because the sensor sent nothing (0 to
 * IR_CSID_SILENT_MAX interrupts) on a route that has delivered frames in this
 * run, so another route would not help. Else 0. */
int ir_camss_sensor_silent(const char *csid, const char *rdi, long long csid_irqs);
/* The first-frame timeout for a session that starts since_want_ms after the
 * consumer started, after quick_done quick attempts of this consumer start
 * gave no frame. quick_sensor: the sensor is bound to vd55g0. Returns
 * IR_FIRST_FRAME_QUICK_MS or IR_FIRST_FRAME_MS. */
int ir_first_frame_timeout(int quick_sensor, unsigned quick_done, long long since_want_ms);
/* Is the route set aside at time now? */
int ir_camss_route_bad(const char *csid, const char *rdi, int64_t now);
/* Candidate routes from the CAMSS entity names: the configured route first,
 * then the CSID N -> VFE N pairs (the only pairs that can deliver frames on
 * this CAMSS, see ir_camss.c), best block first. Routes set aside at time now
 * are left out unless that would leave none. Returns the number written. */
unsigned ir_camss_route_candidates(const char *const *names, unsigned nnames, int64_t now,
				   struct ir_route *out, unsigned max);
/* After a no-frame session, before ir_camss_close(): log at prio what tells
 * the causes apart: the CSIPHY / CSID / VFE interrupt counts during the
 * session, the enabled links around the IR path, and who holds its nodes. */
void ir_camss_diagnose(const struct ir_camss *c, int prio);
/* The CSID's interrupts since STREAMON (before ir_camss_close()), -1 when
 * unknown. */
long long ir_camss_csid_irqs(const struct ir_camss *c);
/* Interrupt bookkeeping (pure, for the unit tests): does an IRQ "actions"
 * list (comma separated, as in /sys/kernel/irq/N/actions) name the CAMSS
 * block <name> (an action "<device>_<name>")? And the sum of a per_cpu_count
 * list, -1 when it does not parse. */
int ir_irq_action_match(const char *actions, const char *name);
long long ir_irq_sum(const char *per_cpu_count);
/* Find the CAMSS media device, enable the IR links, set Y8_1X8 w x h on every
 * pad of the path, set GREY on the video node and map the buffers.
 * 0 or -errno (a message is logged). */
int ir_camss_open(struct ir_camss *c, unsigned w, unsigned h);
/* At daemon start and before every session: disable the IR path links left
 * enabled (by a killed bridge, an earlier session, or another tool): links
 * whose source is the IR sensor's CSIPHY, the CSID -> VFE links of a CSID that
 * CSIPHY feeds, and those of the configured CSID while nothing else feeds its
 * sink (a dead leftover that would make the route look taken). Links that are
 * in use stay; the RGB camera's links are never touched. Returns the number
 * released, or -errno. */
int ir_camss_release_stale(void);
/* After a link enable kept failing with EBUSY: list the processes that hold
 * the IR path's device nodes open (the video node, the sensor and the CSID/VFE
 * subdevs) or the CAMSS media device, found by scanning /proc/<pid>/fd. One
 * line per holder is appended to out (NUL terminated, truncated to len). Needs
 * CAP_SYS_PTRACE and CAP_DAC_READ_SEARCH to see other users' processes; the
 * ones it could not inspect are counted in the last line. Returns the number
 * of holders, or -errno when the IR path could not be resolved. */
int ir_camss_find_holders(char *out, size_t len);
/* List the other processes that hold the device node `node` open (found by
 * scanning /proc/<pid>/fd; this process is skipped). One line per holder is
 * appended to out (NUL terminated, truncated to len): pid, comm, uid and the
 * access mode of the descriptor. Needs CAP_SYS_PTRACE and CAP_DAC_READ_SEARCH
 * to see other users' processes. Returns the number of holders, or -errno. */
int ir_find_node_holders(const char *node, char *out, size_t len);
/* Queue all buffers and VIDIOC_STREAMON. This is what powers the sensor. */
int ir_camss_start(struct ir_camss *c);
/* Dequeue one frame: -EAGAIN when none is ready. The frame stays owned by the
 * caller until ir_camss_queue(). */
int ir_camss_dequeue(struct ir_camss *c, unsigned *index, const uint8_t **data,
		     size_t *bytesused, int *error);
int ir_camss_queue(struct ir_camss *c, unsigned index);
/* VIDIOC_STREAMOFF (the sensor powers down). Safe to call twice. */
void ir_camss_stop(struct ir_camss *c);
/* Unmap, disable the links we enabled, close all descriptors. */
void ir_camss_close(struct ir_camss *c);

#endif
