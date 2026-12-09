# PHY Register Sequence (CMP 30HX / TU116)

This document records the exact BAR0 register sequence used by the Gen2
injection, the values written, and the read-back caveats discovered during
hardware testing.

> **Warning:** these are undocumented NVIDIA PHY registers. Values are taken
> from the validated `mmio_injector.c` reference implementation and verified
> on real hardware. Writing incorrect values can leave the GPU link unusable
> until reboot.

## BAR0 offsets

| Register | Offset | Access | Purpose |
|----------|--------|--------|---------|
| BOOT_0 | `0x00000000` | read | Chip identity (Turing = `0x16xxxxxx`) |
| PRIV_MISC_1 | `0x0008841C` | read/write | Private misc control |
| XVE_OVR | `0x0008872C` | read/write | XVE override |
| LINK_CONFIG_0 | `0x0008C040` | read/write | Link configuration |
| PL_LINK_RATE | `0x0008C1C0` | read/write | PHY link rate |
| CYA_0 | `0x0008C2C0` | read/write | CYA configuration |
| PHY_CAP | `0x00088084` | read/write (RMW) | PHY capability (low nibble = target speed) |
| PHY_CAP_AUX | `0x000880A4` | read/write | PHY cap auxiliary |
| PHY_CAP_AUX2 | `0x000880F0` | read/write | PHY cap auxiliary 2 |
| PHY_CTL2 | `0x000880A8` | read/write (RMW) | PHY control 2 (low nibble = target speed) |
| PHY_LANE0 | `0x0008C4B0` | read | Lane 0 state (verification) |

Highest offset accessed: `0x0008C4B0` + 4 = `0x0008C4B4`. BAR0 must be at
least this long (the CMP 30HX BAR0 is 16 MiB).

## Injection sequence (exact order)

| # | Register | Value written | Mode | Notes |
|---|----------|---------------|------|-------|
| 0 | PRIV_MISC_1 | `0xE0B42D00` | full | |
| 1 | XVE_OVR | `0x00000006` | full | |
| 2 | LINK_CONFIG_0 | `0x80085800` | full | |
| 3 | PL_LINK_RATE | `0x00240036` | full | bits [21:20] see caveat |
| 4 | CYA_0 | `0x068731B3` | full | |
| 5 | XVE_OVR | `0x00000006` | full | second write |
| 6 | PHY_CAP | `(orig & ~0xF) \| 2` | RMW nibble | target speed = Gen2 |
| 7 | PHY_CAP_AUX | `0x00000006` | full | |
| 8 | PHY_CAP_AUX2 | `0x00000006` | full | |
| 9 | PHY_CTL2 | `(orig & ~0xF) \| 2` | RMW nibble | target speed = Gen2 |

After the sequence, `PHY_LANE0` is read for verification:
- `0x50000000` → Gen2
- `0x25000000` → Gen1

## Read-back caveats

These were discovered by direct hardware probing on the tested stepping
(`BOOT_0 = 0x168000a1`, Debian 13, kernel 6.12). Each caveat is handled by an
`ignore_mask` in the sequence table so the sequence is not falsely aborted.

### PL_LINK_RATE bits [21:20]

Writing `0x00240036` to `PL_LINK_RATE` reads back as `0x00140036`:

- bit 21 clears
- bit 20 sets

This is consistent with a **strobe/status pair** rather than a plain storage
register. The full value is still written, but bits [21:20] are **excluded from
read-back verification** (`ignore_mask = 0x00300000`).

### PHY_CAP_AUX2 bits [31:2] — only bits [1:0] writable

Hardware probe results on `PHY_CAP_AUX2` (offset `0x000880F0`):

| Write      | Read-back  |
|------------|------------|
| `0x00000006` | `0x00000002` |
| `0x00000000` | `0x00000000` |
| `0xFFFFFFFF` | `0x00000003` |

**Only bits [1:0] are writable.** Bits [31:2] are not implemented: writing them
has no effect. The injection writes `0x00000006`, which sets bit 1 (the
effective Gen2-enable bit); bit 2 is ignored. The write **is effective**, but
the read-back of the non-existent bits differs, so bits [31:2] are **excluded
from read-back verification** (`ignore_mask = 0xFFFFFFFC`).

### PHY_CAP and PHY_CAP_AUX — write-1-to-set / latching (NOT restorable)

Hardware probe results (with `XVE_OVR = 0x6` set, which unlocks these
registers):

- `PHY_CAP_AUX`: writing `0x6` sets bits 1+2 (read-back `0x6`). Writing the
  original `0x2` afterwards does **not** clear bit 2 (read-back stays `0x6`).
  Writing `0x0` also does not clear it.
- `PHY_CAP`: the low speed nibble **latches**. Going 1→2 works, but 2→1 does
  not (read-back stays nibble 2).

**Consequence:** these two registers **cannot be restored to their original
value** by a rollback write. Once the Gen2 values are written, they stay until
a power cycle / reboot. The rollback will report them as "not restored" — this
is a **hardware limitation, not a bug**. See `SECURITY.md` and the
`restore_on_exit` parameter.

### PHY_CTL2 — writable, but bit 16 behaves unexpectedly on restore

`PHY_CTL2` (offset `0x000880A8`) is normally writable: the injection sets the
low nibble to 2, and a rollback write of the original value restores it.
However, during one observed `rmmod` rollback, writing the original `0x1`
read back as `0x00010001` (bit 16 set). The meaning of bit 16 is undocumented;
it may be a status bit or a latching control. This caused a partial-restore
report. Treat `PHY_CTL2` restoration as best-effort.

**The PCIe retrain is the ultimate check** that the link actually reached
Gen2 — not the register read-back.

## Rollback order

On failure, the module restores the registers that were actually written, in
**reverse** snapshot order:

```
PHY_CTL2 → PHY_CAP_AUX2 → PHY_CAP_AUX → PHY_CAP → CYA_0 →
PL_LINK_RATE → LINK_CONFIG_0 → XVE_OVR → PRIV_MISC_1
```

Only registers in the `written_regs` bitmask are restored. Each restoration is
verified by read-back. Registers that were never written are not touched.

## PCIe config space

| Register | Offset (from PCIe cap) | Use |
|----------|------------------------|-----|
| LnkCap | `0x0C` | Link capability (max speed/width) |
| LnkCtl | `0x10` | Link control (bit 5 = retrain) |
| LnkSta | `0x12` | Link status (current speed/width) |

Retrain: read LnkCtl, clear bit 5, wait 300 ms, re-read, set bit 5, wait
2200 ms, read LnkSta. All config accesses are checked for errors. Other LnkCtl
bits are preserved (read-modify-write of a single bit).

## Source of these values

The sequence is taken from the validated `mmio_injector.c` reference
implementation referenced in the project credits. The read-back caveat for
PL_LINK_RATE was discovered during v2.0 hardware testing on Debian 13
(kernel 6.12, TU116 `BOOT_0=0x168000a1`).
