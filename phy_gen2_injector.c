/*
 * phy_gen2_injector.c - PHY Gen2 re-injection for NVIDIA CMP 30HX (TU116)
 *
 * Re-injects Gen2 PHY configuration via BAR0 after nvidia driver init,
 * then triggers PCIe retrain to bring the link to 5.0 GT/s.
 *
 * The nvidia GSP firmware forces Gen1 during init. This module runs
 * after nvidia is loaded and re-programs the PHY to Gen2.
 *
 * Compatible with: Linux kernel 6.x+, NVIDIA driver 620.x+
 * Tested on: Debian 13 (kernel 6.12), Nobara/Fedora (kernel 7.3)
 *
 * SPDX-License-Identifier: MIT
 */

#include <linux/module.h>
#include <linux/pci.h>
#include <linux/io.h>
#include <linux/delay.h>
#include <linux/init.h>
#include <linux/slab.h>

#define NVIDIA_VID    0x10de
#define CMP30HX_DID   0x2189

/* PHY register offsets (BAR0) */
#define BOOT_0          0x00000000
#define PRIV_MISC_1     0x0008841C
#define XVE_OVR         0x0008872C
#define LINK_CONFIG_0   0x0008C040
#define PL_LINK_RATE    0x0008C1C0
#define CYA_0           0x0008C2C0
#define PHY_CAP         0x00088084
#define PHY_CAP_AUX     0x000880A4
#define PHY_CAP_AUX2    0x000880F0
#define PHY_CTL2        0x000880A8
#define PHY_LANE0       0x0008C4B0

/* PCIe config space offsets (relative to PCIe capability) */
#define PCIE_LNKCTL     0x10
#define PCIE_LNKSTA     0x12

#define RETRAIN_BIT     0x0020  /* LnkCtl bit 5 */
#define GEN2_SPEED      0x02    /* LnkSta speed field: 2 = 5.0 GT/s (Gen2) */

static int init_delay_ms = 3000;
module_param(init_delay_ms, int, 0644);
MODULE_PARM_DESC(init_delay_ms, "Delay before PHY injection in ms (default 3000)");

static int max_attempts = 6;
module_param(max_attempts, int, 0644);
MODULE_PARM_DESC(max_attempts, "Max retrain attempts (default 6)");

static int dry_run;
module_param(dry_run, int, 0644);
MODULE_PARM_DESC(dry_run, "Read-only mode: print state without writing (default 0)");

/* Optional explicit BDF (e.g. "0000:02:00.0"); empty = auto-scan by device ID.
 * Auto-scan is the default: the CMP 30HX may sit at any BDF (01:00.0 on c3po,
 * 02:00.0 on a dual-GPU Nobara box where 01:00.0 is the main GPU). */
static char cmp_bdf[32] = "";
module_param_string(cmp_bdf, cmp_bdf, sizeof(cmp_bdf), 0644);
MODULE_PARM_DESC(cmp_bdf, "Explicit BDF of the CMP 30HX (e.g. 0000:02:00.0); empty = auto-scan by device ID");

/* Find the CMP 30HX (10de:2189) anywhere on the bus, robust to any BDF.
 * Returns the device with a reference held, or NULL if not found. */
static struct pci_dev *find_cmp30hx(void)
{
    struct pci_dev *pdev;
    unsigned int devfn;
    int bus;

    for (bus = 0; bus < 256; bus++) {
        for (devfn = 0; devfn < 256; devfn++) {
            pdev = pci_get_domain_bus_and_slot(0, bus, devfn);
            if (!pdev)
                continue;
            if (pdev->vendor == NVIDIA_VID && pdev->device == CMP30HX_DID)
                return pdev;   /* reference held by caller */
            pci_dev_put(pdev);
        }
    }
    return NULL;
}

static int inject_phy_gen2(void __iomem *bar0)
{
    u32 boot0, orig_cap, orig_ctl2;
    u32 cap_after, ctl2_after, lane0;

    boot0 = readl(bar0 + BOOT_0);
    if ((boot0 & 0xFF000000) != 0x16000000) {
        pr_err("phy_gen2: BOOT_0=0x%08x, not a Turing GPU\n", boot0);
        return -ENODEV;
    }
    pr_info("phy_gen2: Turing GPU confirmed (BOOT_0=0x%08x)\n", boot0);

    if (dry_run) {
        pr_info("phy_gen2: DRY RUN - current PHY state:\n");
        pr_info("  PHY_CAP   = 0x%08x (nibble=%d)\n",
                readl(bar0 + PHY_CAP), readl(bar0 + PHY_CAP) & 0xF);
        pr_info("  PHY_CTL2  = 0x%08x (nibble=%d)\n",
                readl(bar0 + PHY_CTL2), readl(bar0 + PHY_CTL2) & 0xF);
        pr_info("  PHY_LANE0 = 0x%08x\n", readl(bar0 + PHY_LANE0));
        return 0;
    }

    /* Gen2 injection sequence (exact order from mmio_injector.c) */
    writel(0xE0B42D00, bar0 + PRIV_MISC_1);
    writel(0x00000006, bar0 + XVE_OVR);
    writel(0x80085800, bar0 + LINK_CONFIG_0);
    writel(0x00240036, bar0 + PL_LINK_RATE);
    writel(0x068731B3, bar0 + CYA_0);
    writel(0x00000006, bar0 + XVE_OVR);

    /* PHY cap: set low nibble to 2 (Gen2 target speed) */
    orig_cap = readl(bar0 + PHY_CAP);
    writel((orig_cap & 0xFFFFFFF0) | 2, bar0 + PHY_CAP);
    writel(0x00000006, bar0 + PHY_CAP_AUX);
    writel(0x00000006, bar0 + PHY_CAP_AUX2);

    /* PHY ctl2: set low nibble to 2 */
    orig_ctl2 = readl(bar0 + PHY_CTL2);
    writel((orig_ctl2 & 0xFFFFFFF0) | 2, bar0 + PHY_CTL2);

    /* Verify injection */
    cap_after = readl(bar0 + PHY_CAP);
    ctl2_after = readl(bar0 + PHY_CTL2);
    lane0 = readl(bar0 + PHY_LANE0);

    pr_info("phy_gen2: PHY_CAP=0x%08x (nibble=%d, expect 2)\n",
            cap_after, cap_after & 0xF);
    pr_info("phy_gen2: PHY_CTL2=0x%08x (nibble=%d, expect 2)\n",
            ctl2_after, ctl2_after & 0xF);
    pr_info("phy_gen2: PHY_LANE0=0x%08x (%s)\n",
            lane0,
            (lane0 == 0x50000000) ? "Gen2" :
            (lane0 == 0x25000000) ? "Gen1" : "unknown");

    if ((cap_after & 0xF) != 2 || (ctl2_after & 0xF) != 2) {
        pr_err("phy_gen2: PHY injection verification FAILED\n");
        return -EIO;
    }

    pr_info("phy_gen2: PHY injection successful\n");
    return 0;
}

static int retrain_link(struct pci_dev *pdev, int attempt)
{
    int cap_off;
    u16 lnkctl, lnksta;
    u8 speed, width;

    cap_off = pci_find_capability(pdev, PCI_CAP_ID_EXP);
    if (!cap_off) {
        pr_err("phy_gen2: PCIe capability not found on %s\n", pci_name(pdev));
        return -ENODEV;
    }

    pci_read_config_word(pdev, cap_off + PCIE_LNKCTL, &lnkctl);
    pr_info("phy_gen2: attempt %d on %s: LnkCtl=0x%04x\n",
            attempt, pci_name(pdev), lnkctl);

    /* Clear retrain bit */
    pci_write_config_word(pdev, cap_off + PCIE_LNKCTL, lnkctl & ~RETRAIN_BIT);
    msleep(300);

    /* Set retrain bit */
    pci_write_config_word(pdev, cap_off + PCIE_LNKCTL, lnkctl | RETRAIN_BIT);
    msleep(2200);

    /* Read LnkSta */
    pci_read_config_word(pdev, cap_off + PCIE_LNKSTA, &lnksta);
    speed = lnksta & 0xF;
    width = (lnksta >> 4) & 0x3F;

    pr_info("phy_gen2: attempt %d: LnkSta=0x%04x speed=%d width=%d %s\n",
            attempt, lnksta, speed, width,
            (speed == GEN2_SPEED) ? "SUCCESS" : "not yet");

    return (speed == GEN2_SPEED) ? 0 : -EIO;
}

static int __init phy_init(void)
{
    struct pci_dev *gpu, *root;
    void __iomem *bar0;
    int ret, attempt;

    pr_info("phy_gen2: module loading (init_delay=%dms, max_attempts=%d, dry_run=%d)\n",
            init_delay_ms, max_attempts, dry_run);

    /* Find the CMP 30HX: explicit BDF if given, else auto-scan by device ID */
    if (cmp_bdf[0]) {
        unsigned int domain, bus, dev, fn;
        if (sscanf(cmp_bdf, "%x:%x:%x.%u", &domain, &bus, &dev, &fn) != 4) {
            pr_err("phy_gen2: invalid cmp_bdf '%s' (expected e.g. 0000:02:00.0)\n", cmp_bdf);
            return -EINVAL;
        }
        gpu = pci_get_domain_bus_and_slot(domain, bus, PCI_DEVFN(dev, fn));
        if (!gpu) {
            pr_err("phy_gen2: GPU %s not found\n", cmp_bdf);
            return -ENODEV;
        }
        if (gpu->vendor != NVIDIA_VID || gpu->device != CMP30HX_DID) {
            pr_err("phy_gen2: %s is not a CMP 30HX (vid=0x%04x did=0x%04x)\n",
                   cmp_bdf, gpu->vendor, gpu->device);
            pci_dev_put(gpu);
            return -ENODEV;
        }
    } else {
        gpu = find_cmp30hx();
        if (!gpu) {
            pr_err("phy_gen2: no CMP 30HX (10de:2189) found on any bus\n");
            return -ENODEV;
        }
    }

    pr_info("phy_gen2: found CMP 30HX at %s\n", pci_name(gpu));

    /* Check if link is already at Gen2 - if so, nothing to do */
    {
        int cap_off = pci_find_capability(gpu, PCI_CAP_ID_EXP);
        u16 lnksta;
        if (cap_off) {
            pci_read_config_word(gpu, cap_off + PCIE_LNKSTA, &lnksta);
            u8 speed = lnksta & 0xF;
            if (speed == GEN2_SPEED) {
                pr_info("phy_gen2: link already at Gen2 (LnkSta=0x%04x), nothing to do\n", lnksta);
                pci_dev_put(gpu);
                return 0;
            }
            pr_info("phy_gen2: link at speed=%d, will inject + retrain\n", speed);
        }
    }

    /* Map BAR0 - works from ring 0 even with nvidia bound */
    bar0 = pci_iomap(gpu, 0, 0);
    if (!bar0) {
        pr_err("phy_gen2: pci_iomap(BAR0) failed, trying ioremap\n");
        bar0 = ioremap(pci_resource_start(gpu, 0), pci_resource_len(gpu, 0));
        if (!bar0) {
            pr_err("phy_gen2: ioremap(BAR0) also failed\n");
            pci_dev_put(gpu);
            return -ENOMEM;
        }
        pr_info("phy_gen2: BAR0 mapped via ioremap at %p\n", bar0);
    } else {
        pr_info("phy_gen2: BAR0 mapped via pci_iomap at %p\n", bar0);
    }

    /* Wait for nvidia init to complete */
    if (init_delay_ms > 0) {
        pr_info("phy_gen2: waiting %d ms for nvidia init...\n", init_delay_ms);
        msleep(init_delay_ms);
    }

    /* Inject PHY Gen2 configuration */
    ret = inject_phy_gen2(bar0);
    if (ret) {
        pr_err("phy_gen2: PHY injection failed (%d)\n", ret);
        pci_iounmap(gpu, bar0);
        pci_dev_put(gpu);
        return ret;
    }

    if (dry_run) {
        pr_info("phy_gen2: dry run complete, unloading\n");
        pci_iounmap(gpu, bar0);
        pci_dev_put(gpu);
        return 0;
    }

    /* Find root port (upstream bridge) */
    root = pci_upstream_bridge(gpu);
    if (root && root->hdr_type == PCI_HEADER_TYPE_BRIDGE) {
        pr_info("phy_gen2: root port %s found\n", pci_name(root));
    } else {
        root = NULL;
        pr_info("phy_gen2: no root port bridge (GPU on root complex)\n");
    }

    /* Retrain loop: alternate GPU and root port */
    for (attempt = 1; attempt <= max_attempts; attempt++) {
        struct pci_dev *target;

        if (root && (attempt % 2 == 1))
            target = root;
        else
            target = gpu;

        ret = retrain_link(target, attempt);
        if (ret == 0) {
            pr_info("phy_gen2: *** SUCCESS! Link at Gen2 (5.0 GT/s) after %d attempts ***\n",
                    attempt);
            pci_iounmap(gpu, bar0);
            pci_dev_put(gpu);
            return 0;
        }
    }

    pr_err("phy_gen2: FAILED to reach Gen2 after %d attempts\n", max_attempts);
    pci_iounmap(gpu, bar0);
    pci_dev_put(gpu);
    return -EIO;
}

static void __exit phy_exit(void)
{
    pr_info("phy_gen2: module unloaded\n");
}

module_init(phy_init);
module_exit(phy_exit);
MODULE_LICENSE("GPL");
MODULE_AUTHOR("OpenCode");
MODULE_DESCRIPTION("PHY Gen2 injector for NVIDIA CMP 30HX (TU116)");