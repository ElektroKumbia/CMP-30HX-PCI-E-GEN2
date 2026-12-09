# Compatibility Matrix

This document lists which driver/kernel combinations have been **actually
verified** by this project. Combinations that have not been tested are
explicitly marked as such — a higher driver version does **not** imply
compatibility.

## Legend

- **Tested (build)**: the v2.0 module compiles cleanly against this kernel.
- **Tested (physical)**: the full Gen2 unlock was exercised on real hardware
  with this combination.
- **Untested**: no verification performed. Proceed with caution.
- **Incompatible**: a real failure was found. Writes are blocked.

## Kernel modules

| Kernel | Distro | Build | Physical | Notes |
|--------|--------|-------|----------|-------|
| 6.12.x | Debian 13 (trixie) | ✅ tested | ⏳ pending | Primary test target (c3po). v1.1 was physically used here. |
| 7.3.x | Nobara / Fedora | ✅ tested | ⏳ pending | v1.1 was physically used here. |
| 6.x (other) | any | untested | untested | Not claimed compatible. |
| < 6.0 | any | untested | untested | Not claimed compatible. |

## NVIDIA driver

| Driver | Status | Notes |
|--------|--------|-------|
| 620.x | target | The GSP firmware generation this project targets. |
| other | untested | The module works with or without nvidia loaded, but only 620.x is claimed. |

## Hardware

| Component | Status | Notes |
|-----------|--------|-------|
| CMP 30HX (TU116, `10de:2189`) | target | The only supported device. |
| Other NVIDIA GPUs | unsupported | The module refuses to touch any other device. |

## How compatibility is checked by the installer

`install.sh` runs `check_compatibility()`:

- Kernel `6.12.*` or `7.3.*` → **tested**
- Any other kernel → **untested** (warning, installation proceeds)
- No combination is currently marked **incompatible** (no real failure found
  yet). If one is discovered, writes will be blocked for it by default.

## Verifying a new combination

To verify a new kernel/driver combination:

1. Build: `make` against the target kernel headers.
2. Unit tests: `make test` (no hardware required).
3. Physical test: follow `TESTING.md` cases R01-R18 on real hardware.
4. Record the result here (build + physical columns).

Until step 3 is done, a combination stays **untested (physical)**.
