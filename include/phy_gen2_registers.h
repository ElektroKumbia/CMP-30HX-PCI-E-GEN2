/* SPDX-License-Identifier: MIT */
/*
 * phy_gen2_registers.h - PHY register definitions and pure logic for
 * the CMP 30HX (TU116) Gen2 injector.
 *
 * This header contains ONLY pure data and pure functions (no kernel
 * dependencies beyond basic types), so it can be compiled and unit-tested
 * from userspace (see tests/unit/test_logic.c).
 *
 * The kernel module (phy_gen2_injector.c) includes this header for the
 * register map and the injection sequence definition.
 */

#ifndef PHY_GEN2_REGISTERS_H
#define PHY_GEN2_REGISTERS_H

#ifdef __KERNEL__
#include <linux/types.h>
#else
#include <stdint.h>
typedef uint32_t u32;
typedef uint16_t u16;
typedef uint8_t u8;
#endif

/* ------------------------------------------------------------------ */
/* Device identification                                               */
/* ------------------------------------------------------------------ */

#define NVIDIA_VID		0x10de
#define CMP30HX_DID		0x2189

/* ------------------------------------------------------------------ */
/* PHY register offsets (BAR0)                                         */
/* ------------------------------------------------------------------ */

#define PHY_BOOT_0		0x00000000u
#define PHY_PRIV_MISC_1		0x0008841Cu
#define PHY_XVE_OVR		0x0008872Cu
#define PHY_LINK_CONFIG_0	0x0008C040u
#define PHY_PL_LINK_RATE	0x0008C1C0u
#define PHY_CYA_0		0x0008C2C0u
#define PHY_CAP_REG		0x00088084u
#define PHY_CAP_AUX		0x000880A4u
#define PHY_CTL2_REG		0x000880A8u
#define PHY_CAP_AUX2		0x000880F0u
#define PHY_LANE0		0x0008C4B0u

/* Highest BAR0 offset accessed by the injector + 4 bytes.
 * BAR0 must be at least this long before any access. */
#define PHY_BAR0_MIN_LEN	0x0008C4B4u

/* ------------------------------------------------------------------ */
/* PCIe config space offsets (relative to PCIe capability)             */
/* ------------------------------------------------------------------ */

#define PCIE_LNKCTL		0x10
#define PCIE_LNKSTA		0x12
#define PCIE_LNKCAP		0x0C

#define RETRAIN_BIT		0x0020u	/* LnkCtl bit 5 */
#define GEN2_SPEED		0x02	/* LnkSta speed field: 2 = 5.0 GT/s */

/* ------------------------------------------------------------------ */
/* Parameter limits (documented defaults)                              */
/* ------------------------------------------------------------------ */

#define PHY_INIT_DELAY_MIN	0
#define PHY_INIT_DELAY_MAX	60000	/* ms */
#define PHY_ATTEMPTS_MIN	1
#define PHY_ATTEMPTS_MAX	20

#define PHY_DEFAULT_INIT_DELAY_MS	3000
#define PHY_DEFAULT_MAX_ATTEMPTS	6

/* ------------------------------------------------------------------ */
/* Snapshot register table (order = injection order)                   */
/* ------------------------------------------------------------------ */

enum phy_reg_idx {
	PHY_REG_PRIV_MISC_1 = 0,
	PHY_REG_XVE_OVR,
	PHY_REG_LINK_CONFIG_0,
	PHY_REG_PL_LINK_RATE,
	PHY_REG_CYA_0,
	PHY_REG_PHY_CAP,
	PHY_REG_PHY_CAP_AUX,
	PHY_REG_PHY_CAP_AUX2,
	PHY_REG_PHY_CTL2,
	PHY_REG_COUNT
};

struct phy_reg_desc {
	u32 offset;
	const char *name;
};

/* Registers modified by the injection sequence, in first-write order.
 * Rollback restores them in REVERSE order. */
static const struct phy_reg_desc phy_regs_snapshot[] = {
	{ PHY_PRIV_MISC_1,	"PRIV_MISC_1" },
	{ PHY_XVE_OVR,		"XVE_OVR" },
	{ PHY_LINK_CONFIG_0,	"LINK_CONFIG_0" },
	{ PHY_PL_LINK_RATE,	"PL_LINK_RATE" },
	{ PHY_CYA_0,		"CYA_0" },
	{ PHY_CAP_REG,		"PHY_CAP" },
	{ PHY_CAP_AUX,		"PHY_CAP_AUX" },
	{ PHY_CAP_AUX2,		"PHY_CAP_AUX2" },
	{ PHY_CTL2_REG,		"PHY_CTL2" },
};

/* ------------------------------------------------------------------ */
/* Injection sequence                                                   */
/* ------------------------------------------------------------------ */

struct phy_reg_write {
	u32 offset;	/* BAR0 offset */
	u32 value;	/* value for full write (ignored when rmw_nibble >= 0) */
	int rmw_nibble;	/* < 0: full write; >= 0: read-modify-write,
			     * low nibble set to this value */
	u32 ignore_mask;	/* bits excluded from write verification
			     * (read-only/reserved bits on the tested chip) */
};

/* Exact Gen2 injection sequence (order matters, from the validated
 * mmio_injector.c reference implementation). */
/* ignore_mask: bits excluded from read-back verification because they do
 * not read back as written on the tested TU116 stepping (BOOT_0=0x168000a1).
 * The full value is still written; only the read-back check is relaxed.
 *
 * - PL_LINK_RATE bits [21:20] (0x00300000): writing 0x00240036 reads back
 *   as 0x00140036 (bit 21 clears, bit 20 sets - consistent with a
 *   strobe/status pair).
 *
 * - PHY_CAP_AUX2 bits [31:2] (0xFFFFFFFC): hardware probe on the tested
 *   stepping showed this register only implements bits [1:0]. Writing
 *   0x00000006 sets bit 1 (the effective Gen2-enable bit) but reads back
 *   as 0x00000002 because bits [31:2] are not writable. Writing
 *   0xFFFFFFFF reads back as 0x00000003, confirming only bits [1:0] exist.
 *   The write IS effective; only the read-back of the non-existent bits
 *   differs. Excluding them prevents a false abort.
 *
 * The PCIe retrain step is the ultimate check that the link actually
 * reached Gen2 - not the register read-back. */
static const struct phy_reg_write phy_gen2_sequence[] = {
	{ PHY_PRIV_MISC_1,	0xE0B42D00u, -1, 0u },
	{ PHY_XVE_OVR,		0x00000006u, -1, 0u },
	{ PHY_LINK_CONFIG_0,	0x80085800u, -1, 0u },
	{ PHY_PL_LINK_RATE,	0x00240036u, -1, 0x00300000u },
	{ PHY_CYA_0,		0x068731B3u, -1, 0u },
	{ PHY_XVE_OVR,		0x00000006u, -1, 0u },
	{ PHY_CAP_REG,		0u,		 2, 0u },	/* RMW nibble -> 2 */
	{ PHY_CAP_AUX,		0x00000006u, -1, 0u },
	{ PHY_CAP_AUX2,		0x00000006u, -1, 0xFFFFFFFCu }, /* only bits[1:0] writable */
	{ PHY_CTL2_REG,		0u,		 2, 0u },	/* RMW nibble -> 2 */
};

#define PHY_SEQ_COUNT \
	((int)(sizeof(phy_gen2_sequence) / sizeof(phy_gen2_sequence[0])))

/* Map a sequence entry index to its snapshot register index (-1 if the
 * entry writes a register not in the snapshot table; must not happen). */
static inline int phy_seq_entry_reg(int entry)
{
	int i;

	for (i = 0; i < PHY_REG_COUNT; i++) {
		if (phy_regs_snapshot[i].offset == phy_gen2_sequence[entry].offset)
			return i;
	}
	return -1;
}

/* ------------------------------------------------------------------ */
/* Pure helpers (no hardware access)                                   */
/* ------------------------------------------------------------------ */

/* Compute the value to write for a sequence entry given the register's
 * current (original) value. */
static inline u32 phy_compute_write(const struct phy_reg_write *e, u32 orig)
{
	if (e->rmw_nibble < 0)
		return e->value;
	return (orig & ~0xFu) | (e->rmw_nibble & 0xFu);
}

/* Check whether a read-back value matches the expected write, ignoring
 * the bits listed in ignore_mask (read-only/reserved bits). */
static inline int phy_verify_write(u32 expected, u32 readback, u32 ignore_mask)
{
	return (readback & ~ignore_mask) == (expected & ~ignore_mask);
}

/* Decode a PCIe link speed field (LnkSta bits 3:0). */
static inline const char *phy_speed_name(u8 speed)
{
	switch (speed) {
	case 0x1: return "2.5 GT/s (Gen1)";
	case 0x2: return "5.0 GT/s (Gen2)";
	case 0x3: return "8.0 GT/s (Gen3)";
	case 0x4: return "16.0 GT/s (Gen4)";
	case 0x5: return "32.0 GT/s (Gen5)";
	default:  return "unknown";
	}
}

/* Decode a PCIe link width field (LnkSta bits 13:4). */
static inline const char *phy_width_name(u8 width)
{
	switch (width) {
	case 0:  return "x0 (down)";
	case 1:  return "x1";
	case 2:  return "x2";
	case 4:  return "x4";
	case 8:  return "x8";
	case 12: return "x12";
	case 16: return "x16";
	case 32: return "x32";
	default: return "unknown";
	}
}

static inline int phy_is_gen2(u8 speed)
{
	return speed == GEN2_SPEED;
}

/* Strict BDF parser.
 * Accepted format: "DDDD:BB:DD.F" (4 hex domain, 2 hex bus, 2 hex dev,
 * 1 hex function). Rejects trailing garbage, wrong separators, and
 * out-of-range values. Returns 0 on success, -1 on error. */
static inline int phy_hex_val(char c)
{
	if (c >= '0' && c <= '9') return c - '0';
	if (c >= 'a' && c <= 'f') return c - 'a' + 10;
	if (c >= 'A' && c <= 'F') return c - 'A' + 10;
	return -1;
}

static inline int phy_parse_bdf(const char *s, unsigned int *domain,
				unsigned int *bus, unsigned int *dev,
				unsigned int *fn)
{
	unsigned int d = 0, b = 0, v = 0, f = 0;
	int i = 0, n;

	if (!s)
		return -1;

	/* domain: exactly 4 hex digits */
	for (n = 0; n < 4; n++) {
		int h = phy_hex_val(s[i]);
		if (h < 0)
			return -1;
		d = (d << 4) | (unsigned)h;
		i++;
	}
	if (s[i] != ':')
		return -1;
	i++;

	/* bus: exactly 2 hex digits */
	for (n = 0; n < 2; n++) {
		int h = phy_hex_val(s[i]);
		if (h < 0)
			return -1;
		b = (b << 4) | (unsigned)h;
		i++;
	}
	if (s[i] != ':')
		return -1;
	i++;

	/* dev: exactly 2 hex digits */
	for (n = 0; n < 2; n++) {
		int h = phy_hex_val(s[i]);
		if (h < 0)
			return -1;
		v = (v << 4) | (unsigned)h;
		i++;
	}
	if (s[i] != '.')
		return -1;
	i++;

	/* fn: exactly 1 hex digit */
	{
		int h = phy_hex_val(s[i]);
		if (h < 0)
			return -1;
		f = (unsigned)h;
		i++;
	}
	if (s[i] != '\0')
		return -1;

	if (d > 0xFFFFu || b > 0xFFu || v > 0xFFu || f > 7u)
		return -1;

	if (domain) *domain = d;
	if (bus) *bus = b;
	if (dev) *dev = v;
	if (fn) *fn = f;
	return 0;
}

/* Validate module parameters. Returns 0 if all valid, -1 otherwise. */
static inline int phy_validate_params(int init_delay_ms, int max_attempts,
				      int dry_run)
{
	if (init_delay_ms < PHY_INIT_DELAY_MIN ||
	    init_delay_ms > PHY_INIT_DELAY_MAX)
		return -1;
	if (max_attempts < PHY_ATTEMPTS_MIN ||
	    max_attempts > PHY_ATTEMPTS_MAX)
		return -1;
	if (dry_run < 0 || dry_run > 1)
		return -1;
	return 0;
}

#endif /* PHY_GEN2_REGISTERS_H */
