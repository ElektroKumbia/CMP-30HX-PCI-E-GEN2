# Changelog

All notable changes to this project are documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [2.0.0] - unreleased (release candidate)

### Added
- **Register snapshots** before any PHY write: all 9 modified registers
  (PRIV_MISC_1, XVE_OVR, LINK_CONFIG_0, PL_LINK_RATE, CYA_0, PHY_CAP,
  PHY_CAP_AUX, PHY_CAP_AUX2, PHY_CTL2) plus LnkCtl are saved as a recovery
  point. Injection never starts if the snapshot cannot be saved.
- **Automatic rollback**: any write/verify/retrain failure stops the
  sequence and restores only the registers that were actually written, in
  reverse order, verifying each restoration. Reports complete vs partial
  recovery.
- **Optional restore on rmmod** (`restore_on_exit`, default OFF): the module
  can restore the original PHY state when unloaded, if it had modified
  registers and a valid snapshot exists. This is best-effort and LIMITED:
  `PHY_CAP` and `PHY_CAP_AUX` are write-1-to-set / latching and cannot be
  cleared, and a partial rollback can drop the card off the PCIe bus. A
  reboot is the reliable recovery path to Gen1 (PHY registers are volatile).
- **Multi-domain PCI detection**: the module now finds the CMP 30HX across
  all PCI domains (not just domain 0) using the standard device iterator.
- **Explicit multi-card handling**: if more than one CMP 30HX is present and
  no `cmp_bdf` is given, the module refuses to guess and lists the candidates.
- **Device self-enable**: the module calls `pci_enable_device()` itself
  (v1.1 relied entirely on the nvidia driver having enabled the device).
- **Strict parameter validation**: `init_delay_ms` (0-60000), `max_attempts`
  (1-20), `dry_run` (0/1) and `cmp_bdf` (strict `DDDD:BB:DD.F` parsing) are
  validated with documented limits.
- **Speed/width separation**: LnkCap vs LnkSta are decoded and reported
  separately (Gen1/2/3/4/5, x1..x32); the module never confuses speed with
  width.
- **BAR0 mapping abstraction**: a single unmap path uses the correct
  function (`pci_iounmap` vs `iounmap`) based on how the mapping was made;
  BAR0 length is validated before any MMIO access.
- **`strict_bar0` module parameter**: optionally refuse to write while the
  nvidia driver is bound (MMIO access is not coordinated with nvidia).
- **`diagnose.sh`**: read-only diagnostic tool with `--json` structured
  output (system, GPU, link, driver, module, DKMS, service, Secure Boot,
  dmesg errors).
- **Installer test suite** (`tests/installer/`): simulated commands and
  temporary sandboxes; never modifies the real system.
- **Unit tests** (`tests/unit/`): pure-logic tests (speed/width decoding,
  BDF parsing, parameter validation, sequence construction, rollback logic)
  that run without a GPU.
- **Pure-logic header** (`include/phy_gen2_registers.h`): register map and
  helpers shared by the kernel module and the userspace tests.
- Documentation: `ARCHITECTURE.md`, `SECURITY.md`, `TESTING.md`,
  `COMPATIBILITY.md`, `CONTRIBUTING.md`, `docs/REGISTER_SEQUENCE.md`.
- GitHub Actions workflows: build, lint (shellcheck/shfmt), tests.

### Changed
- **Installer rewritten (v2.0)**:
  - `--dry-run` is fully non-invasive and reports the complete plan
    (missing packages, files, DKMS entry, service, commands).
  - Idempotent: safe to re-run, detects previous installs, no duplicates.
  - Dependency detection separated from installation (explicit approval).
  - Driver/kernel compatibility matrix (tested / untested / incompatible).
  - Secure Boot detection with MOK guidance (never auto-disables).
  - Uninstall removes only project files and reports every error
    (no blanket `|| true`).
- **`detect.sh` rewritten**: handles multiple CMP cards (any domain),
  distinguishes installed / loaded / actual negotiated link per card, and
  never claims "all OK" just because the module is in `lsmod`.
- Kernel module hardened: checked PCIe config accesses, per-write
  verification, reference-count correctness (root port reference released),
  no fixed BDF.

### Fixed
- **PL_LINK_RATE read-back**: bits [21:20] do not read back as written on
  the tested TU116 stepping (write `0x00240036` reads `0x00140036`). The
  value is still written, but these bits are excluded from read-back
  verification so the sequence is not falsely aborted. The PCIe retrain is
  the ultimate link check.
- **Device not enabled**: v1.1 never called `pci_enable_device()`, so MMIO
  reads returned all-ones when no driver had bound the device. Fixed.
- **Root port reference leak**: `pci_upstream_bridge()` reference is now
  released.
- **Wrong unmap function**: BAR0 mapped via `ioremap()` was unmapped with
  `pci_iounmap()` (and vice versa). Fixed with a tracked mapping type.
- **Domain-0-only scan**: auto-detection now covers all PCI domains.

### Known limitations
- MMIO access while the nvidia driver is bound is **not coordinated** with
  the driver. See `SECURITY.md`.
- Restoration on `rmmod` is best-effort; the link may need a retrain or
  reboot to fully settle back to Gen1.
- Physical Gen2 testing is hardware-dependent; see `TESTING.md` and
  `COMPATIBILITY.md` for what has actually been verified.

## [1.1] - previous release
- Trilingual docs (EN/ES/VI), auto-distro install, clean uninstall.
- Auto-scan CMP 30HX by device ID instead of hardcoded BDF.
- udev rule for hotplug + card-aware helper script.
