# Architecture

## Overview

The CMP 30HX PCIe Gen2 unlock reprograms the GPU's PHY (physical layer) to
Gen2 after the nvidia driver has initialized, then triggers a PCIe retrain to
bring the link to 5.0 GT/s. The nvidia GSP firmware forces Gen1 during init;
this project overrides that at the PHY level.

```
┌─────────────────────────────────────────────────────────────┐
│  userspace                                                   │
│                                                              │
│  install.sh ──► DKMS ──► builds phy_gen2_injector.ko         │
│  detect.sh / diagnose.sh (read-only diagnostics)             │
│  systemd service + udev rule (auto-load)                     │
└──────────────────────────┬──────────────────────────────────┘
                           │ modprobe / insmod
┌──────────────────────────▼──────────────────────────────────┐
│  kernel: phy_gen2_injector.ko                                │
│                                                              │
│  1. find CMP 30HX (multi-domain, or explicit cmp_bdf)        │
│  2. validate device (vid/did, Turing, BAR0, PCIe cap)       │
│  3. pci_enable_device()                                      │
│  4. map BAR0 (pci_iomap, fallback ioremap; tracked)          │
│  5. snapshot 9 PHY registers + LnkCtl                        │
│  6. inject Gen2 PHY sequence (per-write verification)        │
│  7. retrain loop (GPU + root port, checked config access)    │
│  8. on failure: rollback (restore written registers)         │
│  9. on rmmod: optional restore (restore_on_exit, default OFF)│
└──────────────────────────┬──────────────────────────────────┘
                           │ MMIO (BAR0) + PCIe config space
┌──────────────────────────▼──────────────────────────────────┐
│  hardware: CMP 30HX (TU116) @ BAR0                           │
└─────────────────────────────────────────────────────────────┘
```

## Components

### `phy_gen2_injector.c` (kernel module)

The core. See the inline comments and `docs/REGISTER_SEQUENCE.md` for the
exact register sequence. Key design points:

- **Pure logic is separated** into `include/phy_gen2_registers.h` so it can
  be unit-tested from userspace without a GPU.
- **State machine**: the module tracks whether it modified registers
  (`modified`), whether a snapshot is valid (`snap_valid`), and which
  registers were written (`written_regs` bitmask). This drives rollback and
  restore-on-exit correctly.
- **Mapping abstraction**: `phy_map_bar0()` / `phy_unmap_bar0()` remember
  whether the mapping came from `pci_iomap()` or `ioremap()` and unmap with
  the correct function.

### `include/phy_gen2_registers.h` (pure logic)

Register offsets, the injection sequence table, and pure helper functions
(speed/width decoding, BDF parsing, parameter validation, write computation,
verification with ignore-mask). No kernel dependencies beyond basic types.

### `install.sh` / `uninstall.sh`

Installer and uninstaller. v2.0 is idempotent, has a non-invasive `--dry-run`,
separates dependency detection from installation, checks a compatibility
matrix and Secure Boot, and reports every uninstall error.

### `detect.sh` / `diagnose.sh`

Read-only diagnostics. `detect.sh` gives a quick per-card status;
`diagnose.sh` produces a full report (optionally JSON).

### systemd service + udev rule

- The **service** runs at boot: waits for nvidia, then loads the module.
- The **udev rule** loads the module on hotplug (card appearing later).

## Data flow for a single injection

1. `phy_init()` validates parameters, finds the device, validates it.
2. If the link is already Gen2 → no-op, exit.
3. Enable + map BAR0, wait `init_delay_ms`.
4. `phy_snapshot_save()` reads all 9 registers + LnkCtl. Failure → abort.
5. If `dry_run` → report and exit (no writes).
6. `phy_inject()` writes the sequence with per-write verification.
7. `phy_retrain()` loops (GPU + root port) until Gen2 or attempts exhausted.
8. Success → module stays loaded (mapping + reference held for rmmod).
   Failure → `phy_rollback()` restores written registers.

## Recovery paths

| Situation | Recovery |
|-----------|----------|
| Write/verify fails mid-sequence | Rollback restores written registers, verifies, reports |
| Retrain never reaches Gen2 | Rollback restores written registers |
| `rmmod` after successful injection | `restore_on_exit` (default OFF) can restore original PHY state; latching registers cannot be cleared — reboot is the reliable recovery |
| Snapshot save fails | Injection never starts (no writes) |

## See also

- `docs/REGISTER_SEQUENCE.md` — exact PHY register sequence
- `SECURITY.md` — BAR0 risks and safety mechanisms
- `TESTING.md` — how to test (unit, installer, physical)
- `COMPATIBILITY.md` — verified driver/kernel combinations
