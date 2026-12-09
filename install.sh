#!/bin/bash
#
# install.sh - PHY Gen2 Injector installer for NVIDIA CMP 30HX (TU116) v1.1
#
# Usage:
#   sudo ./install.sh              Full installation
#   sudo ./install.sh --uninstall  Full uninstallation
#   sudo ./install.sh --dry-run    Check prerequisites only, no changes
#   sudo ./install.sh --yes        Auto-answer yes to all prompts
#
# Supported distros: Debian/Ubuntu, Fedora/Nobara, Arch Linux
# Documentation: README.md (EN), README.es.md (ES), README.vi.md (VI)
#

set -e

# Colors
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m' # No Color

# Paths
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
MODULE_NAME="phy_gen2_injector"
DKMS_MODULE="phy-gen2-injector"
DKMS_VERSION="1.1"
SERVICE_NAME="phy-gen2-injector"
INSTALL_DIR="/usr/local/bin"
SYSTEMD_DIR="/etc/systemd/system"

# Flags
DO_UNINSTALL=false
DRY_RUN=false
AUTO_YES=false

for arg in "$@"; do
    case "$arg" in
        --uninstall) DO_UNINSTALL=true ;;
        --dry-run)   DRY_RUN=true ;;
        --yes|-y)    AUTO_YES=true ;;
        --help|-h)
            echo "Usage: sudo ./install.sh [option]"
            echo ""
            echo "Options:"
            echo "  (no option)   Full installation"
            echo "  --uninstall   Full uninstallation"
            echo "  --dry-run     Check prerequisites only, no changes"
            echo "  --yes, -y     Auto-answer yes to all prompts"
            echo "  --help, -h    This help"
            exit 0
            ;;
        *)
            echo -e "${RED}Unknown option: $arg${NC}"
            echo "Use --help to see available options"
            exit 1
            ;;
    esac
done

# ==========================================
# Distro detection
# ==========================================
detect_distro() {
    if [ -f /etc/os-release ]; then
        . /etc/os-release
        DISTRO_ID="${ID:-unknown}"
        DISTRO_NAME="${PRETTY_NAME:-$DISTRO_ID}"
        DISTRO_LIKE="${ID_LIKE:-}"
    else
        DISTRO_ID="unknown"
        DISTRO_NAME="Unknown Linux"
        DISTRO_LIKE=""
    fi

    # Normalize: Fedora/RHEL derivatives treated as Fedora
    case "$DISTRO_ID" in
        fedora|nobara|rhel|centos|rocky|almalinux) PKG_MGR="dnf" ;;
        debian|ubuntu|mint|pop|elementary|zorin)  PKG_MGR="apt" ;;
        arch|manjaro|endeavouros)                  PKG_MGR="pacman" ;;
        *)
            case "$DISTRO_LIKE" in
                *fedora*|*rhel*) PKG_MGR="dnf" ;;
                *debian*|*ubuntu*) PKG_MGR="apt" ;;
                *arch*) PKG_MGR="pacman" ;;
                *) PKG_MGR="unknown" ;;
            esac
            ;;
    esac
}

# ==========================================
# Uninstallation
# ==========================================
do_uninstall() {
    echo -e "${BLUE}==========================================${NC}"
    echo -e "${BLUE}  PHY Gen2 Injector - UNINSTALL${NC}"
    echo -e "${BLUE}==========================================${NC}"
    echo ""

    # Stop and disable service
    if systemctl is-active --quiet "$SERVICE_NAME" 2>/dev/null; then
        echo "  Stopping service..."
        systemctl stop "$SERVICE_NAME" 2>/dev/null || true
    fi
    if systemctl is-enabled --quiet "$SERVICE_NAME" 2>/dev/null; then
        echo "  Disabling service..."
        systemctl disable "$SERVICE_NAME" 2>/dev/null || true
    fi

    # Remove loaded module
    if lsmod | grep -q "^${MODULE_NAME} "; then
        echo "  Removing module..."
        rmmod "$MODULE_NAME" 2>/dev/null || true
    fi

    # Remove from DKMS
    if command -v dkms &> /dev/null; then
        if dkms status 2>/dev/null | grep -q "$DKMS_MODULE"; then
            echo "  Removing from DKMS..."
            dkms remove -m "$DKMS_MODULE" -v "$DKMS_VERSION" --all 2>/dev/null || true
            dkms remove -m "$DKMS_MODULE" -v "1.0" --all 2>/dev/null || true
        fi
    fi

    # Remove files
    echo "  Removing files..."
    rm -f "${SYSTEMD_DIR}/${SERVICE_NAME}.service"
    rm -f "${INSTALL_DIR}/${SERVICE_NAME}.sh"
    rm -f "/etc/udev/rules.d/99-phy-gen2-injector.rules"
    rm -rf "/usr/src/${DKMS_MODULE}-${DKMS_VERSION}"
    rm -rf "/usr/src/${DKMS_MODULE}-1.0"

    udevadm control --reload-rules 2>/dev/null || true
    systemctl daemon-reload
    depmod -a 2>/dev/null || true

    echo ""
    echo -e "${GREEN}✓ Uninstallation complete${NC}"
    echo ""
    echo "The PCIe link will revert to Gen1 on next reboot."
    echo "To restore Gen2: sudo ./install.sh"
}

if [ "$DO_UNINSTALL" = true ]; then
    if [ "$EUID" -ne 0 ]; then
        echo -e "${RED}ERROR: Uninstallation requires root${NC}"
        echo "Usage: sudo ./install.sh --uninstall"
        exit 1
    fi
    do_uninstall
    exit 0
fi

# ==========================================
# Verify root
# ==========================================
if [ "$EUID" -ne 0 ]; then
    echo -e "${RED}ERROR: This script must be run as root${NC}"
    echo "Usage: sudo ./install.sh"
    exit 1
fi

detect_distro

echo -e "${BLUE}==========================================${NC}"
echo -e "${BLUE}  PHY Gen2 Injector - Installer v${DKMS_VERSION}${NC}"
echo -e "${BLUE}  CMP 30HX (TU116) PCIe Gen2 Unlock${NC}"
echo -e "${BLUE}==========================================${NC}"
echo ""
echo -e "  Distro: ${GREEN}${DISTRO_NAME}${NC}"
echo -e "  Pkg mgr: ${GREEN}${PKG_MGR}${NC}"
echo ""

# ==========================================
# 1. Check prerequisites
# ==========================================
echo -e "${YELLOW}[1/6]${NC} Checking prerequisites..."

MISSING_PKGS=()
KERNEL_VERSION=$(uname -r)

# Check kernel headers/devel
case "$PKG_MGR" in
    dnf)
        if [ ! -d "/lib/modules/${KERNEL_VERSION}/build" ]; then
            MISSING_PKGS+=("kernel-devel-${KERNEL_VERSION}")
        fi
        ;;
    apt)
        if [ ! -d "/lib/modules/${KERNEL_VERSION}/build" ]; then
            MISSING_PKGS+=("linux-headers-${KERNEL_VERSION}")
        fi
        ;;
    pacman)
        if [ ! -d "/lib/modules/${KERNEL_VERSION}/build" ]; then
            MISSING_PKGS+=("linux-headers")
        fi
        ;;
esac

# Check gcc
if ! command -v gcc &> /dev/null; then
    case "$PKG_MGR" in
        dnf)    MISSING_PKGS+=("gcc") ;;
        apt)    MISSING_PKGS+=("build-essential") ;;
        pacman) MISSING_PKGS+=("gcc") ;;
    esac
fi

# Check make
if ! command -v make &> /dev/null; then
    case "$PKG_MGR" in
        dnf)    MISSING_PKGS+=("make") ;;
        apt)    MISSING_PKGS+=("build-essential") ;;
        pacman) MISSING_PKGS+=("make") ;;
    esac
fi

# Check dkms
if ! command -v dkms &> /dev/null; then
    case "$PKG_MGR" in
        dnf)    MISSING_PKGS+=("dkms") ;;
        apt)    MISSING_PKGS+=("dkms") ;;
        pacman) MISSING_PKGS+=("dkms") ;;
    esac
fi

# Check GPU
if ! lspci -d 10de:2189 2>/dev/null | grep -q "CMP"; then
    echo -e "${YELLOW}⚠${NC} GPU CMP 30HX (10de:2189) not detected"
    echo "  Verify the GPU is connected and the nvidia driver is installed"
else
    echo -e "${GREEN}✓${NC} GPU CMP 30HX detected"
    lspci -d 10de:2189 | head -1 | sed 's/^/  /'
fi

# Check nvidia module
if lsmod | grep -q "^nvidia "; then
    echo -e "${GREEN}✓${NC} nvidia module loaded"
else
    echo -e "${YELLOW}⚠${NC} nvidia module not loaded"
    echo "  The service will wait up to 60s for it to load at boot"
fi

# Install missing packages
if [ ${#MISSING_PKGS[@]} -gt 0 ]; then
    echo ""
    echo -e "${YELLOW}⚠${NC} Missing packages: ${MISSING_PKGS[*]}"
    
    if [ "$DRY_RUN" = true ]; then
        echo -e "${RED}--dry-run${NC}: Packages would not be installed. Aborting."
        exit 1
    fi
    
    if [ "$AUTO_YES" = true ]; then
        echo "  Installing automatically (--yes)..."
    else
        echo -n "  Install now? [Y/n] "
        read -r REPLY
        if [[ "$REPLY" =~ ^[Nn] ]]; then
            echo -e "${RED}Installation cancelled.${NC}"
            echo "Install manually with:"
            case "$PKG_MGR" in
                dnf)    echo "  sudo dnf install ${MISSING_PKGS[*]}" ;;
                apt)    echo "  sudo apt install ${MISSING_PKGS[*]}" ;;
                pacman) echo "  sudo pacman -S ${MISSING_PKGS[*]}" ;;
            esac
            exit 1
        fi
    fi
    
    case "$PKG_MGR" in
        dnf)    dnf install -y "${MISSING_PKGS[@]}" ;;
        apt)    apt update && apt install -y "${MISSING_PKGS[@]}" ;;
        pacman) pacman -S --noconfirm "${MISSING_PKGS[@]}" ;;
        *)      echo -e "${RED}Unknown package manager. Install manually:${NC}"
                echo "  ${MISSING_PKGS[*]}"
                exit 1 ;;
    esac
    echo -e "${GREEN}✓${NC} Packages installed"
fi

# Re-check kernel headers after install
if [ ! -d "/lib/modules/${KERNEL_VERSION}/build" ]; then
    echo -e "${RED}ERROR: Kernel headers still not found for ${KERNEL_VERSION}${NC}"
    echo "You may need to reboot or install headers manually."
    exit 1
fi
echo -e "${GREEN}✓${NC} Kernel headers: ${KERNEL_VERSION}"
echo -e "${GREEN}✓${NC} gcc: $(gcc --version | head -1)"
echo -e "${GREEN}✓${NC} make: $(make --version | head -1)"
echo -e "${GREEN}✓${NC} dkms: $(dkms --version 2>&1 | head -1)"

if [ "$DRY_RUN" = true ]; then
    echo ""
    echo -e "${GREEN}✓ Dry-run complete: all prerequisites are OK${NC}"
    echo "  Run without --dry-run to install."
    exit 0
fi

echo ""

# ==========================================
# 2. Build the module
# ==========================================
echo -e "${YELLOW}[2/6]${NC} Building kernel module..."

# The kernel build system does not support spaces in paths.
# Copy to a space-free temp directory for building.
BUILD_DIR="/tmp/opencode/phy_gen2_build"
rm -rf "$BUILD_DIR"
mkdir -p "$BUILD_DIR"
cp "${SCRIPT_DIR}/${MODULE_NAME}.c" "${SCRIPT_DIR}/Makefile" "$BUILD_DIR/"

cd "$BUILD_DIR"
if make clean &> /dev/null; then
    echo "  Previous build cleaned"
fi

if ! make 2>&1 | tee /tmp/phy_gen2_build.log | grep -q "phy_gen2_injector.ko"; then
    echo -e "${RED}ERROR: Build failed${NC}"
    echo "Check /tmp/phy_gen2_build.log for details"
    exit 1
fi

if [ ! -f "${MODULE_NAME}.ko" ]; then
    echo -e "${RED}ERROR: ${MODULE_NAME}.ko not generated${NC}"
    exit 1
fi

# Copy built .ko back to the script directory
cp "${MODULE_NAME}.ko" "${SCRIPT_DIR}/"
cd "${SCRIPT_DIR}"

echo -e "${GREEN}✓${NC} Module built: ${MODULE_NAME}.ko"
ls -lh "${MODULE_NAME}.ko" | awk '{print "  Size: " $5}'

echo ""

# ==========================================
# 3. Install via DKMS
# ==========================================
echo -e "${YELLOW}[3/6]${NC} Installing via DKMS..."

DKMS_OK=true

# Create source directory
DKMS_SRC="/usr/src/${DKMS_MODULE}-${DKMS_VERSION}"
mkdir -p "$DKMS_SRC"

# Copy source files
cp "${MODULE_NAME}.c" "$DKMS_SRC/"
cp "Makefile" "$DKMS_SRC/"

# Create dkms.conf
cat > "$DKMS_SRC/dkms.conf" << EOF
PACKAGE_NAME="${DKMS_MODULE}"
PACKAGE_VERSION="${DKMS_VERSION}"
AUTOINSTALL=yes

BUILT_MODULE_NAME[0]="${MODULE_NAME}"
DEST_MODULE_LOCATION[0]=/updates/dkms

MAKE[0]="make -C \${kernel_source_dir} M=\${source_dir} modules"
CLEAN[0]="make -C \${kernel_source_dir} M=\${source_dir} clean"
EOF

echo "  dkms.conf created"

# Register with DKMS (ignore if already exists)
dkms add -m "$DKMS_MODULE" -v "$DKMS_VERSION" 2>&1 | grep -v "already" || true

# Build and install (check real exit code, not grep output)
if dkms build -m "$DKMS_MODULE" -v "$DKMS_VERSION" --force > /tmp/dkms_build.log 2>&1; then
    dkms install -m "$DKMS_MODULE" -v "$DKMS_VERSION" --force 2>&1 | tail -3
    echo -e "${GREEN}✓${NC} Module installed via DKMS"
    echo "  Will be rebuilt automatically on kernel updates"
else
    echo -e "${YELLOW}⚠${NC} DKMS build failed, installing manually..."
    echo "  See /tmp/dkms_build.log for details"
    DKMS_OK=false
fi

# If DKMS failed, install manually
if [ "$DKMS_OK" != "true" ]; then
    mkdir -p "/lib/modules/${KERNEL_VERSION}/updates/dkms"
    cp "${MODULE_NAME}.ko" "/lib/modules/${KERNEL_VERSION}/updates/dkms/"
    depmod -a
    echo -e "${GREEN}✓${NC} Module installed manually"
fi

echo ""

# ==========================================
# 4. Create helper script
# ==========================================
echo -e "${YELLOW}[4/6]${NC} Creating helper script..."

cat > "${INSTALL_DIR}/${SERVICE_NAME}.sh" << 'EOF'
#!/bin/bash
# phy-gen2-injector.sh - Wait for nvidia module and inject PHY Gen2
# Used by phy-gen2-injector.service

MAX_WAIT=60

# If the CMP 30HX is not present, there is nothing to do.
# Exit 0 (success) so the service does not show as failed on machines
# without the card. The udev rule handles hotplug when the card appears.
# NOTE: lspci -d returns exit 0 even with no matches, so we must check
# that the OUTPUT is empty, not the exit code.
if [ -z "$(lspci -d 10de:2189 2>/dev/null)" ]; then
    logger -t phy-gen2-injector "CMP 30HX not present, nothing to do"
    exit 0
fi

# Wait for nvidia module to be loaded
for i in $(seq 1 $MAX_WAIT); do
    if lsmod | grep -q "^nvidia "; then
        break
    fi
    sleep 1
done

# Check if nvidia is loaded
if ! lsmod | grep -q "^nvidia "; then
    logger -t phy-gen2-injector "ERROR: nvidia module not loaded after ${MAX_WAIT}s"
    exit 1
fi

# Check if module is already loaded
if lsmod | grep -q "^phy_gen2_injector "; then
    logger -t phy-gen2-injector "phy_gen2_injector already loaded"
    exit 0
fi

# Inject using modprobe (DKMS-managed) or insmod (manual)
if command -v modprobe &> /dev/null && modinfo phy_gen2_injector &> /dev/null; then
    if modprobe phy_gen2_injector 2>&1; then
        logger -t phy-gen2-injector "SUCCESS: PHY Gen2 injected (modprobe)"
        exit 0
    fi
fi

# Fallback to insmod
MODULE_PATH="/lib/modules/$(uname -r)/updates/dkms/phy_gen2_injector.ko"
if [ ! -f "$MODULE_PATH" ]; then
    MODULE_PATH="/lib/modules/$(uname -r)/kernel/drivers/misc/phy_gen2_injector.ko"
fi

if [ -f "$MODULE_PATH" ]; then
    if insmod "$MODULE_PATH" 2>&1; then
        logger -t phy-gen2-injector "SUCCESS: PHY Gen2 injected (insmod)"
        exit 0
    fi
fi

logger -t phy-gen2-injector "ERROR: Could not load phy_gen2_injector"
exit 1
EOF

chmod +x "${INSTALL_DIR}/${SERVICE_NAME}.sh"
echo -e "${GREEN}✓${NC} Script created: ${INSTALL_DIR}/${SERVICE_NAME}.sh"

echo ""

# ==========================================
# 5. Create systemd service
# ==========================================
echo -e "${YELLOW}[5/6]${NC} Creating systemd service..."

cat > "${SYSTEMD_DIR}/${SERVICE_NAME}.service" << EOF
[Unit]
Description=PHY Gen2 Injector for NVIDIA CMP 30HX
After=multi-user.target
Wants=multi-user.target

[Service]
Type=oneshot
ExecStart=${INSTALL_DIR}/${SERVICE_NAME}.sh
RemainAfterExit=yes

[Install]
WantedBy=multi-user.target
EOF

systemctl daemon-reload
systemctl enable "$SERVICE_NAME"
echo -e "${GREEN}✓${NC} Service enabled: ${SERVICE_NAME}.service"

echo ""

# ==========================================
# 5b. udev rule for hotplug (load module when card is detected)
# ==========================================
echo -e "${YELLOW}[5b]${NC} Creating udev rule for hotplug detection..."

UDEV_RULE="/etc/udev/rules.d/99-phy-gen2-injector.rules"
cat > "$UDEV_RULE" << 'EOF'
# Load phy_gen2_injector when a CMP 30HX (10de:2189) is detected.
# Covers hotplug: the systemd service handles boot, this handles the card
# appearing later without a reboot.
SUBSYSTEM=="pci", ATTR{vendor}=="0x10de", ATTR{device}=="0x2189", ACTION=="add", RUN+="/sbin/modprobe phy_gen2_injector"
EOF
chmod 644 "$UDEV_RULE"
udevadm control --reload-rules 2>/dev/null || true
udevadm trigger --subsystem-match=pci 2>/dev/null || true
echo -e "${GREEN}✓${NC} udev rule created: $UDEV_RULE"

echo ""

# ==========================================
# 6. Final verification
# ==========================================
echo -e "${YELLOW}[6/6]${NC} Final verification..."

# Check if module can be loaded
if lsmod | grep -q "^${MODULE_NAME} "; then
    echo -e "${GREEN}✓${NC} Module already loaded"
else
    echo "  Attempting to load module..."
    if systemctl start "$SERVICE_NAME" 2>&1; then
        sleep 2
        if lsmod | grep -q "^${MODULE_NAME} "; then
            echo -e "${GREEN}✓${NC} Module loaded successfully"
        else
            echo -e "${YELLOW}⚠${NC} Module not loaded (may be normal if link is already Gen2)"
        fi
    fi
fi

# Check link speed (CMP 30HX BDF detected dynamically)
CMP_BDF=$(lspci -d 10de:2189 -D 2>/dev/null | awk '{print $1}' | head -1)
if [ -n "$CMP_BDF" ] && [ -f "/sys/bus/pci/devices/${CMP_BDF}/current_link_speed" ]; then
    LINK_SPEED=$(cat "/sys/bus/pci/devices/${CMP_BDF}/current_link_speed")
    LINK_WIDTH=$(cat "/sys/bus/pci/devices/${CMP_BDF}/current_link_width")
    echo ""
    echo "  CMP 30HX BDF: ${CMP_BDF}"
    echo "  Current PCIe link: ${LINK_SPEED} x${LINK_WIDTH}"
    if echo "$LINK_SPEED" | grep -q "5.0"; then
        echo -e "  ${GREEN}✓ Gen2 active (5.0 GT/s)${NC}"
    else
        echo -e "  ${YELLOW}⚠ Link at Gen1 (2.5 GT/s) - the service will activate it at boot${NC}"
    fi
fi

echo ""
echo -e "${BLUE}==========================================${NC}"
echo -e "${GREEN}  Installation complete${NC}"
echo -e "${BLUE}==========================================${NC}"
echo ""
echo "Useful commands:"
echo "  systemctl status ${SERVICE_NAME}     # Check service status"
echo "  journalctl -u ${SERVICE_NAME} -f     # View logs in real time"
echo "  sudo systemctl start ${SERVICE_NAME} # Run manually"
echo "  sudo ./install.sh --uninstall        # Uninstall"
echo ""
echo "The PCIe link will be activated automatically at boot."
echo ""