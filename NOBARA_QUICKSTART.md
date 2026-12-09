# Nobara Linux Quick Start Guide

> **Main documentation**: See [README.md](README.md) (EN), [README.es.md](README.es.md) (ES), [README.vi.md](README.vi.md) (VI) for full details.

## Prerequisites

### 1. NVIDIA Driver

Nobara should come with the NVIDIA driver preinstalled. Verify:

```bash
# Check nvidia is loaded
lsmod | grep nvidia

# Check nvidia-smi
nvidia-smi
```

If not installed:
```bash
# Install NVIDIA driver (Nobara/Fedora)
sudo dnf install akmod-nvidia xorg-x11-drv-nvidia-cuda
```

### 2. Kernel Headers

```bash
# Check headers exist
ls /lib/modules/$(uname -r)/build

# If missing, install
sudo dnf install kernel-devel-$(uname -r)
```

### 3. Build Tools

```bash
# Check gcc and make
gcc --version
make --version

# If missing
sudo dnf install gcc make
```

## Installation

### Option 1: Automatic (recommended)

```bash
cd cmp30hx-gen2-unlock   # or wherever you cloned this repo
sudo ./install.sh
```

The script will verify everything and configure automatically:
- Module compilation
- DKMS installation (for automatic rebuild on kernel updates)
- systemd service for activation at boot

### Option 2: Manual

```bash
cd cmp30hx-gen2-unlock   # or wherever you cloned this repo

# Build (in a space-free directory)
mkdir /tmp/build && cp phy_gen2_injector.c Makefile /tmp/build/ && cd /tmp/build
make

# Copy module
sudo cp phy_gen2_injector.ko /lib/modules/$(uname -r)/updates/dkms/
sudo depmod -a

# Load
sudo insmod phy_gen2_injector.ko

# Verify
dmesg | grep phy_gen2
BDF=$(lspci -d 10de:2189 -D | awk '{print $1}' | head -1)
cat /sys/bus/pci/devices/${BDF}/current_link_speed
```

## Verification

### Detect current state

```bash
./detect.sh
```

This script checks:
- GPU presence
- Current PCIe link
- nvidia driver
- phy_gen2_injector module
- systemd service
- DKMS

### Check PCIe link manually

```bash
# Speed
BDF=$(lspci -d 10de:2189 -D | awk '{print $1}' | head -1)
cat /sys/bus/pci/devices/${BDF}/current_link_speed

# Width
cat /sys/bus/pci/devices/${BDF}/current_link_width

# Should show: 5.0 GT/s PCIe x4
```

### View service logs

```bash
# Status
systemctl status phy-gen2-injector

# Real-time logs
journalctl -u phy-gen2-injector -f

# Current boot logs
journalctl -u phy-gen2-injector -b
```

## Usage with LLMs

### For distributing experts between GPUs

With Gen2 active (5.0 GT/s), the CMP 30HX has double the PCIe bandwidth:

- **Gen1**: 2.5 GT/s × 4 lanes = ~1 GB/s
- **Gen2**: 5.0 GT/s × 4 lanes = ~2 GB/s

This significantly improves data transfer between the RTX 2060 (12GB) and CMP 30HX (6GB) when distributing MoE model experts.

### Example: Nobara Configuration

```bash
# Verify both GPUs are detected
lspci -d 10de: | grep -E "RTX|CMP"

# Should show something like:
# 01:00.0 VGA compatible controller: NVIDIA Corporation TU106 [GeForce RTX 2060 12GB] [10de:1f06]
# 02:00.0 3D controller: NVIDIA Corporation TU116 [CMP 30HX] [10de:2189]
```

## Troubleshooting

### Module doesn't compile

```bash
# Check kernel headers
ls /lib/modules/$(uname -r)/build/Makefile

# If missing
sudo dnf install kernel-devel-$(uname -r)
sudo dkms autoinstall
```

### Link doesn't rise to Gen2

```bash
# Verify GPU is on the correct bus
lspci -v | grep -A 20 "CMP 30HX"

# Check module logs
dmesg | grep phy_gen2

# Run in dry-run mode for diagnosis
sudo insmod phy_gen2_injector.ko dry_run=1
dmesg | tail -20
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

### DKMS doesn't rebuild automatically

```bash
# Check status
dkms status

# If module doesn't appear
sudo dkms add -m phy-gen2-injector -v 1.1
sudo dkms build -m phy-gen2-injector -v 1.1
sudo dkms install -m phy-gen2-injector -v 1.1
```

## Nobara-specific Notes

### Differences from Debian

1. **Package manager**: Nobara uses `dnf` instead of `apt`
2. **Kernel headers**: Installed with `kernel-devel` instead of `linux-headers`
3. **DKMS**: Nobara should have DKMS preinstalled (verify with `dkms --version`)
4. **Systemd**: Same as Debian, services managed with `systemctl`

### SELinux

Nobara may have SELinux active. If there are issues:

```bash
# Check state
getenforce

# If enforcing and there are problems
sudo setenforce 0  # Temporary, not recommended for production
```

### Secure Boot

If Secure Boot is active, the module may not load:

```bash
# Check Secure Boot
mokutil --sb-state

# If active, sign the module
sudo /usr/src/linux-headers-$(uname -r)/scripts/sign-file sha256 \
  /var/lib/dkms/mok.key /var/lib/dkms/mok.pub \
  phy_gen2_injector.ko
```

## Quick Reference

```bash
# Install everything
sudo ./install.sh

# Verify
./detect.sh

# Check PCIe link
BDF=$(lspci -d 10de:2189 -D | awk '{print $1}' | head -1)
cat /sys/bus/pci/devices/${BDF}/current_link_speed

# View logs
journalctl -u phy-gen2-injector -f

# Restart service
sudo systemctl restart phy-gen2-injector

# Uninstall
sudo ./install.sh --uninstall
```

## Support

If you have problems:

1. Run `./detect.sh` and check the output
2. Check logs: `journalctl -u phy-gen2-injector -b`
3. Verify `dmesg | grep phy_gen2`
4. Review this README and the troubleshooting section