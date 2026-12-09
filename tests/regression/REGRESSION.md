# Regression Tests (R01-R18)

These tests map to the mandatory regression matrix in the project plan. Most
require a real CMP 30HX and must be run **outside CI**. Each test is executed
manually and the result recorded in `../hardware/results/`.

## How to run

1. Set up the hardware according to the scenario.
2. Run the test steps.
3. Record the outcome (PASS/FAIL/PENDING) with the full configuration
   (kernel, driver, BDF, link speed/width at both ends).
4. Never mark a test as PASS if it was not actually performed.

## Test matrix

### R01 — No CMP connected
**Setup:** machine without a CMP 30HX.
**Steps:** `./detect.sh`; load the module manually.
**Expected:** clear error ("no CMP 30HX found"), no writes, module refuses to
load or exits cleanly.
**Result:** PENDING

### R02 — One CMP at Gen1
**Setup:** CMP 30HX linked at Gen1 (2.5 GT/s).
**Steps:** `./detect.sh`; run the injection.
**Expected:** detection works; unlock is possible; link reaches Gen2 if the
physical configuration allows.
**Result:** PENDING

### R03 — One CMP already at Gen2
**Setup:** CMP 30HX already linked at Gen2.
**Steps:** load the module.
**Expected:** no-op ("link already at Gen2, nothing to do"), no unnecessary
writes.
**Result:** PENDING

### R04 — Gen2 x4 link
**Setup:** CMP 30HX on a physical x4 link, unlocked to Gen2.
**Steps:** `./diagnose.sh`.
**Expected:** reports 5.0 GT/s and x4 (speed and width decoded separately).
**Result:** PENDING

### R05 — Gen2 x1 link
**Setup:** CMP 30HX on a link physically limited to x1, unlocked to Gen2.
**Steps:** `./diagnose.sh`.
**Expected:** reports Gen2 x1; does NOT claim x4.
**Result:** PENDING

### R06 — RTX 2060 + CMP 30HX
**Setup:** a second NVIDIA GPU (e.g. RTX 2060) plus the CMP 30HX.
**Steps:** run the injection targeting the CMP.
**Expected:** only the CMP is modified; the RTX 2060 link is untouched.
**Result:** PENDING

### R07 — Two CMP 30HX
**Setup:** two CMP 30HX cards.
**Steps:** load the module without `cmp_bdf`; then with an explicit `cmp_bdf`.
**Expected:** without `cmp_bdf`, the module refuses to guess and lists both
BDFs; with `cmp_bdf`, only the selected card is modified.
**Result:** PENDING

### R08 — Invalid BDF
**Setup:** any system with a CMP.
**Steps:** `insmod phy_gen2_injector.ko cmp_bdf=invalid` and
`cmp_bdf=0000:99:99.9`.
**Expected:** rejected before any write, clear error message.
**Result:** PENDING

### R09 — Error during injection
**Setup:** any system with a CMP.
**Steps:** induce a failure (e.g. invalid register value via a test build, or
pull the card mid-sequence in a controlled lab).
**Expected:** rollback activates, restores written registers, reports
complete/partial recovery.
**Result:** PENDING

### R10 — Unload module
**Setup:** CMP successfully unlocked to Gen2, module loaded.
**Steps:** `rmmod phy_gen2_injector`.
**Expected:** with the default `restore_on_exit=0`, the module unloads cleanly
without touching the PHY (card keeps Gen2); resources released; no leaked PCI
references. With `restore_on_exit=1` explicitly set, restoration is
best-effort: latching registers (`PHY_CAP`/`PHY_CAP_AUX`) cannot be cleared
and a partial rollback may drop the card off the bus (reboot required).
**Result:** PENDING

### R11 — Incompatible driver
**Setup:** driver version outside the tested matrix.
**Steps:** run the installer.
**Expected:** installer warns (untested) or blocks (incompatible) per
`COMPATIBILITY.md`.
**Result:** PENDING

### R12 — New kernel
**Setup:** a kernel not previously used.
**Steps:** reboot into it; check DKMS.
**Expected:** DKMS recompiles the module, or reports a clear failure.
**Result:** PENDING

### R13 — Secure Boot active
**Setup:** machine with Secure Boot enabled.
**Steps:** run the installer; try to load the module.
**Expected:** installer reports that the module needs MOK signing; does not
auto-disable Secure Boot.
**Result:** PENDING

### R14 — Repeated install
**Setup:** any system.
**Steps:** run `install.sh` twice.
**Expected:** no duplicated services, DKMS entries, or files.
**Result:** PENDING

### R15 — Uninstall
**Setup:** system with the project installed.
**Steps:** run `install.sh --uninstall`.
**Expected:** only project components removed; unrelated files untouched;
errors reported.
**Result:** PENDING

### R16 — Dry-run
**Setup:** any system.
**Steps:** run `install.sh --dry-run`; snapshot the filesystem before/after.
**Expected:** zero system modifications.
**Result:** PENDING

### R17 — Reboot
**Setup:** system with the service enabled and the card unlocked.
**Steps:** reboot.
**Expected:** after boot, the service runs, the link is at Gen2, state is
coherent.
**Result:** PENDING

### R18 — Extended load
**Setup:** CMP under sustained load.
**Steps:** run a workload for an extended period; monitor `dmesg` for PCIe/AER
errors.
**Expected:** no unexpected PCIe errors.
**Result:** PENDING
