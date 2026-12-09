#!/bin/bash
#
# benchmark.sh - PCIe bandwidth benchmark for CMP 30HX (v2.0)
#
# Measures actual PCIe transfer bandwidth (not theoretical) when CUDA
# tools are available. Records link state before/after for reproducibility.
#
# IMPORTANT: this tool does NOT fabricate results. If CUDA bandwidth tools
# are not installed, it reports that clearly and exits without inventing
# numbers. Theoretical PCIe bandwidth is never presented as measured.
#
# Usage:
#   ./benchmark.sh              Run benchmark (if tools available)
#   ./benchmark.sh --link-only  Only record link state (no CUDA needed)
#
# Requirements for a full benchmark:
#   - CUDA toolkit + nvidia-cuda-samples (bandwidthTest, deviceQuery)
#   - A CMP 30HX with the nvidia driver loaded
#
# Documentation: README.md (EN), README.es.md (ES), README.vi.md (VI)
#

set -u

LINK_ONLY=false
if [ "${1:-}" = "--link-only" ]; then
    LINK_ONLY=true
fi

# Find the CMP 30HX BDF
find_cmp_bdf() {
    if command -v lspci >/dev/null 2>&1; then
        lspci -d 10de:2189 -D 2>/dev/null | awk '{print $1}' | head -1
    fi
}

# Record link state (speed and width, read separately)
record_link() {
    local bdf="$1" label="$2"
    local sysdir="/sys/bus/pci/devices/$bdf"
    echo "[$label] BDF=$bdf"
    if [ -r "$sysdir/current_link_speed" ]; then
        echo "  current: $(cat "$sysdir/current_link_speed") x$(cat "$sysdir/current_link_width")"
    else
        echo "  current: unavailable"
    fi
    if [ -r "$sysdir/max_link_speed" ]; then
        echo "  max:     $(cat "$sysdir/max_link_speed") x$(cat "$sysdir/max_link_width")"
    fi
}

BDF="$(find_cmp_bdf)"

echo "=========================================="
echo "  CMP 30HX PCIe Benchmark v2.0"
echo "=========================================="
echo ""

if [ -z "$BDF" ]; then
    echo "ERROR: no CMP 30HX (10de:2189) detected."
    echo "Connect the card and load the nvidia driver first."
    exit 1
fi

echo "[Link state]"
record_link "$BDF" "before"
echo ""

if [ "$LINK_ONLY" = true ]; then
    echo "Link-only mode: no CUDA benchmark requested."
    exit 0
fi

# ------------------------------------------------------------------
# Full benchmark requires CUDA bandwidth tools
# ------------------------------------------------------------------
BWT=""
for candidate in bandwidthTest /usr/local/cuda/samples/1_Utilities/bandwidthTest/bandwidthTest \
                 /usr/bin/bandwidthTest; do
    if command -v "$candidate" >/dev/null 2>&1 || [ -x "$candidate" ]; then
        BWT="$candidate"
        break
    fi
done

if [ -z "$BWT" ]; then
    echo "CUDA bandwidth tools (bandwidthTest) NOT found."
    echo ""
    echo "A real PCIe bandwidth benchmark requires:"
    echo "  - CUDA toolkit"
    echo "  - nvidia-cuda-samples (bandwidthTest, deviceQuery)"
    echo ""
    echo "Install them (Debian/Ubuntu):"
    echo "  sudo apt install nvidia-cuda-toolkit nvidia-cuda-samples"
    echo ""
    echo "Or build the samples:"
    echo "  git clone https://github.com/NVIDIA/cuda-samples"
    echo "  cd cuda-samples && make -C 1_Utilities/bandwidthTest"
    echo ""
    echo "This tool will NOT fabricate bandwidth numbers."
    echo "Re-run with bandwidthTest installed for a real measurement."
    exit 2
fi

# ------------------------------------------------------------------
# Run the benchmark
# ------------------------------------------------------------------
RESULTS_FILE="/tmp/phy_gen2_benchmark_$(date +%Y%m%d_%H%M%S).txt"
{
    echo "CMP 30HX PCIe Benchmark"
    echo "Date: $(date -u +%Y-%m-%dT%H:%M:%SZ)"
    echo "Kernel: $(uname -r)"
    echo "BDF: $BDF"
    echo ""
    echo "=== Link state ==="
} | tee "$RESULTS_FILE"

record_link "$BDF" "before" | tee -a "$RESULTS_FILE"
echo "" | tee -a "$RESULTS_FILE"

echo "=== Host -> Device (HtoD) ===" | tee -a "$RESULTS_FILE"
"$BWT" --memorytype pinned --dtoh 2>/dev/null | tee -a "$RESULTS_FILE" || true
echo "" | tee -a "$RESULTS_FILE"

echo "=== Device -> Host (DtoH) ===" | tee -a "$RESULTS_FILE"
"$BWT" --memorytype pinned --htod 2>/dev/null | tee -a "$RESULTS_FILE" || true
echo "" | tee -a "$RESULTS_FILE"

echo "=== Device -> Device (DtoD) ===" | tee -a "$RESULTS_FILE"
"$BWT" --memorytype device 2>/dev/null | tee -a "$RESULTS_FILE" || true
echo "" | tee -a "$RESULTS_FILE"

echo "=== Link state (after) ===" | tee -a "$RESULTS_FILE"
record_link "$BDF" "after" | tee -a "$RESULTS_FILE"

echo ""
echo "Results saved to: $RESULTS_FILE"
echo ""
echo "NOTE: compare Gen1 vs Gen2 on the SAME system, SAME buffer sizes,"
echo "with enough repetitions. Do not publish improvement percentages"
echo "without real measurements (see TESTING.md)."
