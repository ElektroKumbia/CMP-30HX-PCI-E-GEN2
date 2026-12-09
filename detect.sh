#!/bin/bash
#
# detect.sh - Detect CMP 30HX and report PCIe link + module state (v2.0)
#
# Handles multiple CMP 30HX cards (any PCI domain). For each card it
# distinguishes: hardware present, module installed, module loaded,
# service state, and the ACTUAL negotiated link (speed and width).
#
# It never claims "all OK" just because the module appears in lsmod:
# the link state is read from sysfs and reported per card.
#
# Usage: ./detect.sh
#
# Documentation: README.md (EN), README.es.md (ES), README.vi.md (VI)
#

set -u

echo "=========================================="
echo "  CMP 30HX Detection - PHY Gen2 v2.0"
echo "=========================================="
echo ""

# ------------------------------------------------------------------
# 1. Find all CMP 30HX (10de:2189), any domain
# ------------------------------------------------------------------
echo "[1] Searching for CMP 30HX (10de:2189)..."

if ! command -v lspci >/dev/null 2>&1; then
    echo "    ERROR: lspci not available"
    exit 1
fi

GPU_LINES="$(lspci -d 10de:2189 -D 2>/dev/null || true)"

if [ -z "$GPU_LINES" ]; then
    echo "    No CMP 30HX detected."
    echo ""
    echo "    Verify that:"
    echo "    - The GPU is physically connected"
    echo "    - lspci -d 10de: shows the GPU"
    exit 1
fi

GPU_COUNT="$(printf '%s\n' "$GPU_LINES" | wc -l)"
echo "    Found $GPU_COUNT CMP 30HX card(s):"
printf '%s\n' "$GPU_LINES" | sed 's/^/      /'
echo ""

# ------------------------------------------------------------------
# 2. Per-card status
# ------------------------------------------------------------------
echo "[2] Per-card status..."
echo ""

ALL_GEN2=true
ANY_ISSUE=false

while IFS= read -r line; do
    [ -z "$line" ] && continue
    bdf="$(printf '%s\n' "$line" | awk '{print $1}')"
    sysdir="/sys/bus/pci/devices/$bdf"

    echo "  Card at $bdf"

    # Current negotiated link (speed + width, read separately)
    if [ -r "$sysdir/current_link_speed" ]; then
        cur_speed="$(cat "$sysdir/current_link_speed")"
        cur_width="$(cat "$sysdir/current_link_width")"
        echo "    Negotiated link: $cur_speed x$cur_width"

        case "$cur_speed" in
            *"5.0"*)
                echo "    Gen2:           ACTIVE (5.0 GT/s)"
                ;;
            *"2.5"*)
                echo "    Gen2:           not active (Gen1, 2.5 GT/s)"
                ALL_GEN2=false
                ;;
            *)
                echo "    Gen2:           unknown speed ($cur_speed)"
                ALL_GEN2=false
                ;;
        esac
    else
        echo "    Negotiated link: unavailable (sysfs)"
        ANY_ISSUE=true
    fi

    # Max capability (for reference)
    if [ -r "$sysdir/max_link_speed" ]; then
        echo "    Max capability: $(cat "$sysdir/max_link_speed") x$(cat "$sysdir/max_link_width")"
    fi

    # Driver bound
    if [ -e "$sysdir/driver" ]; then
        drv="$(basename "$(readlink "$sysdir/driver")" 2>/dev/null || echo unknown)"
        echo "    Kernel driver: $drv"
    else
        echo "    Kernel driver: none bound"
    fi

    echo ""
done <<< "$GPU_LINES"

# ------------------------------------------------------------------
# 3. phy_gen2_injector module state
# ------------------------------------------------------------------
echo "[3] phy_gen2_injector module..."

MODULE_LOADED=false
if lsmod 2>/dev/null | grep -q '^phy_gen2_injector '; then
    MODULE_LOADED=true
    echo "    Loaded:   yes"
else
    echo "    Loaded:   no"
fi

if command -v modinfo >/dev/null 2>&1 && modinfo phy_gen2_injector >/dev/null 2>&1; then
    echo "    Installed: yes"
else
    echo "    Installed: no  (run: sudo ./install.sh)"
fi
echo ""

# ------------------------------------------------------------------
# 4. systemd service
# ------------------------------------------------------------------
echo "[4] systemd service..."
if command -v systemctl >/dev/null 2>&1; then
    if systemctl is-enabled phy-gen2-injector >/dev/null 2>&1; then
        echo "    Enabled: yes"
        if systemctl is-active phy-gen2-injector >/dev/null 2>&1; then
            echo "    Active:  yes"
        else
            echo "    Active:  no (will run at boot)"
        fi
    else
        echo "    Enabled: no  (run: sudo ./install.sh)"
    fi
else
    echo "    systemctl unavailable"
fi
echo ""

# ------------------------------------------------------------------
# 5. Summary
# ------------------------------------------------------------------
echo "=========================================="
echo "  SUMMARY"
echo "=========================================="

if [ "$ALL_GEN2" = true ] && [ "$MODULE_LOADED" = true ]; then
    echo "  All CMP 30HX cards are at Gen2 (5.0 GT/s)."
    exit 0
fi

if [ "$ALL_GEN2" = true ]; then
    echo "  All cards at Gen2, but phy_gen2_injector is not loaded."
    echo "  (Link may have been set by a previous run or firmware.)"
    exit 0
fi

echo "  Some cards are NOT at Gen2."
echo ""
echo "  To complete the setup:"
echo "    1. Install the nvidia driver (if not installed)"
echo "    2. Run: sudo ./install.sh"
echo "    3. Reboot or load the module manually"
echo ""
echo "  For a full report: ./diagnose.sh"
exit 1
