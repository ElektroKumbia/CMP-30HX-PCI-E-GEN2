// SPDX-License-Identifier: MIT
/*
 * phy_gen2_injector.c - PHY Gen2 re-injection for NVIDIA CMP 30HX (TU116)
 *
 * v2.0 - hardened release:
 *   - Register snapshots before any PHY write (recovery point)
 *   - Automatic rollback on any write/verify/retrain failure
 *   - Optional restoration of original state on rmmod (restore_on_exit,
 *     default OFF: PHY_CAP/PHY_CAP_AUX are write-1-to-set and cannot be
 *     cleared; a partial rollback can drop the card off the bus. Reboot is
 *     the reliable recovery path. See SECURITY.md.)
 *   - Multi-domain PCI detection (no domain-0-only scan, no fixed BDF)
 *   - Explicit multi-card handling (refuses to guess when >1 CMP present)
 *   - Strict parameter and BDF validation
 *   - Checked PCIe config accesses, speed/width decoded separately
 *   - BAR0 mapping abstraction with correct unmap per mapping type
 *   - BAR0 length validation before any MMIO access
 *
 * The nvidia GSP firmware forces Gen1 during init. This module runs
 * after nvidia is loaded and re-programs the PHY to Gen2, then triggers
 * PCIe retrain to bring the link to 5.0 GT/s.
 *
 * Compatible with: Linux kernel 6.x (tested 6.12), NVIDIA driver 620.x+
 * See docs/COMPATIBILITY.md for the verified compatibility matrix.
 *
 * SPDX-License-Identifier: MIT
 */

#include <linux/module.h>
#include <linux/pci.h>
#include <linux/io.h>
#include <linux/delay.h>
#include <linux/init.h>
#include <linux/slab.h>
#include <linux/string.h>

#include "phy_gen2_registers.h"

MODULE_LICENSE("GPL");
MODULE_AUTHOR("ElektroKumbia");
MODULE_DESCRIPTION("PHY Gen2 injector for NVIDIA CMP 30HX (TU116) - v2.0 hardened");
MODULE_VERSION("2.0");

/* ------------------------------------------------------------------ */
/* Module parameters                                                    */
/* ------------------------------------------------------------------ */

static int init_delay_ms = PHY_DEFAULT_INIT_DELAY_MS;
module_param(init_delay_ms, int, 0644);
MODULE_PARM_DESC(init_delay_ms,
		 "Delay before PHY injection in ms, 0-60000 (default 3000)");

static int max_attempts = PHY_DEFAULT_MAX_ATTEMPTS;
module_param(max_attempts, int, 0644);
MODULE_PARM_DESC(max_attempts,
		 "Max retrain attempts, 1-20 (default 6)");

static int dry_run;
module_param(dry_run, int, 0644);
MODULE_PARM_DESC(dry_run,
		 "Read-only mode: snapshot and report, no PHY writes (default 0)");

static int restore_on_exit;
module_param(restore_on_exit, int, 0644);
MODULE_PARM_DESC(restore_on_exit,
		 "Attempt to restore original PHY registers on rmmod "
		 "(default 0 = do not restore). Restoration is best-effort "
		 "and LIMITED: PHY_CAP and PHY_CAP_AUX are write-1-to-set and "
		 "cannot be cleared, and a partial rollback can drop the link "
		 "or the card off the bus. The reliable recovery path to Gen1 "
		 "is a reboot (PHY registers are volatile). See SECURITY.md.");

static int strict_bar0;
module_param(strict_bar0, int, 0644);
MODULE_PARM_DESC(strict_bar0,
		 "Refuse to write if the nvidia driver is bound to the "
		 "device (default 0). MMIO access while nvidia is bound is "
		 "not coordinated with the driver; see docs/SECURITY.md.");

static char cmp_bdf[32] = "";
module_param_string(cmp_bdf, cmp_bdf, sizeof(cmp_bdf), 0644);
MODULE_PARM_DESC(cmp_bdf,
		 "Explicit BDF of the CMP 30HX, format DDDD:BB:DD.F "
		 "(e.g. 0000:01:00.0); empty = auto-detect across all "
		 "PCI domains");

/* ------------------------------------------------------------------ */
/* Module state                                                          */
/* ------------------------------------------------------------------ */

struct phy_state {
	struct pci_dev *pdev;	/* reference held */
	void __iomem *bar0;
	bool via_ioremap;	/* true: ioremap(), false: pci_iomap() */
	bool enabled;		/* we called pci_enable_device() */
	bool modified;		/* any PHY register was written */
	bool snap_valid;	/* snapshot complete */
	u32 snap[PHY_REG_COUNT];	/* original register values */
	u16 snap_lnkctl;	/* original LnkCtl */
	u16 written_regs;	/* bitmask of registers written */
};

static struct phy_state st;

/* ------------------------------------------------------------------ */
/* Low-level MMIO helpers                                                */
/* ------------------------------------------------------------------ */

/* Read a 32-bit MMIO register. A read of all-ones means the device is
 * not responding (removed, or link down) and must be treated as a
 * failure, not as a valid value. */
static int phy_mmio_read(void __iomem *addr, u32 *val)
{
	*val = readl(addr);
	if (*val == 0xFFFFFFFFu)
		return -EIO;
	return 0;
}

/* ------------------------------------------------------------------ */
/* BAR0 mapping abstraction                                              */
/* ------------------------------------------------------------------ */

static int phy_map_bar0(struct pci_dev *pdev)
{
	if (!(pdev->resource[0].flags & IORESOURCE_MEM)) {
		pr_err("phy_gen2: BAR0 is not a memory resource\n");
		return -EINVAL;
	}
	if (pci_resource_len(pdev, 0) < PHY_BAR0_MIN_LEN) {
		pr_err("phy_gen2: BAR0 too short (0x%llx < 0x%x), refusing MMIO\n",
		       (u64)pci_resource_len(pdev, 0), PHY_BAR0_MIN_LEN);
		return -EINVAL;
	}

	st.bar0 = pci_iomap(pdev, 0, 0);
	if (st.bar0) {
		st.via_ioremap = false;
		pr_info("phy_gen2: BAR0 mapped via pci_iomap at %p\n", st.bar0);
		return 0;
	}

	pr_info("phy_gen2: pci_iomap failed, trying ioremap\n");
	st.bar0 = ioremap(pci_resource_start(pdev, 0),
			  pci_resource_len(pdev, 0));
	if (st.bar0) {
		st.via_ioremap = true;
		pr_info("phy_gen2: BAR0 mapped via ioremap at %p\n", st.bar0);
		return 0;
	}

	pr_err("phy_gen2: BAR0 mapping failed (both pci_iomap and ioremap)\n");
	return -ENOMEM;
}

static void phy_unmap_bar0(void)
{
	if (!st.bar0)
		return;
	if (st.via_ioremap)
		iounmap(st.bar0);
	else
		pci_iounmap(st.pdev, st.bar0);
	st.bar0 = NULL;
}

/* ------------------------------------------------------------------ */
/* Register snapshot (recovery point)                                    */
/* ------------------------------------------------------------------ */

/* Save the original value of every register the injection sequence
 * modifies, plus LnkCtl for reference. If any read fails, the snapshot
 * is invalid and injection must not start. */
static int phy_snapshot_save(void)
{
	int i, ret;
	u32 val;
	int cap_off;

	for (i = 0; i < PHY_REG_COUNT; i++) {
		ret = phy_mmio_read(st.bar0 + phy_regs_snapshot[i].offset, &val);
		if (ret) {
			pr_err("phy_gen2: snapshot: cannot read %s (offset 0x%08x)\n",
			       phy_regs_snapshot[i].name,
			       phy_regs_snapshot[i].offset);
			return ret;
		}
		st.snap[i] = val;
	}

	cap_off = pci_find_capability(st.pdev, PCI_CAP_ID_EXP);
	if (cap_off) {
		ret = pci_read_config_word(st.pdev, cap_off + PCIE_LNKCTL,
					   &st.snap_lnkctl);
		if (ret) {
			pr_err("phy_gen2: snapshot: cannot read LnkCtl (err=%d)\n",
			       ret);
			return -EIO;
		}
	}

	st.snap_valid = true;
	pr_info("phy_gen2: snapshot saved (%d PHY registers + LnkCtl=0x%04x)\n",
		PHY_REG_COUNT, st.snap_lnkctl);
	return 0;
}

/* ------------------------------------------------------------------ */
/* Rollback                                                              */
/* ------------------------------------------------------------------ */

/* Restore the registers that were actually written, in reverse order,
 * verifying each restoration. Registers that were never written are
 * not touched. Returns 0 on complete success, negative on partial
 * failure (the number of registers that could not be restored). */
static int phy_rollback(void)
{
	int i, failed = 0, restored = 0, skipped = 0;
	u32 cur;

	if (!st.snap_valid) {
		pr_err("phy_gen2: rollback: no valid snapshot, cannot restore\n");
		return -1;
	}

	pr_info("phy_gen2: ROLLBACK: restoring modified registers (reverse order)\n");

	for (i = PHY_REG_COUNT - 1; i >= 0; i--) {
		if (!(st.written_regs & (1u << i))) {
			skipped++;
			continue;	/* never written -> do not touch */
		}

		if (phy_mmio_read(st.bar0 + phy_regs_snapshot[i].offset, &cur)) {
			pr_err("phy_gen2: ROLLBACK: cannot read %s\n",
			       phy_regs_snapshot[i].name);
			failed++;
			continue;
		}
		if (cur == st.snap[i]) {
			/* write never stuck; already at original value */
			restored++;
			continue;
		}

		writel(st.snap[i], st.bar0 + phy_regs_snapshot[i].offset);

		if (phy_mmio_read(st.bar0 + phy_regs_snapshot[i].offset, &cur) ||
		    cur != st.snap[i]) {
			pr_err("phy_gen2: ROLLBACK FAILED: %s (offset 0x%08x): want 0x%08x, got 0x%08x\n",
			       phy_regs_snapshot[i].name,
			       phy_regs_snapshot[i].offset,
			       st.snap[i], cur);
			failed++;
		} else {
			restored++;
		}
	}

	if (failed) {
		pr_err("phy_gen2: ROLLBACK PARTIAL: %d restored, %d FAILED, %d untouched\n",
		       restored, failed, skipped);
		/* keep modified=true so rmmod can retry the restoration */
		return -failed;
	}

	pr_info("phy_gen2: ROLLBACK complete: %d registers restored and verified (%d untouched)\n",
		restored, skipped);
	st.modified = false;
	return 0;
}

/* ------------------------------------------------------------------ */
/* Device discovery                                                      */
/* ------------------------------------------------------------------ */

/* Find the CMP 30HX by explicit BDF. Strict format validation, then
 * lookup, then vendor/device re-check. Holds a reference on success. */
static int phy_find_by_bdf(struct pci_dev **out)
{
	unsigned int domain, bus, dev, fn;
	struct pci_dev *pdev;

	if (phy_parse_bdf(cmp_bdf, &domain, &bus, &dev, &fn)) {
		pr_err("phy_gen2: invalid cmp_bdf '%s' (expected DDDD:BB:DD.F, e.g. 0000:01:00.0)\n",
		       cmp_bdf);
		return -EINVAL;
	}

	pdev = pci_get_domain_bus_and_slot(domain, bus, PCI_DEVFN(dev, fn));
	if (!pdev) {
		pr_err("phy_gen2: no device at %s\n", cmp_bdf);
		return -ENODEV;
	}
	if (pdev->vendor != NVIDIA_VID || pdev->device != CMP30HX_DID) {
		pr_err("phy_gen2: %s is not a CMP 30HX (vid=0x%04x did=0x%04x)\n",
		       cmp_bdf, pdev->vendor, pdev->device);
		pci_dev_put(pdev);
		return -ENODEV;
	}

	*out = pdev;
	return 0;
}

/* Auto-detect across ALL PCI domains using the standard device
 * iterator. If more than one CMP 30HX is present, refuse to guess and
 * list the candidates (explicit selection via cmp_bdf required).
 * Holds a reference on success. */
static int phy_find_auto(struct pci_dev **out)
{
	struct pci_dev *dev = NULL, *found = NULL;
	char bdfs[8][24];
	int n = 0, i;

	while ((dev = pci_get_device(NVIDIA_VID, CMP30HX_DID, dev)) != NULL) {
		if (n < (int)ARRAY_SIZE(bdfs))
			snprintf(bdfs[n], sizeof(bdfs[n]), "%04x:%02x:%02x.%d",
				 pci_domain_nr(dev->bus), dev->bus->number,
				 PCI_SLOT(dev->devfn), PCI_FUNC(dev->devfn));
		n++;
		if (!found)
			found = dev;	/* hold this reference */
		else
			pci_dev_put(dev);
	}

	if (!found) {
		pr_err("phy_gen2: no CMP 30HX (10de:2189) found in any PCI domain\n");
		return -ENODEV;
	}
	if (n > 1) {
		pr_err("phy_gen2: %d CMP 30HX cards found:", n);
		for (i = 0; i < n && i < (int)ARRAY_SIZE(bdfs); i++)
			pr_cont(" %s", bdfs[i]);
		pr_cont("\n");
		pr_err("phy_gen2: refusing to guess; set cmp_bdf=DDDD:BB:DD.F to select one\n");
		pci_dev_put(found);
		return -EINVAL;
	}

	*out = found;
	return 0;
}

/* ------------------------------------------------------------------ */
/* Device validation                                                     */
/* ------------------------------------------------------------------ */

static int phy_validate_device(struct pci_dev *pdev)
{
	int cap_off;

	/* PCIe capability must exist */
	cap_off = pci_find_capability(pdev, PCI_CAP_ID_EXP);
	if (!cap_off) {
		pr_err("phy_gen2: %s has no PCIe capability\n", pci_name(pdev));
		return -ENODEV;
	}

	/* BAR0 must be a valid memory region of sufficient length */
	if (!(pdev->resource[0].flags & IORESOURCE_MEM)) {
		pr_err("phy_gen2: %s BAR0 is not a memory resource\n",
		       pci_name(pdev));
		return -EINVAL;
	}
	if (pci_resource_len(pdev, 0) < PHY_BAR0_MIN_LEN) {
		pr_err("phy_gen2: %s BAR0 too short (0x%llx)\n",
		       pci_name(pdev), (u64)pci_resource_len(pdev, 0));
		return -EINVAL;
	}

	return 0;
}

/* ------------------------------------------------------------------ */
/* Link reporting (speed and width decoded separately)                   */
/* ------------------------------------------------------------------ */

static void phy_report_link(struct pci_dev *pdev, const char *tag)
{
	int cap_off = pci_find_capability(pdev, PCI_CAP_ID_EXP);
	u16 lnkcap = 0, lnksta = 0;

	if (!cap_off) {
		pr_info("phy_gen2: %s: no PCIe capability\n", tag);
		return;
	}
	if (pci_read_config_word(pdev, cap_off + PCIE_LNKCAP, &lnkcap) ||
	    pci_read_config_word(pdev, cap_off + PCIE_LNKSTA, &lnksta)) {
		pr_info("phy_gen2: %s: link registers unreadable\n", tag);
		return;
	}
	pr_info("phy_gen2: %s: LnkCap %s %s | LnkSta %s %s\n",
		tag,
		phy_speed_name(lnkcap & 0xF),
		phy_width_name((lnkcap >> 4) & 0x3F),
		phy_speed_name(lnksta & 0xF),
		phy_width_name((lnksta >> 4) & 0x3F));
}

/* ------------------------------------------------------------------ */
/* PHY injection                                                         */
/* ------------------------------------------------------------------ */

/* Execute the Gen2 injection sequence with per-write verification.
 * Every written register is tracked in st.written_regs so rollback
 * only touches registers that were actually written. */
static int phy_inject(void)
{
	int i, ret;
	u32 val, expect;

	/* Confirm we are talking to a Turing GPU */
	ret = phy_mmio_read(st.bar0 + PHY_BOOT_0, &val);
	if (ret) {
		pr_err("phy_gen2: cannot read BOOT_0\n");
		return ret;
	}
	if ((val & 0xFF000000u) != 0x16000000u) {
		pr_err("phy_gen2: BOOT_0=0x%08x, not a Turing GPU\n", val);
		return -ENODEV;
	}
	pr_info("phy_gen2: Turing GPU confirmed (BOOT_0=0x%08x)\n", val);

	for (i = 0; i < PHY_SEQ_COUNT; i++) {
		const struct phy_reg_write *e = &phy_gen2_sequence[i];
		int reg = phy_seq_entry_reg(i);

		if (reg < 0) {
			pr_err("phy_gen2: sequence entry %d has no snapshot mapping\n", i);
			return -EINVAL;
		}

		/* read current value (needed for RMW entries) */
		ret = phy_mmio_read(st.bar0 + e->offset, &val);
		if (ret) {
			pr_err("phy_gen2: seq %d: pre-write read of 0x%08x failed\n",
			       i, e->offset);
			return ret;
		}

		expect = phy_compute_write(e, val);
		writel(expect, st.bar0 + e->offset);

		/* Track the write BEFORE verifying: even if the read-back does
		 * not match (unreliable / partially-writable register), the
		 * write may have taken effect and MUST be restored by rollback.
		 * Tracking only after a successful verify would leave such a
		 * register unrestored. */
		st.written_regs |= (1u << reg);
		st.modified = true;

		/* verify the write stuck (ignoring read-only bits) */
		ret = phy_mmio_read(st.bar0 + e->offset, &val);
		if (ret || !phy_verify_write(expect, val, e->ignore_mask)) {
			pr_err("phy_gen2: seq %d: write verify FAILED at 0x%08x: wrote 0x%08x, read 0x%08x\n",
			       i, e->offset, expect, ret ? 0 : val);
			return -EIO;
		}
	}

	/* report final PHY state */
	phy_mmio_read(st.bar0 + PHY_CAP_REG, &val);
	pr_info("phy_gen2: PHY_CAP=0x%08x (nibble=%u, expect 2)\n",
		val, val & 0xF);
	phy_mmio_read(st.bar0 + PHY_CTL2_REG, &val);
	pr_info("phy_gen2: PHY_CTL2=0x%08x (nibble=%u, expect 2)\n",
		val, val & 0xF);
	phy_mmio_read(st.bar0 + PHY_LANE0, &val);
	pr_info("phy_gen2: PHY_LANE0=0x%08x (%s)\n",
		val,
		(val == 0x50000000u) ? "Gen2" :
		(val == 0x25000000u) ? "Gen1" : "unknown");

	pr_info("phy_gen2: PHY injection successful (%d writes verified)\n",
		PHY_SEQ_COUNT);
	return 0;
}

/* ------------------------------------------------------------------ */
/* PCIe retrain                                                          */
/* ------------------------------------------------------------------ */

/* Trigger a retrain on the given device and check the resulting link
 * speed. All config accesses are checked; other LnkCtl bits are
 * preserved (read-modify-write of a single bit). */
static int phy_retrain(struct pci_dev *pdev, int attempt)
{
	int cap_off;
	u16 lnkctl, lnksta;
	u8 speed, width;
	int ret;

	cap_off = pci_find_capability(pdev, PCI_CAP_ID_EXP);
	if (!cap_off) {
		pr_err("phy_gen2: PCIe capability not found on %s\n",
		       pci_name(pdev));
		return -ENODEV;
	}

	/* read current LnkCtl (fresh, not stale) */
	ret = pci_read_config_word(pdev, cap_off + PCIE_LNKCTL, &lnkctl);
	if (ret) {
		pr_err("phy_gen2: attempt %d on %s: LnkCtl read failed (err=%d)\n",
		       attempt, pci_name(pdev), ret);
		return -EIO;
	}
	pr_info("phy_gen2: attempt %d on %s: LnkCtl=0x%04x\n",
		attempt, pci_name(pdev), lnkctl);

	/* clear retrain bit, preserving all other bits */
	ret = pci_write_config_word(pdev, cap_off + PCIE_LNKCTL,
				    lnkctl & ~RETRAIN_BIT);
	if (ret) {
		pr_err("phy_gen2: attempt %d on %s: LnkCtl clear-retrain write failed (err=%d)\n",
		       attempt, pci_name(pdev), ret);
		return -EIO;
	}
	msleep(300);

	/* re-read and set retrain bit */
	ret = pci_read_config_word(pdev, cap_off + PCIE_LNKCTL, &lnkctl);
	if (ret) {
		pr_err("phy_gen2: attempt %d on %s: LnkCtl re-read failed (err=%d)\n",
		       attempt, pci_name(pdev), ret);
		return -EIO;
	}
	ret = pci_write_config_word(pdev, cap_off + PCIE_LNKCTL,
				    lnkctl | RETRAIN_BIT);
	if (ret) {
		pr_err("phy_gen2: attempt %d on %s: LnkCtl retrain write failed (err=%d)\n",
		       attempt, pci_name(pdev), ret);
		return -EIO;
	}
	msleep(2200);

	ret = pci_read_config_word(pdev, cap_off + PCIE_LNKSTA, &lnksta);
	if (ret) {
		pr_err("phy_gen2: attempt %d on %s: LnkSta read failed (err=%d)\n",
		       attempt, pci_name(pdev), ret);
		return -EIO;
	}
	speed = lnksta & 0xF;
	width = (lnksta >> 4) & 0x3F;

	pr_info("phy_gen2: attempt %d: LnkSta=0x%04x speed=%s width=%s\n",
		attempt, lnksta, phy_speed_name(speed), phy_width_name(width));

	return phy_is_gen2(speed) ? 0 : -EIO;
}

/* ------------------------------------------------------------------ */
/* Module init / exit                                                    */
/* ------------------------------------------------------------------ */

static int __init phy_init(void)
{
	struct pci_dev *root = NULL;
	int ret, attempt;

	/* 1. validate parameters */
	if (phy_validate_params(init_delay_ms, max_attempts, dry_run)) {
		pr_err("phy_gen2: invalid parameters (init_delay_ms=%d max_attempts=%d dry_run=%d)\n",
		       init_delay_ms, max_attempts, dry_run);
		pr_err("phy_gen2: limits: init_delay_ms %d..%d, max_attempts %d..%d, dry_run 0..1\n",
		       PHY_INIT_DELAY_MIN, PHY_INIT_DELAY_MAX,
		       PHY_ATTEMPTS_MIN, PHY_ATTEMPTS_MAX);
		return -EINVAL;
	}

	pr_info("phy_gen2: v2.0 loading (init_delay=%dms max_attempts=%d dry_run=%d restore_on_exit=%d strict_bar0=%d)\n",
		init_delay_ms, max_attempts, dry_run, restore_on_exit,
		strict_bar0);

	/* 2. find the CMP 30HX */
	if (cmp_bdf[0])
		ret = phy_find_by_bdf(&st.pdev);
	else
		ret = phy_find_auto(&st.pdev);
	if (ret)
		return ret;

	pr_info("phy_gen2: found CMP 30HX at %s\n", pci_name(st.pdev));

	/* 3. validate the device */
	ret = phy_validate_device(st.pdev);
	if (ret)
		goto out_put;

	/* 4. report link state; no-op if already Gen2 */
	phy_report_link(st.pdev, "initial");
	{
		int cap_off = pci_find_capability(st.pdev, PCI_CAP_ID_EXP);
		u16 lnksta;

		if (!pci_read_config_word(st.pdev, cap_off + PCIE_LNKSTA,
					  &lnksta) &&
		    phy_is_gen2(lnksta & 0xF)) {
			pr_info("phy_gen2: link already at Gen2 (LnkSta=0x%04x), nothing to do\n",
				lnksta);
			ret = 0;
			goto out_put;
		}
	}

	/* 5. enable the device (Memory Space + Bus Master) so BAR0 MMIO
	 *    decodes. Refcounted: safe when nvidia already enabled it. */
	ret = pci_enable_device(st.pdev);
	if (ret) {
		pr_err("phy_gen2: pci_enable_device failed (%d)\n", ret);
		goto out_put;
	}
	st.enabled = true;

	/* 6. map BAR0 (validated length, tracked mapping type) */
	ret = phy_map_bar0(st.pdev);
	if (ret)
		goto out_put;

	/* 6. wait for nvidia init to complete */
	if (init_delay_ms > 0) {
		pr_info("phy_gen2: waiting %d ms for nvidia init...\n",
			init_delay_ms);
		msleep(init_delay_ms);
	}

	/* 7. optional strict mode: refuse to write while nvidia is bound */
	if (strict_bar0 && st.pdev->driver &&
	    !strcmp(st.pdev->driver->name, "nvidia")) {
		pr_err("phy_gen2: strict_bar0=1 and nvidia driver is bound; refusing to write\n");
		ret = -EPERM;
		goto out_unmap;
	}

	/* 8. snapshot: no injection without a saved recovery point */
	ret = phy_snapshot_save();
	if (ret) {
		pr_err("phy_gen2: snapshot failed (%d); aborting without writes\n",
		       ret);
		goto out_unmap;
	}

	/* 9. dry run stops here: state reported, nothing written */
	if (dry_run) {
		pr_info("phy_gen2: DRY RUN complete - snapshot OK, no writes performed\n");
		ret = 0;
		goto out_unmap;
	}

	/* 10. inject */
	ret = phy_inject();
	if (ret) {
		pr_err("phy_gen2: PHY injection failed (%d)\n", ret);
		goto out_rollback;
	}

	/* 11. retrain loop: alternate GPU and root port */
	root = pci_upstream_bridge(st.pdev);
	if (root && root->hdr_type == PCI_HEADER_TYPE_BRIDGE)
		pr_info("phy_gen2: root port %s found\n", pci_name(root));
	else
		pr_info("phy_gen2: no root port bridge (GPU on root complex)\n");

	for (attempt = 1; attempt <= max_attempts; attempt++) {
		struct pci_dev *target;

		target = (root && (attempt % 2 == 1)) ? root : st.pdev;
		ret = phy_retrain(target, attempt);
		if (ret == 0) {
			pr_info("phy_gen2: *** SUCCESS! Link at Gen2 (5.0 GT/s) after %d attempts ***\n",
				attempt);
			phy_report_link(st.pdev, "final");
			if (root)
				pci_dev_put(root);
			/* module stays loaded: mapping and reference held
			 * until rmmod, where phy_exit() can restore */
			return 0;
		}
	}

	pr_err("phy_gen2: FAILED to reach Gen2 after %d attempts\n",
	       max_attempts);
	phy_report_link(st.pdev, "final");

out_rollback:
	{
		int rb = phy_rollback();

		if (rb)
			pr_err("phy_gen2: recovery INCOMPLETE (%d registers not restored)\n",
			       -rb);
	}
out_unmap:
	phy_unmap_bar0();
out_put:
	if (root)
		pci_dev_put(root);
	if (st.pdev)
		pci_dev_put(st.pdev);
	return ret;
}

static void __exit phy_exit(void)
{
	if (st.modified && st.snap_valid && restore_on_exit) {
		int ret = phy_rollback();

		if (ret == 0)
			pr_info("phy_gen2: rmmod: original PHY state restored and verified\n");
		else
			pr_err("phy_gen2: rmmod: PARTIAL restore (%d registers failed) - manual recovery may be needed\n",
			       -ret);
	} else if (st.modified) {
		pr_warn("phy_gen2: rmmod: PHY was modified but restore_on_exit=0 or snapshot invalid; link may stay at Gen2 until reboot\n");
	}

	phy_unmap_bar0();
	if (st.enabled) {
		pci_disable_device(st.pdev);
		st.enabled = false;
	}
	if (st.pdev)
		pci_dev_put(st.pdev);
	pr_info("phy_gen2: module unloaded\n");
}

module_init(phy_init);
module_exit(phy_exit);
