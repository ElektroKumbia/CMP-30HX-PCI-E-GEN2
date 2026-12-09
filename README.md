# CMP 30HX PCIe Gen2 Unlock

[![License: MIT](https://img.shields.io/badge/License-MIT-yellow.svg)](https://opensource.org/licenses/MIT)
[![Platform](https://img.shields.io/badge/Platform-Linux-blue.svg)](https://kernel.org)
[![GPU](https://img.shields.io/badge/GPU-NVIDIA%20CMP%2030HX-green.svg)](https://nvidia.com)
[![PCIe](https://img.shields.io/badge/PCIe-Gen2%20x4%20(5.0%20GT%2Fs)-orange.svg)](https://pcisig.com)

**Unlock PCIe Gen2 (5.0 GT/s) on NVIDIA CMP 30HX (TU116) for Linux**

> **Credits**: Based on work by [NGUYEN THAI HOC (@ngthaihoc)](https://github.com/ngthaihoc/CMP30HXmodtoGEN2) and the open-source community. See [CREDITS.md](CREDITS.md) for full attributions.

**Language**: [English](README.md) | [Español](README.es.md) | [Tiếng Việt](README.vi.md)

## Documentation

| Document | Purpose |
|----------|---------|
| [ARCHITECTURE.md](ARCHITECTURE.md) | Design, components, data flow, recovery paths |
| [SECURITY.md](SECURITY.md) | Safety mechanisms and residual risks (BAR0) |
| [COMPATIBILITY.md](COMPATIBILITY.md) | Verified driver/kernel matrix |
| [TESTING.md](TESTING.md) | How to run unit/installer/physical tests |
| [CHANGELOG.md](CHANGELOG.md) | Full v2.0 change list |
| [CONTRIBUTING.md](CONTRIBUTING.md) | Development rules and style |
| [docs/REGISTER_SEQUENCE.md](docs/REGISTER_SEQUENCE.md) | Exact PHY register sequence + caveats |

## Description

This project contains a kernel module `phy_gen2_injector.ko` that unlocks PCIe Gen2 (5.0 GT/s x4) on the NVIDIA CMP 30HX (TU116) GPU, doubling PCIe bandwidth from 2.5 GT/s to 5.0 GT/s.

## Problem

The CMP 30HX is capable of operating at PCIe Gen2 x4 (5.0 GT/s), but the nvidia driver's GSP firmware forces it to Gen1 (2.5 GT/s) during initialization. No module parameter prevents this:

- `EnablePCIeGen3=1`: Not implemented in the open module
- `EnableGpuFirmware=0`: Resets to Gen1 anyway
- Userspace re-injection: BAR0 blocked (`mmap: Invalid argument`)

## Solution

This kernel module:

1. **Finds the CMP 30HX by device ID** (`10de:2189`) on any bus — works regardless of BDF
2. **Maps BAR0** via `pci_iomap()` from ring 0 (works with nvidia bound)
3. **Injects Gen2 PHY registers** in the exact proven order
4. **Triggers PCIe retrain** alternating between GPU and root port
5. **Link rises to Gen2** (5.0 GT/s) and holds

### Key finding

The BAR0 block is only at userspace level (sysfs `resource0`). A kernel module in ring 0 can map BAR0 via `pci_iomap()` even when nvidia is bound — the PCI subsystem allows it.

## Features

- ✅ **No nvidia driver modification** - No patches or recompilation needed
- ✅ **No kernel modification** - Standard kernel module
- ✅ **Auto BDF detection** - Finds CMP 30HX by device ID across **all PCI domains**, works in any slot
- ✅ **Automatic rebuild** - DKMS integration
- ✅ **Automatic activation** - systemd service at boot + udev hotplug rule
- ✅ **Smart detection** - If link is already Gen2, does nothing
- ✅ **Dry-run mode** - For diagnosis without writing
- ✅ **Register snapshots** - Original PHY state saved before any write (recovery point)
- ✅ **Automatic rollback** - Any failure restores only the registers that were written, verified
- ✅ **Optional restore on unload** - `restore_on_exit` (default OFF): `PHY_CAP`/`PHY_CAP_AUX` are write-1-to-set and cannot be cleared; a reboot is the reliable recovery path (see SECURITY.md)
- ✅ **Multi-card safe** - Refuses to guess when several CMPs are present; explicit `cmp_bdf` selects one
- ✅ **Device self-enable** - Calls `pci_enable_device()` itself (no reliance on nvidia)
- ✅ **Strict validation** - Parameters, BDF, BAR0 length, chip identity all checked
- ✅ **Auto prerequisite install** - Detects and installs headers/dkms/gcc (with approval)
- ✅ **Idempotent installer** - Safe to re-run; non-invasive `--dry-run`
- ✅ **Diagnostics** - `detect.sh` (quick) and `diagnose.sh` (full, `--json`)
- ✅ **Debian and Nobara support** - Tested on both distros

See [CHANGELOG.md](CHANGELOG.md) for the full v2.0 change list and
[ARCHITECTURE.md](ARCHITECTURE.md) / [SECURITY.md](SECURITY.md) for design and
safety details.

## Requirements

- Linux kernel 6.x+ (tested on 6.12 and 7.3)
- nvidia driver 620.x+ (open kernel module)
- NVIDIA CMP 30HX GPU (PCI ID: 10de:2189)
- Kernel headers installed (installer installs them automatically)
- gcc and make (installer installs them automatically)

## Installation

### Quick install (recommended)

```bash
cd "CMP 30HX PCI-E GEN2"
sudo ./install.sh
```

The script:
1. Detects your distribution (Debian/Ubuntu, Fedora/Nobara, Arch)
2. Checks and installs prerequisites automatically
3. Builds the module
4. Installs via DKMS for automatic rebuild on kernel updates
5. Creates and enables the systemd service
6. Loads the module and verifies Gen2 is active

### Installer options

```bash
sudo ./install.sh              # Full installation
sudo ./install.sh --dry-run    # Check prerequisites only
sudo ./install.sh --uninstall  # Full uninstallation
sudo ./install.sh --yes        # Auto-answer yes to all prompts
```

### Manual installation

```bash
# Build (in a space-free directory)
mkdir /tmp/build && cp phy_gen2_injector.c Makefile /tmp/build/ && cd /tmp/build
make

# Copy module
sudo cp phy_gen2_injector.ko /lib/modules/$(uname -r)/updates/dkms/
sudo depmod -a

# Load
sudo insmod phy_gen2_injector.ko
```

### Verification

```bash
# Check current status
./detect.sh

# Check PCIe link (dynamic BDF)
BDF=$(lspci -d 10de:2189 -D | awk '{print $1}' | head -1)
cat /sys/bus/pci/devices/${BDF}/current_link_speed
# Should show: 5.0 GT/s PCIe

# View service logs
journalctl -u phy-gen2-injector -f
```

## Usage

### Check status

```bash
# Check PCIe link
BDF=$(lspci -d 10de:2189 -D | awk '{print $1}' | head -1)
cat /sys/bus/pci/devices/${BDF}/current_link_speed
cat /sys/bus/pci/devices/${BDF}/current_link_width

# Check service status
systemctl status phy-gen2-injector

# View logs
journalctl -u phy-gen2-injector -f
dmesg | grep phy_gen2
```

### Run manually

```bash
sudo systemctl start phy-gen2-injector
```

### Module parameters

```bash
# View available parameters
modinfo phy_gen2_injector

# Load with custom parameters
sudo insmod phy_gen2_injector.ko init_delay_ms=5000 max_attempts=10

# Force specific BDF (if multiple NVIDIA GPUs)
sudo insmod phy_gen2_injector.ko cmp_bdf="0000:02:00.0"
```

Parameters:
- `init_delay_ms`: Delay before injection, 0-60000 (default: 3000)
- `max_attempts`: Max retrain attempts, 1-20 (default: 6)
- `dry_run`: Read-only, no writes, 0/1 (default: 0)
- `cmp_bdf`: Explicit BDF of the CMP 30HX, format `DDDD:BB:DD.F` (default: empty = auto-detect across all domains)
- `restore_on_exit`: Attempt to restore original PHY registers on `rmmod`, 0/1 (default: 0 = do not restore; `PHY_CAP`/`PHY_CAP_AUX` are write-1-to-set and cannot be cleared, and a partial rollback can drop the card off the bus — a reboot is the reliable recovery path. See SECURITY.md)
- `strict_bar0`: Refuse to write if the nvidia driver is bound, 0/1 (default: 0)

> **Note:** with multiple CMP 30HX cards present and no `cmp_bdf`, the module
> refuses to guess and lists the candidates. Set `cmp_bdf` to select one.

## Supported distributions

### Debian (tested)
- Debian 13 (trixie)
- Kernel 6.12.x
- nvidia driver 620.x+

### Nobara Linux (tested)
- Nobara (Fedora-based)
- Kernel 7.x
- nvidia driver 620.x+

### Other distributions
The module should work on any distribution with:
- Kernel 6.x+
- nvidia open module 620.x+
- DKMS available (optional but recommended)

## Troubleshooting

### Module doesn't compile

Check that kernel headers are installed:
```bash
# Debian/Ubuntu
sudo apt install linux-headers-$(uname -r)

# Fedora/Nobara
sudo dnf install kernel-devel-$(uname -r)

# Arch
sudo pacman -S linux-headers
```

### Link doesn't rise to Gen2

1. Verify the GPU is detected:
   ```bash
   lspci -d 10de:2189
   ```

2. Verify nvidia is loaded:
   ```bash
   lsmod | grep nvidia
   ```

3. Check logs:
   ```bash
   journalctl -u phy-gen2-injector -n 50
   dmesg | grep phy_gen2
   ```

4. Run in dry-run mode for diagnosis:
   ```bash
   sudo insmod phy_gen2_injector.ko dry_run=1
   dmesg | tail -20
   ```

5. If multiple NVIDIA GPUs and auto-scan fails:
   ```bash
   # Find the CMP 30HX BDF
   lspci -d 10de:2189 -D
   
   # Load with explicit BDF
   sudo insmod phy_gen2_injector.ko cmp_bdf="0000:02:00.0"
   ```

### Service doesn't run at boot

```bash
# Check if enabled
systemctl is-enabled phy-gen2-injector

# Enable if needed
sudo systemctl enable phy-gen2-injector

# Check boot logs
journalctl -u phy-gen2-injector -b
```

### Secure Boot enabled

If Secure Boot is active, the module won't load without signing:
```bash
# Check state
mokutil --sb-state

# If active, sign with MOK
sudo /usr/src/linux-headers-$(uname -r)/scripts/sign-file sha256 \
  /var/lib/dkms/mok.key /var/lib/dkms/mok.pub \
  phy_gen2_injector.ko
```

## Uninstallation

```bash
# Option 1: Integrated script
sudo ./install.sh --uninstall

# Option 2: Standalone script
sudo ./uninstall.sh

# Option 3: Manual
sudo systemctl stop phy-gen2-injector
sudo systemctl disable phy-gen2-injector
sudo rmmod phy_gen2_injector
sudo dkms remove -m phy-gen2-injector -v 1.1 --all
sudo rm /etc/systemd/system/phy-gen2-injector.service
sudo rm /usr/local/bin/phy-gen2-injector.sh
sudo systemctl daemon-reload
```

## How the kernel module works

This section explains the internals of `phy_gen2_injector.ko` so you can understand, audit, and trust what it does to your hardware.

### Background: why is the card locked to Gen1?

The CMP 30HX (TU116 silicon) is physically capable of PCIe Gen2 x4 (5.0 GT/s per lane). However, the NVIDIA driver's **GSP (GPU System Processor) firmware** forces the PCIe link down to Gen1 (2.5 GT/s) during driver initialization. This is a firmware-level policy, not a hardware limitation, and there is no supported way to override it:

- `EnablePCIeGen3=1` — not implemented in the open kernel module
- `EnableGpuFirmware=0` — disables GSP but still resets the link to Gen1
- Userspace BAR0 access — blocked by the driver (`mmap: Invalid argument`)

The result: the card runs at half its potential PCIe bandwidth (~1 GB/s instead of ~2 GB/s on x4).

### The key insight

The BAR0 block is enforced **only at the userspace level**. The driver rejects `mmap()` of the `resource0` sysfs file, and the open module's mmap handler refuses userspace access. But this is a software policy, not a hardware lock.

A kernel module running in **ring 0** can map BAR0 directly with `pci_iomap()`, even while the nvidia driver is bound to the device. The PCI subsystem permits this — the kernel's own drivers do exactly this kind of MMIO access all the time. Once we can write to BAR0, we can reprogram the PHY.

### Module operation, step by step

When `phy_gen2_injector.ko` is loaded (`insmod`/`modprobe`), its `phy_init()` runs:

1. **Find the device.** Scan every PCI bus/slot for vendor `0x10de` (NVIDIA) + device `0x2189` (CMP 30HX). This makes the module BDF-agnostic — it works no matter which slot the card is in. An optional `cmp_bdf=` parameter lets you force a specific address.

2. **Early exit if already unlocked.** Read the PCIe Link Status register (LnkSta). If the speed field already reads `2` (Gen2), the module does nothing and exits cleanly. This makes it safe to load repeatedly.

3. **Map BAR0.** Call `pci_iomap(gpu, 0, 0)` to map the GPU's BAR0 (the MMIO register window) into kernel virtual address space. If that fails, fall back to `ioremap()`. BAR0 holds the GPU's control registers, including the PHY.

4. **Wait for nvidia to finish initializing.** Sleep `init_delay_ms` (default 3000 ms). The nvidia driver forces Gen1 *during* its init; we must let it finish before reprogramming the PHY, or nvidia would overwrite our changes.

5. **Inject the Gen2 PHY configuration.** Write a specific sequence of values to PHY registers in BAR0 (see the register table below). This reprograms the PHY's target link speed from Gen1 to Gen2.

6. **Verify the injection.** Read back `PHY_CAP` and `PHY_CTL2` and confirm their speed nibble equals `2`. If verification fails, the module aborts with an error and leaves the link at Gen1 (no harm done).

7. **Trigger PCIe retrain.** Set the **Retrain Link** bit (bit 5) in the PCIe Link Control register. This tells the link partner to renegotiate speed and width. The module alternates retraining between the GPU endpoint and its upstream root port, because either side can initiate the renegotiation.

8. **Confirm success.** After each retrain attempt, read LnkSta again. When the speed field reads `2`, the link is now Gen2 (5.0 GT/s) and the module reports success. It retries up to `max_attempts` (default 6) times, sleeping 300 ms + 2200 ms between attempts.

### PHY register injection sequence

These are the BAR0 offsets written during step 5, in order. The values come from the TU116 PHY programming sequence documented by the community (see [CREDITS.md](CREDITS.md)):

| Offset | Register | Value written | Purpose |
|--------|----------|---------------|---------|
| `0x0008841C` | PRIV_MISC_1 | `0xE0B42D00` | Unlock PRIV miscellaneous config |
| `0x0008872C` | XVE_OVR | `0x00000006` | XVE override (enable PHY writes) |
| `0x0008C040` | LINK_CONFIG_0 | `0x80085800` | Link configuration |
| `0x0008C1C0` | PL_LINK_RATE | `0x00240036` | PHY link rate target |
| `0x0008C2C0` | CYA_0 | `0x068731B3` | CYA (clock/PLL) configuration |
| `0x00088084` | PHY_CAP | `(orig & ~0xF) \| 2` | Set speed nibble to 2 (Gen2) |
| `0x000880A4` | PHY_CAP_AUX | `0x00000006` | PHY cap auxiliary |
| `0x000880F0` | PHY_CAP_AUX2 | `0x00000006` | PHY cap auxiliary 2 |
| `0x000880A8` | PHY_CTL2 | `(orig & ~0xF) \| 2` | Set speed nibble to 2 (Gen2) |

The `PHY_CAP` and `PHY_CTL2` writes preserve the upper 28 bits of the register and only change the low nibble (the speed target) to `2`.

### PCIe retrain mechanism

The PCIe **Link Control** register (config space, offset `0x10` from the PCIe capability) has a **Retrain Link** bit at bit 5 (`0x0020`). Writing `1` to it forces the physical link to renegotiate its speed and width with the link partner.

The module alternates between:
- **The GPU endpoint** (`0000:02:00.0`-style device)
- **The upstream root port** (the PCI bridge above the GPU, e.g. `0000:00:06.0`)

Alternating matters because the retrain can be initiated from either side of the link, and some root ports only respond to retrain requests from their own side. After each attempt the module reads **Link Status** (LnkSta, offset `0x12`) to check the negotiated speed.

### PCIe speed encoding (LnkSta)

The low 4 bits of the Link Status register encode the negotiated speed:

| Value | Speed | Notes |
|-------|-------|-------|
| `0x1` | 2.5 GT/s | Gen1 (the locked default) |
| `0x2` | 5.0 GT/s | **Gen2 (our target)** |
| `0x3` | 8.0 GT/s | Gen3 |
| `0x4` | 16.0 GT/s | Gen4 |

### Why this is safe (and where the residual risk is)

- **No driver or kernel modification.** It is a standalone loadable module; the nvidia driver and kernel are untouched.
- **No firmware flashing.** It only writes volatile PHY registers in BAR0. Nothing is persisted to GPU firmware.
- **Snapshots + rollback.** Before any write, the module saves the original
  value of every register it will modify. If any write, verification, or
  retrain fails, it restores **only the registers it actually wrote**, in
  reverse order, verifying each restoration. See [SECURITY.md](SECURITY.md).
- **Restore on unload (optional, default OFF).** `PHY_CAP` and `PHY_CAP_AUX`
  are write-1-to-set / latching: once the Gen2 values are written they cannot
  be cleared by a rollback write, and a partial rollback can drop the card off
  the PCIe bus (observed on the tested hardware). For this reason
  `restore_on_exit` defaults to `0` — after `rmmod` the card keeps its Gen2
  configuration. The reliable recovery path to Gen1 is a **reboot** (the PHY
  registers are volatile). Setting `restore_on_exit=1` is possible but
  best-effort and risky; see [SECURITY.md](SECURITY.md).
- **Surgical device targeting.** The module only touches the device matching
  `10de:2189`. With several CMPs present it refuses to guess unless you give an
  explicit `cmp_bdf`. Other GPUs are never touched.
- **Fails safe.** If the snapshot cannot be saved, injection never starts. If
  verification fails, rollback runs. There is no silent "half-unlocked" state.
- **Idempotent.** Loading it when the link is already Gen2 is a no-op.

**Residual risk — BAR0 access while nvidia is bound.** The module maps BAR0
with `pci_iomap()` and does MMIO while the nvidia driver may also be using the
device. **A successful mapping is not proof that access is coordinated with
nvidia** — there is no shared lock. The injection is a short, single-shot
sequence after `init_delay_ms`, and the module does no concurrent MMIO of its
own, but the residual risk is accepted by the project. If you require strict
safety, set `strict_bar0=1` (refuses to write while nvidia is bound) or run
the injection with nvidia unloaded. Full details in [SECURITY.md](SECURITY.md).

### Limitations and caveats

- **Requires the nvidia driver loaded.** The module maps BAR0 after nvidia has initialized; if nvidia is not loaded, the service waits up to 60 s for it.
- **TU116 / CMP 30HX only.** The PHY register offsets are specific to this silicon. Other mining GPUs (CMP 40HX, etc.) have different layouts and are not supported by this module.
- **Driver-version sensitive.** The register offsets and values were validated against nvidia driver 620.x+. A major driver update could change the PHY layout; if so, the injection would fail verification and the link would stay at Gen1 (safe, but no unlock). Check `dmesg | grep phy_gen2` after driver updates.
- **Gen2 is the ceiling.** The TU116 PHY in this card will not go beyond Gen2 even though the silicon supports more; the injection targets Gen2 specifically.

## Performance

### PCIe bandwidth

| Generation | Speed | Width | Theoretical bandwidth |
|------------|-------|-------|----------------------|
| Gen1 | 2.5 GT/s | x4 | ~1 GB/s |
| **Gen2** | **5.0 GT/s** | **x4** | **~2 GB/s** |

With Gen2 active, the CMP 30HX has double the PCIe bandwidth, significantly improving:
- Expert transfer between GPUs in MoE models
- Model layer offloading
- Large model loading
- KV cache offloading (Tier-1 RAM in elastic KV)

## Contributing

Contributions are welcome. Please:

1. Fork the repository
2. Create a branch for your feature (`git checkout -b feature/AmazingFeature`)
3. Commit your changes (`git commit -m 'Add some AmazingFeature'`)
4. Push to the branch (`git push origin feature/AmazingFeature`)
5. Open a Pull Request

## License

This project is licensed under the MIT License - see the [LICENSE](LICENSE) file for details.

## Credits and acknowledgments

This project would not be possible without the open-source community. See [CREDITS.md](CREDITS.md) for full attributions.

### Special thanks

- **NGUYEN THAI HOC (@ngthaihoc)**: For freely sharing their CMP 30HX/40HX unlock work
- **Open-source community**: For sharing knowledge without restrictions
- **NVIDIA**: For public PCIe register documentation

## Support

If you have problems:

1. Run `./detect.sh` and check the output
2. Check logs: `journalctl -u phy-gen2-injector -b`
3. Verify `dmesg | grep phy_gen2`
4. Review the troubleshooting section
5. Open an issue on GitHub

## Version history

### v2.0 (December 2026) — hardening release
- **Register snapshots** before any PHY write (recovery point for all 9 modified registers + LnkCtl)
- **Automatic rollback** on any failure: restores only written registers, verified, reports complete/partial
- **Optional restore on `rmmod`** (`restore_on_exit`, default OFF — latching
  registers cannot be cleared; reboot is the reliable recovery path)
- **Multi-domain PCI detection** (no longer domain-0 only)
- **Explicit multi-card handling** (refuses to guess with several CMPs)
- **Device self-enable** (`pci_enable_device()`; v1.1 relied on nvidia)
- **Strict parameter/BDF validation** with documented limits
- **Speed/width separation** (LnkCap vs LnkSta decoded independently)
- **BAR0 mapping abstraction** with correct unmap + length validation
- **`strict_bar0`** option to refuse writes while nvidia is bound
- **Fixed** PL_LINK_RATE read-back (bits 20-21 are a strobe/status pair), root port reference leak, wrong unmap function
- **New tools:** `diagnose.sh` (with `--json`), rewritten `detect.sh`, `benchmark.sh`
- **Installer v2:** non-invasive `--dry-run`, idempotent, dependency approval, compatibility matrix, Secure Boot detection, error-reporting uninstall
- **Tests:** unit tests (pure logic), installer test suite, regression matrix (R01-R18)
- **Docs:** ARCHITECTURE, SECURITY, TESTING, COMPATIBILITY, CONTRIBUTING, CHANGELOG, REGISTER_SEQUENCE
- **CI:** GitHub Actions (build, lint, tests)

### v1.1 (December 2026)
- Auto BDF detection by device ID (works in any slot)
- `cmp_bdf` parameter for explicit BDF
- Auto distro detection (Debian/Fedora/Nobara/Arch)
- Auto prerequisite installation (kernel headers, dkms, gcc, make)
- Integrated `--uninstall` option
- `--dry-run` option for verification without changes
- Standalone `uninstall.sh` script
- Build in space-free directory (fix for paths with spaces)
- DKMS logic fix (manual fallback only when DKMS fails)
- Tested on Nobara (kernel 7.3, dual GPU RTX 2060 + CMP 30HX)
- Trilingual documentation (EN/ES/VI)

### v1.0 (December 2026)
- Initial version
- Gen2 PHY injection
- Automatic PCIe retrain
- DKMS support
- systemd service
- Smart detection (skip if already Gen2)
- Dry-run mode for diagnosis

## Roadmap

- [x] Multi-BDF support (auto-scan, all PCI domains)
- [x] Auto prerequisite installation (with approval)
- [x] Clean uninstallation (error-reporting)
- [x] Trilingual documentation (EN/ES/VI)
- [x] Register snapshots + automatic rollback
- [x] Restore on module unload
- [x] Unit + installer test suites
- [x] CI (build, lint, tests)
- [x] Secure Boot detection + MOK guidance
- [ ] Physical Gen2 verification on target hardware (see TESTING.md / COMPATIBILITY.md)
- [ ] CMP 40HX (TU106) support
- [ ] More mining GPU support
- [ ] GUI for management
- [ ] Automated tests on more distributions

---

**Note**: This project is intended for educational and research use. Use at your own risk. The author is not responsible for damage to hardware or systems.