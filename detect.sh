#!/bin/bash
#
# detect.sh - Detect CMP 30HX and check PCIe link status
#
# Usage: ./detect.sh
#
# Documentation: README.md (EN), README.es.md (ES), README.vi.md (VI)
#

echo "=========================================="
echo "  CMP 30HX Detection - PHY Gen2"
echo "=========================================="
echo ""

# 1. Check if GPU is present
echo "[1] Searching for NVIDIA CMP 30HX (10de:2189)..."
GPU_INFO=$(lspci -d 10de:2189 -D 2>/dev/null)

if [ -z "$GPU_INFO" ]; then
    echo "    ✗ GPU CMP 30HX NOT detected"
    echo ""
    echo "    Verify that:"
    echo "    - The GPU is physically connected"
    echo "    - The nvidia driver is installed"
    echo "    - lspci -d 10de: shows the GPU"
    exit 1
fi

echo "    ✓ GPU detected:"
echo "      $GPU_INFO"
echo ""

# 2. Get BDF (Bus:Device.Function)
BDF=$(echo "$GPU_INFO" | awk '{print $1}')
echo "[2] GPU BDF: $BDF"
echo ""

# 3. Check current PCIe link
echo "[3] PCIe link status..."
if [ -f "/sys/bus/pci/devices/${BDF}/current_link_speed" ]; then
    SPEED=$(cat "/sys/bus/pci/devices/${BDF}/current_link_speed")
    WIDTH=$(cat "/sys/bus/pci/devices/${BDF}/current_link_width")
    
    echo "    Speed:   $SPEED"
    echo "    Width:   x$WIDTH"
    echo ""
    
    if echo "$SPEED" | grep -q "5.0"; then
        echo "    ✓ Gen2 ACTIVE (5.0 GT/s)"
    elif echo "$SPEED" | grep -q "2.5"; then
        echo "    ✗ Gen1 active (2.5 GT/s) - can be upgraded to Gen2"
    else
        echo "    ? Unknown speed"
    fi
else
    echo "    ✗ Could not read link status"
fi
echo ""

# 4. Check nvidia driver
echo "[4] nvidia driver..."
if lsmod | grep -q "^nvidia "; then
    echo "    ✓ nvidia module loaded"
    
    # Check version
    if [ -f "/proc/driver/nvidia/version" ]; then
        VERSION=$(head -1 /proc/driver/nvidia/version | grep -oP '\d+\.\d+\.\d+' || echo "unknown")
        echo "    Version: $VERSION"
    fi
    
    # Check nvidia-smi
    if command -v nvidia-smi &> /dev/null; then
        echo "    nvidia-smi: available"
        nvidia-smi --query-gpu=name,driver_version --format=csv,noheader 2>/dev/null | head -1 | sed 's/^/      /'
    fi
else
    echo "    ✗ nvidia module NOT loaded"
    echo "      Install the nvidia driver first"
fi
echo ""

# 5. Check phy_gen2_injector module
echo "[5] phy_gen2_injector module..."
if lsmod | grep -q "^phy_gen2_injector "; then
    echo "    ✓ Module loaded"
    
    # Check if link is at Gen2
    if [ -f "/sys/bus/pci/devices/${BDF}/current_link_speed" ]; then
        SPEED=$(cat "/sys/bus/pci/devices/${BDF}/current_link_speed")
        if echo "$SPEED" | grep -q "5.0"; then
            echo "    ✓ Link at Gen2 (5.0 GT/s)"
        fi
    fi
else
    echo "    ✗ Module NOT loaded"
    
    # Check if installed
    if modinfo phy_gen2_injector &> /dev/null; then
        echo "    ✓ Module installed (not loaded)"
        echo "      Load with: sudo modprobe phy_gen2_injector"
    else
        echo "    ✗ Module NOT installed"
        echo "      Run: sudo ./install.sh"
    fi
fi
echo ""

# 6. Check systemd service
echo "[6] systemd service..."
if systemctl is-enabled phy-gen2-injector &> /dev/null; then
    echo "    ✓ Service enabled"
    
    if systemctl is-active phy-gen2-injector &> /dev/null; then
        echo "    ✓ Service active"
    else
        echo "    ○ Service inactive (will activate at boot)"
    fi
else
    echo "    ✗ Service NOT enabled"
    echo "      Run: sudo ./install.sh"
fi
echo ""

# 7. Check DKMS
echo "[7] DKMS..."
if command -v dkms &> /dev/null; then
    DKMS_STATUS=$(dkms status 2>/dev/null | grep phy-gen2-injector || echo "")
    if [ -n "$DKMS_STATUS" ]; then
        echo "    ✓ DKMS configured"
        echo "      $DKMS_STATUS"
    else
        echo "    ○ DKMS available but module not registered"
    fi
else
    echo "    ○ DKMS not available (manual installation)"
fi
echo ""

# Final summary
echo "=========================================="
echo "  SUMMARY"
echo "=========================================="

if [ -z "$GPU_INFO" ]; then
    echo "  ✗ GPU not detected"
    exit 1
fi

if lsmod | grep -q "^phy_gen2_injector " && [ -f "/sys/bus/pci/devices/${BDF}/current_link_speed" ]; then
    SPEED=$(cat "/sys/bus/pci/devices/${BDF}/current_link_speed")
    if echo "$SPEED" | grep -q "5.0"; then
        echo "  ✓ ALL OK - Gen2 active (5.0 GT/s)"
        exit 0
    fi
fi

echo "  ⚠ Configuration pending"
echo ""
echo "  To complete the setup:"
echo "    1. Install the nvidia driver (if not installed)"
echo "    2. Run: sudo ./install.sh"
echo "    3. Reboot or load the module manually"
echo ""