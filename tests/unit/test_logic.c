// SPDX-License-Identifier: MIT
/*
 * test_logic.c - userspace unit tests for the pure logic in
 * include/phy_gen2_registers.h. No kernel, no GPU required.
 *
 * Build & run: make test   (or gcc directly, see below)
 */
#include <stdio.h>
#include <string.h>
#include <stdlib.h>

#include "phy_gen2_registers.h"

static int failures = 0;
static int checks = 0;

#define CHECK(cond, ...) do {						\
	checks++;							\
	if (!(cond)) {							\
		failures++;						\
		printf("FAIL [%s:%d]: ", __FILE__, __LINE__);		\
		printf(__VA_ARGS__);					\
		printf("\n");						\
	}								\
} while (0)

/* ------------------------------------------------------------------ */
/* Speed decoding                                                        */
/* ------------------------------------------------------------------ */
static void test_speed_names(void)
{
	CHECK(strcmp(phy_speed_name(0x0), "unknown") == 0, "speed 0");
	CHECK(strcmp(phy_speed_name(0x1), "2.5 GT/s (Gen1)") == 0, "speed 1");
	CHECK(strcmp(phy_speed_name(0x2), "5.0 GT/s (Gen2)") == 0, "speed 2");
	CHECK(strcmp(phy_speed_name(0x3), "8.0 GT/s (Gen3)") == 0, "speed 3");
	CHECK(strcmp(phy_speed_name(0x4), "16.0 GT/s (Gen4)") == 0, "speed 4");
	CHECK(strcmp(phy_speed_name(0x5), "32.0 GT/s (Gen5)") == 0, "speed 5");
	CHECK(strcmp(phy_speed_name(0x6), "unknown") == 0, "speed 6");
	CHECK(strcmp(phy_speed_name(0xF), "unknown") == 0, "speed 0xF");
}

static void test_width_names(void)
{
	CHECK(strcmp(phy_width_name(0), "x0 (down)") == 0, "width 0");
	CHECK(strcmp(phy_width_name(1), "x1") == 0, "width 1");
	CHECK(strcmp(phy_width_name(2), "x2") == 0, "width 2");
	CHECK(strcmp(phy_width_name(4), "x4") == 0, "width 4");
	CHECK(strcmp(phy_width_name(8), "x8") == 0, "width 8");
	CHECK(strcmp(phy_width_name(16), "x16") == 0, "width 16");
	CHECK(strcmp(phy_width_name(32), "x32") == 0, "width 32");
	CHECK(strcmp(phy_width_name(3), "unknown") == 0, "width 3 (invalid)");
	CHECK(strcmp(phy_width_name(0x3F), "unknown") == 0, "width 0x3F");
}

static void test_is_gen2(void)
{
	CHECK(phy_is_gen2(0x2) == 1, "gen2 true");
	CHECK(phy_is_gen2(0x1) == 0, "gen1 false");
	CHECK(phy_is_gen2(0x3) == 0, "gen3 false");
	CHECK(phy_is_gen2(0x0) == 0, "zero false");
}

/* ------------------------------------------------------------------ */
/* BDF parsing                                                           */
/* ------------------------------------------------------------------ */
static void test_bdf_valid(void)
{
	unsigned int d, b, v, f;

	CHECK(phy_parse_bdf("0000:01:00.0", &d, &b, &v, &f) == 0, "0000:01:00.0");
	CHECK(d == 0 && b == 1 && v == 0 && f == 0, "values 0000:01:00.0");

	CHECK(phy_parse_bdf("0000:ff:1f.7", &d, &b, &v, &f) == 0, "0000:ff:1f.7");
	CHECK(d == 0 && b == 0xff && v == 0x1f && f == 7, "values 0000:ff:1f.7");

	CHECK(phy_parse_bdf("ffff:80:ab.3", &d, &b, &v, &f) == 0, "ffff:80:ab.3");
	CHECK(d == 0xffff && b == 0x80 && v == 0xab && f == 3, "values ffff:80:ab.3");

	CHECK(phy_parse_bdf("0000:02:00.0", NULL, NULL, NULL, NULL) == 0,
	      "NULL out params");
}

static void test_bdf_invalid(void)
{
	unsigned int d, b, v, f;

	CHECK(phy_parse_bdf("", &d, &b, &v, &f) != 0, "empty");
	CHECK(phy_parse_bdf(NULL, &d, &b, &v, &f) != 0, "NULL");
	CHECK(phy_parse_bdf("0:01:00.0", &d, &b, &v, &f) != 0, "short domain");
	CHECK(phy_parse_bdf("00000:01:00.0", &d, &b, &v, &f) != 0, "long domain");
	CHECK(phy_parse_bdf("0000:1:00.0", &d, &b, &v, &f) != 0, "short bus");
	CHECK(phy_parse_bdf("0000:01:0.0", &d, &b, &v, &f) != 0, "short dev");
	CHECK(phy_parse_bdf("0000:01:00.00", &d, &b, &v, &f) != 0, "long fn");
	CHECK(phy_parse_bdf("0000:01:00.0x", &d, &b, &v, &f) != 0, "trailing garbage");
	CHECK(phy_parse_bdf("0000-01-00.0", &d, &b, &v, &f) != 0, "wrong separators");
	CHECK(phy_parse_bdf("0000:01:00,0", &d, &b, &v, &f) != 0, "comma instead of dot");
	CHECK(phy_parse_bdf("gggg:01:00.0", &d, &b, &v, &f) != 0, "non-hex domain");
	CHECK(phy_parse_bdf("0000:01:00.8", &d, &b, &v, &f) != 0, "fn > 7");
	CHECK(phy_parse_bdf("10000:01:00.0", &d, &b, &v, &f) != 0, "domain > 0xffff");
}

/* ------------------------------------------------------------------ */
/* Parameter validation                                                  */
/* ------------------------------------------------------------------ */
static void test_params(void)
{
	CHECK(phy_validate_params(3000, 6, 0) == 0, "defaults");
	CHECK(phy_validate_params(0, 1, 0) == 0, "min bounds");
	CHECK(phy_validate_params(60000, 20, 1) == 0, "max bounds");

	CHECK(phy_validate_params(-1, 6, 0) != 0, "negative delay");
	CHECK(phy_validate_params(60001, 6, 0) != 0, "delay too large");
	CHECK(phy_validate_params(3000, 0, 0) != 0, "zero attempts");
	CHECK(phy_validate_params(3000, 21, 0) != 0, "too many attempts");
	CHECK(phy_validate_params(3000, 6, -1) != 0, "dry_run -1");
	CHECK(phy_validate_params(3000, 6, 2) != 0, "dry_run 2");
}

/* ------------------------------------------------------------------ */
/* Sequence construction                                                 */
/* ------------------------------------------------------------------ */
static void test_compute_write(void)
{
	struct phy_reg_write full = { 0x100, 0xDEADBEEF, -1, 0 };
	struct phy_reg_write rmw = { 0x200, 0, 2, 0 };

	CHECK(phy_compute_write(&full, 0x12345678) == 0xDEADBEEF, "full write ignores orig");
	CHECK(phy_compute_write(&rmw, 0x12345671) == 0x12345672, "rmw nibble 2");
	CHECK(phy_compute_write(&rmw, 0x1234567F) == 0x12345672, "rmw overwrites nibble");
	CHECK(phy_compute_write(&rmw, 0x00000000) == 0x00000002, "rmw from zero");
	CHECK(phy_compute_write(&rmw, 0xFFFFFFFF) == 0xFFFFFFF2, "rmw from all-ones");
}

static void test_verify_write(void)
{
	/* exact match, no ignored bits */
	CHECK(phy_verify_write(0x12345678, 0x12345678, 0) == 1, "exact match");
	CHECK(phy_verify_write(0x12345678, 0x12345679, 0) == 0, "mismatch");

	/* read-only/strobe bits differ but are ignored */
	CHECK(phy_verify_write(0x00240036, 0x00140036, 0x00300000) == 1,
	      "PL_LINK_RATE bits 20-21 ignored");
	/* a different bit still fails */
	CHECK(phy_verify_write(0x00240036, 0x00140037, 0x00300000) == 0,
	      "non-ignored bit mismatch fails");
	/* ignore_mask of 0 means full verification */
	CHECK(phy_verify_write(0x00240036, 0x00140036, 0) == 0,
	      "no mask -> strict");
}

static void test_sequence_integrity(void)
{
	int i;

	CHECK(PHY_SEQ_COUNT == 10, "sequence has 10 entries");

	for (i = 0; i < PHY_SEQ_COUNT; i++) {
		CHECK(phy_gen2_sequence[i].offset < PHY_BAR0_MIN_LEN,
		      "entry %d offset within BAR0", i);
		CHECK(phy_seq_entry_reg(i) >= 0,
		      "entry %d maps to a snapshot register", i);
	}

	/* snapshot table: no duplicate offsets */
	for (i = 0; i < PHY_REG_COUNT; i++) {
		int j;

		CHECK(phy_regs_snapshot[i].offset < PHY_BAR0_MIN_LEN,
		      "snapshot %d offset within BAR0", i);
		for (j = i + 1; j < PHY_REG_COUNT; j++)
			CHECK(phy_regs_snapshot[i].offset !=
			      phy_regs_snapshot[j].offset,
			      "snapshot offsets unique (%d,%d)", i, j);
	}

	/* every snapshot register is written by the sequence */
	for (i = 0; i < PHY_REG_COUNT; i++) {
		int found = 0, k;

		for (k = 0; k < PHY_SEQ_COUNT; k++) {
			if (phy_gen2_sequence[k].offset ==
			    phy_regs_snapshot[i].offset) {
				found = 1;
				break;
			}
		}
		CHECK(found, "snapshot register %s is written by sequence",
		      phy_regs_snapshot[i].name);
	}

	/* RMW entries are exactly PHY_CAP and PHY_CTL2 with nibble 2 */
	CHECK(phy_gen2_sequence[6].rmw_nibble == 2 &&
	      phy_gen2_sequence[6].offset == PHY_CAP_REG, "PHY_CAP RMW");
	CHECK(phy_gen2_sequence[9].rmw_nibble == 2 &&
	      phy_gen2_sequence[9].offset == PHY_CTL2_REG, "PHY_CTL2 RMW");

	/* PL_LINK_RATE ignores bits 20-21 (strobe/status on tested chip) */
	CHECK(phy_gen2_sequence[3].offset == PHY_PL_LINK_RATE &&
	      phy_gen2_sequence[3].ignore_mask == 0x00300000u,
	      "PL_LINK_RATE ignore_mask");
	/* PHY_CAP_AUX2 only implements bits [1:0]; bits [31:2] are not
	 * writable and are excluded from read-back verification (hardware
	 * probe: writing 0x6 reads back 0x2, writing 0xFFFFFFFF reads 0x3) */
	CHECK(phy_gen2_sequence[8].offset == PHY_CAP_AUX2 &&
	      phy_gen2_sequence[8].ignore_mask == 0xFFFFFFFCu,
	      "PHY_CAP_AUX2 ignore_mask");
	/* all other entries verify fully */
	for (i = 0; i < PHY_SEQ_COUNT; i++) {
		if (i != 3 && i != 8)
			CHECK(phy_gen2_sequence[i].ignore_mask == 0,
			      "entry %d verifies fully", i);
	}
}

/* ------------------------------------------------------------------ */
/* Rollback logic (simulated)                                            */
/* ------------------------------------------------------------------ */
static void test_rollback_order(void)
{
	/* Rollback restores in reverse snapshot order. Verify that the
	 * reverse iteration covers every written register exactly once
	 * and that untouched registers are skipped. */
	u16 written = 0;
	int i, restored = 0, skipped = 0;

	/* simulate: only PHY_CAP (idx 5) and CYA_0 (idx 4) were written */
	written |= (1u << 5);
	written |= (1u << 4);

	for (i = PHY_REG_COUNT - 1; i >= 0; i--) {
		if (!(written & (1u << i))) {
			skipped++;
			continue;
		}
		restored++;
	}

	CHECK(restored == 2, "2 registers restored");
	CHECK(skipped == PHY_REG_COUNT - 2, "7 registers skipped");
}

/* ------------------------------------------------------------------ */
int main(void)
{
	printf("phy_gen2 pure-logic unit tests\n");
	printf("==============================\n");

	test_speed_names();
	test_width_names();
	test_is_gen2();
	test_bdf_valid();
	test_bdf_invalid();
	test_params();
	test_compute_write();
	test_verify_write();
	test_sequence_integrity();
	test_rollback_order();

	printf("-----------------------------\n");
	printf("%d checks, %d failures\n", checks, failures);
	return failures ? 1 : 0;
}
