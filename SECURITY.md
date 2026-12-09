# Security & Safety

This document describes the safety mechanisms of the PHY Gen2 injector and
the residual risks that users must understand before using it.

## Threat model

The CMP 30HX Gen2 unlock reprograms **PHY registers over BAR0 (MMIO)** and
triggers a **PCIe link retrain**. These are low-level hardware operations.
A bug can:

- Leave the GPU link in an unusable state (requires reboot).
- Write incorrect values to PHY registers (recovered by rollback, but a
  partial failure is possible).
- Interfere with other devices on the same PCIe root port (the module only
  touches the selected CMP and its upstream root port).

The module is designed so that **every modification has a defined, verifiable
recovery path**.

## Safety mechanisms

### 1. Register snapshots (recovery point)

Before writing anything, the module saves the original value of every
register the injection sequence modifies:

- `PRIV_MISC_1`, `XVE_OVR`, `LINK_CONFIG_0`, `PL_LINK_RATE`, `CYA_0`,
  `PHY_CAP`, `PHY_CAP_AUX`, `PHY_CAP_AUX2`, `PHY_CTL2`
- Plus `LnkCtl` (PCIe link control) for reference.

**If the snapshot cannot be saved, injection does not start.** No register is
written without a recorded original value.

### 2. Automatic rollback

If any write, verification, or retrain fails:

1. The sequence stops immediately.
2. The exact failure point is logged.
3. Only the registers that were **actually written** are restored, in reverse
   order.
4. Each restoration is verified by read-back.
5. The log reports whether recovery was **complete or partial**, naming any
   register that could not be restored.

Registers that were never written are **not touched** during recovery.

### 3. Restore on module unload (`rmmod`) — LIMITED, see caveat

With `restore_on_exit=1`, unloading the module attempts to restore the
original PHY state (if the module had modified registers and a valid snapshot
exists). This is **best-effort and has real hardware limitations**:

- **`PHY_CAP` and `PHY_CAP_AUX` are write-1-to-set / latching.** Once the Gen2
  values are written, they **cannot be cleared** by a rollback write. Hardware
  probing confirmed that writing the original value does not restore it. These
  two registers stay at their Gen2 values until a **power cycle / reboot**.
- **`PHY_CTL2` bit 16** behaves unexpectedly on restore in at least one
  observed case (writing the original value read back with bit 16 set). Its
  meaning is undocumented; restoration is best-effort.
- The **link may drop** during the rollback write and may not come back without
  a retrain or reboot. In one observed case the card dropped off the PCIe bus
  entirely after a partial rollback and required a reboot to recover.

**Because of these limitations, `restore_on_exit` defaults to `0`** (do not
restore on unload). The card keeps its Gen2 configuration after `rmmod`. The
supported recovery path to Gen1 is a **reboot** (the PHY registers are volatile
and the nvidia driver re-initializes the link to Gen1).

If you explicitly set `restore_on_exit=1`, understand that:

- The rollback may report "partial" or "incomplete" restoration — this is
  expected for the latching registers, not a software bug.
- A partial rollback can leave the link down or the card off the bus.
- A reboot is the reliable way to return to the original Gen1 state.

### 4. Device validation

Before any write, the module verifies:

- Vendor/device ID (`10de:2189`).
- Turing chip identity (`BOOT_0` upper byte `0x16`).
- BAR0 is a valid memory region of sufficient length.
- PCIe capability exists.

No write is ever performed on a non-matching device.

### 5. Explicit device selection

- With multiple CMP 30HX cards present and no `cmp_bdf`, the module **refuses
  to guess** and lists the candidates.
- An explicit `cmp_bdf=DDDD:BB:DD.F` modifies only that device.

## Residual risks

### BAR0 access while the nvidia driver is bound

**This is the most important risk to understand.**

The module maps BAR0 with `pci_iomap()` and performs MMIO reads/writes. This
works from ring 0 even when the nvidia driver is bound to the device. However:

- **`pci_iomap()` succeeding is NOT proof that access is safe.** It only means
  the mapping was created.
- The nvidia driver may be performing its own MMIO operations concurrently.
- The module does **not** coordinate with the nvidia driver. There is no lock
  shared between them.

**Mitigations in the module:**

- Injection happens once, after `init_delay_ms` (default 3000 ms) to let nvidia
  initialization settle.
- The write sequence is short and atomic from the module's perspective.
- The module performs no concurrent MMIO operations of its own.

**`strict_bar0=1` option:** set this module parameter to **refuse to write**
if the nvidia driver is bound to the device. This is the conservative choice
for users who want zero risk of concurrent MMIO. The trade-off is that the
Gen2 unlock will not run (which is its purpose).

**Recommendation:** the intended use case is to run the injection after nvidia
has initialized. The residual risk of concurrent MMIO is accepted by the
project, but users who require strict safety should use `strict_bar0=1` or run
the injection with nvidia unloaded.

### No brute-force / force mechanisms

The module does **not** attempt to bypass device ownership, reset the device
out from under a bound driver, or force access in any way that could corrupt
state. If it cannot safely access the device, it aborts.

### PCIe retrain

Triggering a retrain can briefly drop the link. On a system where the CMP is
the only GPU and the display is connected to it, this could blank the screen
temporarily. The CMP 30HX has no display output, so this is not an issue for
the target hardware, but users should be aware.

## Reporting security issues

Please report security issues privately (see `CONTRIBUTING.md`). Do not open
a public issue for a vulnerability before it is fixed.
