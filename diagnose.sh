#!/bin/bash
#
# diagnose.sh - CMP 30HX PCIe Gen2 diagnostic tool (v2.0)
#
# Read-only. Collects system, GPU, PCIe link, NVIDIA driver, kernel
# module, DKMS, systemd service and Secure Boot state. Never modifies
# hardware or system configuration.
#
# Usage:
#   ./diagnose.sh          Human-readable report
#   ./diagnose.sh --json   Machine-readable JSON report (stdout only)
#
# Most reads work without root; some (dmesg, certain sysfs) may be
# limited without privileges and are reported as such.
#
# Documentation: README.md (EN), README.es.md (ES), README.vi.md (VI)
#

set -u

JSON=false
if [ "${1:-}" = "--json" ]; then
    JSON=true
fi

# Errors go to stderr so they never pollute JSON stdout.
err() { printf '%s\n' "$*" >&2; }

# ------------------------------------------------------------------
# Helpers
# ------------------------------------------------------------------

# Escape a string for JSON (backslash, quote, control chars).
json_escape() {
    local s="$1"
    s="${s//\\/\\\\}"
    s="${s//\"/\\\"}"
    s="${s//$'\n'/\\n}"
    s="${s//$'\t'/\\t}"
    s="${s//$'\r'/\\r}"
    printf '%s' "$s"
}

# Read a sysfs file, or print "unknown" if missing/unreadable.
read_sysfs() {
    local f="$1"
    if [ -r "$f" ]; then
        cat "$f" 2>/dev/null || echo "unknown"
    else
        echo "unknown"
    fi
}

# Return 0 if the command exists.
have() { command -v "$1" >/dev/null 2>&1; }

# ------------------------------------------------------------------
# Collect system info
# ------------------------------------------------------------------
DISTRO="unknown"
KERNEL="$(uname -r 2>/dev/null || echo unknown)"
CPU="unknown"
if [ -r /etc/os-release ]; then
    # shellcheck disable=SC1091
    . /etc/os-release
    DISTRO="${PRETTY_NAME:-${ID:-unknown}}"
fi
if [ -r /proc/cpuinfo ]; then
    CPU="$(grep -m1 'model name' /proc/cpuinfo 2>/dev/null | sed 's/.*: //' || echo unknown)"
fi

# ------------------------------------------------------------------
# Collect GPU info (all CMP 30HX, any domain)
# ------------------------------------------------------------------
GPU_LINES=""
if have lspci; then
    GPU_LINES="$(lspci -d 10de:2189 -D 2>/dev/null || true)"
fi

# Build a list of BDFs.
GPU_BDFS=""
if [ -n "$GPU_LINES" ]; then
    GPU_BDFS="$(printf '%s\n' "$GPU_LINES" | awk '{print $1}')"
fi

# ------------------------------------------------------------------
# NVIDIA driver info
# ------------------------------------------------------------------
NVIDIA_LOADED=false
if lsmod 2>/dev/null | grep -q '^nvidia '; then
    NVIDIA_LOADED=true
fi
NVIDIA_VERSION="unknown"
if [ -r /proc/driver/nvidia/version ]; then
    NVIDIA_VERSION="$(head -1 /proc/driver/nvidia/version 2>/dev/null | grep -oE '[0-9]+\.[0-9]+\.[0-9]+' | head -1 || echo unknown)"
fi
NVIDIA_SMI=false
if have nvidia-smi && nvidia-smi --query-gpu=name --format=csv,noheader >/dev/null 2>&1; then
    NVIDIA_SMI=true
fi

# ------------------------------------------------------------------
# phy_gen2_injector module + DKMS + service + secure boot
# ------------------------------------------------------------------
MODULE_LOADED=false
if lsmod 2>/dev/null | grep -q '^phy_gen2_injector '; then
    MODULE_LOADED=true
fi
MODULE_INSTALLED=false
if have modinfo && modinfo phy_gen2_injector >/dev/null 2>&1; then
    MODULE_INSTALLED=true
fi

DKMS_AVAILABLE=false
DKMS_STATUS=""
if have dkms; then
    DKMS_AVAILABLE=true
    DKMS_STATUS="$(dkms status 2>/dev/null | grep phy-gen2-injector || true)"
fi

SERVICE_ENABLED=false
SERVICE_ACTIVE=false
if have systemctl; then
    systemctl is-enabled phy-gen2-injector >/dev/null 2>&1 && SERVICE_ENABLED=true
    systemctl is-active  phy-gen2-injector >/dev/null 2>&1 && SERVICE_ACTIVE=true
fi

SECURE_BOOT="unknown"
if have mokutil; then
    if mokutil --sb-state 2>/dev/null | grep -qi "SecureBoot enabled"; then
        SECURE_BOOT="enabled"
    elif mokutil --sb-state 2>/dev/null | grep -qi "SecureBoot disabled"; then
        SECURE_BOOT="disabled"
    fi
fi

# dmesg PCIe/AER errors (may need root).
DMESG_ERRORS=""
if have dmesg; then
    DMESG_ERRORS="$(dmesg --level=err,warn 2>/dev/null | grep -iE 'pcie|aer|nvidia|phy_gen2' | tail -20 || true)"
fi

# ------------------------------------------------------------------
# Output
# ------------------------------------------------------------------
if [ "$JSON" = true ]; then
    # ---- JSON output (stdout only) ----
    printf '{\n'
    printf '  "timestamp": "%s",\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ 2>/dev/null || echo unknown)"
    printf '  "system": {\n'
    printf '    "distro": "%s",\n' "$(json_escape "$DISTRO")"
    printf '    "kernel": "%s",\n' "$(json_escape "$KERNEL")"
    printf '    "cpu": "%s"\n' "$(json_escape "$CPU")"
    printf '  },\n'

    printf '  "gpus": [\n'
    first_gpu=true
    if [ -n "$GPU_BDFS" ]; then
        while IFS= read -r bdf; do
            [ -z "$bdf" ] && continue
            [ "$first_gpu" = true ] || printf ',\n'
            first_gpu=false

            cur_speed="$(read_sysfs "/sys/bus/pci/devices/$bdf/current_link_speed")"
            cur_width="$(read_sysfs "/sys/bus/pci/devices/$bdf/current_link_width")"
            max_speed="$(read_sysfs "/sys/bus/pci/devices/$bdf/max_link_speed")"
            max_width="$(read_sysfs "/sys/bus/pci/devices/$bdf/max_link_width")"

            drv="none"
            if [ -e "/sys/bus/pci/devices/$bdf/driver" ]; then
                drv="$(basename "$(readlink "/sys/bus/pci/devices/$bdf/driver" 2>/dev/null)" 2>/dev/null || echo unknown)"
            fi

            gen2_active=false
            case "$cur_speed" in
                *"5.0"*) gen2_active=true ;;
            esac

            printf '    {\n'
            printf '      "bdf": "%s",\n' "$(json_escape "$bdf")"
            printf '      "pci_id": "10de:2189",\n'
            printf '      "current_speed": "%s",\n' "$(json_escape "$cur_speed")"
            printf '      "current_width": "%s",\n' "$(json_escape "$cur_width")"
            printf '      "max_speed": "%s",\n' "$(json_escape "$max_speed")"
            printf '      "max_width": "%s",\n' "$(json_escape "$max_width")"
            printf '      "driver": "%s",\n' "$(json_escape "$drv")"
            printf '      "gen2_active": %s\n' "$gen2_active"
            printf '    }'
        done <<< "$GPU_BDFS"
    fi
    printf '\n  ],\n'

    printf '  "nvidia": {\n'
    printf '    "module_loaded": %s,\n' "$NVIDIA_LOADED"
    printf '    "version": "%s",\n' "$(json_escape "$NVIDIA_VERSION")"
    printf '    "smi_available": %s\n' "$NVIDIA_SMI"
    printf '  },\n'

    printf '  "phy_gen2_module": {\n'
    printf '    "loaded": %s,\n' "$MODULE_LOADED"
    printf '    "installed": %s\n' "$MODULE_INSTALLED"
    printf '  },\n'

    printf '  "dkms": {\n'
    printf '    "available": %s,\n' "$DKMS_AVAILABLE"
    printf '    "status": "%s"\n' "$(json_escape "$DKMS_STATUS")"
    printf '  },\n'

    printf '  "service": {\n'
    printf '    "enabled": %s,\n' "$SERVICE_ENABLED"
    printf '    "active": %s\n' "$SERVICE_ACTIVE"
    printf '  },\n'

    printf '  "secure_boot": "%s",\n' "$(json_escape "$SECURE_BOOT")"

    printf '  "dmesg_errors": ['
    if [ -n "$DMESG_ERRORS" ]; then
        first_err=true
        while IFS= read -r line; do
            [ -z "$line" ] && continue
            [ "$first_err" = true ] || printf ', '
            first_err=false
            printf '"%s"' "$(json_escape "$line")"
        done <<< "$DMESG_ERRORS"
    fi
    printf ']\n'
    printf '}\n'
    exit 0
fi

# ---- Human-readable output ----
echo "=========================================="
echo "  CMP 30HX PCIe Gen2 - Diagnosis"
echo "=========================================="
echo ""
echo "[System]"
echo "  Distro: $DISTRO"
echo "  Kernel: $KERNEL"
echo "  CPU:    $CPU"
echo ""
echo "[GPU]"
if [ -z "$GPU_BDFS" ]; then
    echo "  No CMP 30HX (10de:2189) detected"
else
    while IFS= read -r bdf; do
        [ -z "$bdf" ] && continue
        echo "  BDF: $bdf"
        echo "    Current link: $(read_sysfs "/sys/bus/pci/devices/$bdf/current_link_speed") x$(read_sysfs "/sys/bus/pci/devices/$bdf/current_link_width")"
        echo "    Max link:     $(read_sysfs "/sys/bus/pci/devices/$bdf/max_link_speed") x$(read_sysfs "/sys/bus/pci/devices/$bdf/max_link_width")"
        drv="none"
        [ -e "/sys/bus/pci/devices/$bdf/driver" ] && drv="$(basename "$(readlink "/sys/bus/pci/devices/$bdf/driver")" 2>/dev/null || echo unknown)"
        echo "    Driver:       $drv"
        cur_speed="$(read_sysfs "/sys/bus/pci/devices/$bdf/current_link_speed")"
        case "$cur_speed" in
            *"5.0"*) echo "    Gen2:       ACTIVE (5.0 GT/s)" ;;
            *)       echo "    Gen2:       not active ($cur_speed)" ;;
        esac
    done <<< "$GPU_BDFS"
fi
echo ""
echo "[NVIDIA driver]"
echo "  Module loaded: $NVIDIA_LOADED"
echo "  Version:       $NVIDIA_VERSION"
echo "  nvidia-smi:    $NVIDIA_SMI"
echo ""
echo "[phy_gen2_injector]"
echo "  Module loaded:   $MODULE_LOADED"
echo "  Module installed: $MODULE_INSTALLED"
echo ""
echo "[DKMS]"
echo "  Available: $DKMS_AVAILABLE"
[ -n "$DKMS_STATUS" ] && echo "  Status:    $DKMS_STATUS"
echo ""
echo "[systemd service]"
echo "  Enabled: $SERVICE_ENABLED"
echo "  Active:  $SERVICE_ACTIVE"
echo ""
echo "[Secure Boot]"
echo "  $SECURE_BOOT"
echo ""
if [ -n "$DMESG_ERRORS" ]; then
    echo "[Recent PCIe/NVIDIA errors in dmesg]"
    printf '%s\n' "$DMESG_ERRORS" | sed 's/^/  /'
    echo ""
fi
echo "Run with --json for machine-readable output."
