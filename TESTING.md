# Testing

This document describes how to run the test suites and what each covers.

## Test suites

| Suite | Location | Requires hardware | Requires root |
|-------|----------|-------------------|---------------|
| Unit (pure logic) | `tests/unit/` | No | No |
| Installer | `tests/installer/` | No | No (flow tests: yes) |
| Build | `make` | Kernel headers | No |
| Physical / regression | `tests/regression/`, `tests/hardware/` | Yes (CMP 30HX) | Yes |

## 1. Unit tests (pure logic)

Test the hardware-independent functions in `include/phy_gen2_registers.h`:
speed/width decoding, LnkSta interpretation, BDF validation, parameter
validation, sequence construction, and rollback logic.

```bash
make test
```

Runs without a GPU or kernel module. Covers positive and negative cases and
boundary values.

## 2. Installer tests

Test `install.sh` with simulated commands and temporary sandboxes. Never
modifies the real system.

```bash
./tests/installer/run_tests.sh
```

Covers: dependencies present/missing, unknown distro, GPU absent/present/
multiple, Secure Boot enabled, paths with spaces, dry-run non-invasiveness,
and (as root) install idempotency.

## 3. Build test

```bash
make            # build against the running kernel
make clean
```

Must compile without errors. Warnings should be investigated, not hidden.

## 4. Static analysis

```bash
shellcheck *.sh tests/installer/*.sh   # shell linting
shfmt -d *.sh                          # shell formatting check
# kernel module:
make C=1                               # sparse (if available)
# checkpatch (kernel style):
scripts/checkpatch.pl --no-tree phy_gen2_injector.c 2>/dev/null || true
```

## 5. Physical / regression tests

These require a real CMP 30HX and **must be run outside CI**. Each case is
documented individually in `tests/hardware/`. Results must record the full
configuration (kernel, driver, link speed/width at both ends of the link).

### Regression matrix

| ID | Scenario | Expected result |
|----|----------|-----------------|
| R01 | No CMP connected | Clear error, no writes |
| R02 | One CMP at Gen1 | Detection + unlock possible |
| R03 | One CMP already at Gen2 | No-op, no unnecessary writes |
| R04 | Gen2 x4 link | Detects 5.0 GT/s and x4 |
| R05 | Gen2 x1 link | Detects Gen2 x1, does not claim x4 |
| R06 | RTX 2060 + CMP 30HX | Only modifies the selected CMP |
| R07 | Two CMP 30HX | Correct individual selection |
| R08 | Invalid BDF | Rejected before any write |
| R09 | Error during injection | Rollback + report |
| R10 | Unload module | Validated recovery of original state |
| R11 | Incompatible driver | Blocked or warned per matrix |
| R12 | New kernel | DKMS compiles or reports failure |
| R13 | Secure Boot active | Reports signing requirement |
| R14 | Repeated install | No duplicates |
| R15 | Uninstall | Removes only project components |
| R16 | Dry-run | Zero system modifications |
| R17 | Reboot | State and service coherent |
| R18 | Extended load | No unexpected PCIe errors |

### Physical test cases (Tarea 5.5)

1. CMP 30HX initially at Gen1.
2. CMP 30HX already at Gen2.
3. CMP 30HX on a physical x4 link.
4. CMP 30HX on a link physically limited to x1.
5. CMP 30HX alongside another NVIDIA GPU.
6. Multiple CMP 30HX.
7. Reboot with the service enabled.
8. Module unload.
9. Kernel change.
10. Induced injection failure and recovery.

**Rules:**
- Results are recorded with the full configuration.
- Speed and width are checked at **both ends** of the link.
- No unexpected PCIe errors are recorded.
- No effects on other GPUs.
- Tests not performed are marked **pending**, never as passed.

## Recording results

Create a result file per physical test run under `tests/hardware/results/`
with: date, kernel, driver, GPU BDF, link speed/width before and after, and
the outcome of each regression ID.
