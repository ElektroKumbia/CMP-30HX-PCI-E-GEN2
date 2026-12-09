#!/bin/bash
#
# install.sh - PHY Gen2 Injector installer for NVIDIA CMP 30HX (TU116) v2.0
#
# Usage:
#   sudo ./install.sh              Full installation
#   sudo ./install.sh --dry-run    Show the plan, change nothing
#   sudo ./install.sh --uninstall  Full uninstallation
#   sudo ./install.sh --yes        Auto-answer yes to prompts
#   sudo ./install.sh --help       Help
#
# v2.0 improvements over v1.1:
#   - --dry-run is fully non-invasive and reports the complete plan
#   - Idempotent: safe to re-run, detects previous installs, no duplicates
#   - Dependency detection separated from installation (explicit approval)
#   - Driver/kernel compatibility matrix (tested / untested / incompatible)
#   - Secure Boot detection with MOK guidance (never auto-disables)
#   - Uninstall removes only project files and reports every error
#
# Supported distros: Debian/Ubuntu, Fedora/Nobara, Arch Linux
# Documentation: README.md (EN), README.es.md (ES), README.vi.md (VI)
#

set -euo pipefail

# Colors (disabled when not a TTY)
if [ -t 1 ]; then
    RED='\033[0;31m'; GREEN='\033[0;32m'; YELLOW='\033[1;33m'
    BLUE='\033[0;34m'; NC='\033[0m'
else
    RED=''; GREEN=''; YELLOW=''; BLUE=''; NC=''
fi

# Paths and identity (overridable via environment for testing)
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
MODULE_NAME="phy_gen2_injector"
DKMS_MODULE="phy-gen2-injector"
DKMS_VERSION="2.0"
SERVICE_NAME="phy-gen2-injector"
INSTALL_DIR="${INSTALL_DIR:-/usr/local/bin}"
SYSTEMD_DIR="${SYSTEMD_DIR:-/etc/systemd/system}"
UDEV_RULE="${UDEV_RULE:-/etc/udev/rules.d/99-phy-gen2-injector.rules}"
HELPER="${INSTALL_DIR}/${SERVICE_NAME}.sh"
VERSION_FILE="${VERSION_FILE:-/var/lib/${DKMS_MODULE}/version}"
DKMS_SRC_DIR="${DKMS_SRC_DIR:-/usr/src}"
MODULES_DIR="${MODULES_DIR:-/lib/modules}"
OS_RELEASE="${OS_RELEASE:-/etc/os-release}"

# Flags
DO_UNINSTALL=false
DRY_RUN=false
AUTO_YES=false
NO_DEPS=false

for arg in "$@"; do
    case "$arg" in
        --uninstall) DO_UNINSTALL=true ;;
        --dry-run)   DRY_RUN=true ;;
        --yes|-y)    AUTO_YES=true ;;
        --no-deps)   NO_DEPS=true ;;
        --help|-h)
            sed -n '2,20p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'
            exit 0
            ;;
        *)
            echo -e "${RED}Unknown option: $arg${NC}" >&2
            echo "Use --help to see available options" >&2
            exit 1
            ;;
    esac
done

# Run a command, or just print it in dry-run mode.
run() {
    if [ "$DRY_RUN" = true ]; then
        echo "  [dry-run] would run: $*"
    else
        "$@"
    fi
}

# Ask for confirmation (auto-yes when --yes or non-interactive).
confirm() {
    local prompt="$1"
    if [ "$AUTO_YES" = true ]; then
        return 0
    fi
    if [ ! -t 0 ]; then
        echo -e "${RED}Confirmation required but no TTY; aborting.${NC}" >&2
        return 1
    fi
    echo -n "$prompt [Y/n] "
    local reply
    read -r reply
    [[ "$reply" =~ ^[Nn] ]] && return 1
    return 0
}

# ==========================================
# Distro detection
# ==========================================
DISTRO_ID="unknown"
DISTRO_NAME="Unknown Linux"
DISTRO_LIKE=""
PKG_MGR="unknown"

detect_distro() {
    if [ -f "$OS_RELEASE" ]; then
        # shellcheck disable=SC1090
        . "$OS_RELEASE"
        DISTRO_ID="${ID:-unknown}"
        DISTRO_NAME="${PRETTY_NAME:-$DISTRO_ID}"
        DISTRO_LIKE="${ID_LIKE:-}"
    fi

    case "$DISTRO_ID" in
        fedora|nobara|rhel|centos|rocky|almalinux) PKG_MGR="dnf" ;;
        debian|ubuntu|mint|pop|elementary|zorin)  PKG_MGR="apt" ;;
        arch|manjaro|endeavouros)                  PKG_MGR="pacman" ;;
        *)
            case "$DISTRO_LIKE" in
                *fedora*|*rhel*) PKG_MGR="dnf" ;;
                *debian*|*ubuntu*) PKG_MGR="apt" ;;
                *arch*) PKG_MGR="pacman" ;;
            esac
            ;;
    esac
}

# Package name for a logical dependency on the current distro.
dep_package() {
    local dep="$1"
    case "$PKG_MGR" in
        dnf)
            case "$dep" in
                headers) echo "kernel-devel-$(uname -r)" ;;
                toolchain) echo "gcc make" ;;
                dkms) echo "dkms" ;;
            esac ;;
        apt)
            case "$dep" in
                headers) echo "linux-headers-$(uname -r)" ;;
                toolchain) echo "build-essential" ;;
                dkms) echo "dkms" ;;
            esac ;;
        pacman)
            case "$dep" in
                headers) echo "linux-headers" ;;
                toolchain) echo "base-devel" ;;
                dkms) echo "dkms" ;;
            esac ;;
        *) echo "" ;;
    esac
}

# ==========================================
# Dependency detection (no installation)
# ==========================================
# Populates MISSING_PKGS with the packages that would be installed.
MISSING_PKGS=()

detect_dependencies() {
    MISSING_PKGS=()
    local kernel_version pkg
    kernel_version="$(uname -r)"

    # Kernel headers / build directory
    if [ ! -d "${MODULES_DIR}/${kernel_version}/build" ]; then
        pkg="$(dep_package headers)"
        if [ -n "$pkg" ]; then
            MISSING_PKGS+=("$pkg")
        else
            MISSING_PKGS+=("kernel-headers-$(uname -r) [unknown distro: install manually]")
        fi
    fi

    # Toolchain (gcc + make)
    if ! command -v gcc >/dev/null 2>&1 || ! command -v make >/dev/null 2>&1; then
        pkg="$(dep_package toolchain)"
        if [ -n "$pkg" ]; then
            MISSING_PKGS+=("$pkg")
        else
            MISSING_PKGS+=("gcc make [unknown distro: install manually]")
        fi
    fi

    # DKMS
    if ! command -v dkms >/dev/null 2>&1; then
        pkg="$(dep_package dkms)"
        if [ -n "$pkg" ]; then
            MISSING_PKGS+=("$pkg")
        else
            MISSING_PKGS+=("dkms [unknown distro: install manually]")
        fi
    fi
}

# ==========================================
# Compatibility matrix (driver x kernel)
# ==========================================
# Returns: "tested", "untested", or "incompatible".
#
# Tested combinations (verified by build and/or physical testing):
#   - Debian 13 (trixie), kernel 6.12.x, NVIDIA 620.x
#   - Nobara/Fedora, kernel 7.3.x, NVIDIA 620.x
# Everything else is "untested" (not claimed compatible).
# No combination is marked "incompatible" unless a real failure is found.
check_compatibility() {
    local kernel_version kmajor
    kernel_version="$(uname -r)"
    kmajor="$(echo "$kernel_version" | cut -d. -f1)"

    # Build-verified and project-used kernel series:
    #   6.12.x -> Debian 13 (c3po), v1.1 physically tested, v2.0 builds
    #   7.3.x  -> Nobara/Fedora, v1.1 physically tested, v2.0 builds
    # Everything else is "untested" (not claimed compatible).
    case "$kernel_version" in
        6.12.*|7.3.*) echo "tested" ;;
        *)
            if [ "$kmajor" -ge 6 ] 2>/dev/null; then
                echo "untested"
            else
                echo "untested"
            fi
            ;;
    esac
}

# ==========================================
# Secure Boot detection
# ==========================================
check_secure_boot() {
    if command -v mokutil >/dev/null 2>&1; then
        if mokutil --sb-state 2>/dev/null | grep -qi "SecureBoot enabled"; then
            echo "enabled"
            return
        fi
    fi
    # Fallback: check EFI variable directly (needs root)
    if [ -r /sys/firmware/efi/efivars/SecureBoot-8be4df61-06aa-11d2-93d2-00c04fbd652c ]; then
        local val
        val="$(od -An -tx1 /sys/firmware/efi/efivars/SecureBoot-8be4df61-06aa-11d2-93d2-00c04fbd652c 2>/dev/null | tr -d ' \n' | tail -c 2 || echo "")"
        if [ "$val" = "01" ]; then
            echo "enabled"
            return
        fi
    fi
    echo "disabled"
}

# ==========================================
# GPU detection
# ==========================================
# Prints BDFs of all CMP 30HX found (one per line). Empty if none.
detect_gpus() {
    if command -v lspci >/dev/null 2>&1; then
        lspci -d 10de:2189 -D 2>/dev/null | awk '{print $1}' || true
    fi
}

# ==========================================
# Uninstallation (complete, reports errors)
# ==========================================
UNINSTALL_ERRORS=0

do_uninstall() {
    echo -e "${BLUE}==========================================${NC}"
    echo -e "${BLUE}  PHY Gen2 Injector - UNINSTALL v${DKMS_VERSION}${NC}"
    echo -e "${BLUE}==========================================${NC}"
    echo ""

    # 1. Stop and disable the service
    if systemctl is-active --quiet "$SERVICE_NAME" 2>/dev/null; then
        echo "  Stopping service..."
        if ! systemctl stop "$SERVICE_NAME"; then
            echo -e "  ${RED}ERROR: failed to stop service${NC}" >&2
            UNINSTALL_ERRORS=$((UNINSTALL_ERRORS + 1))
        fi
    fi
    if systemctl is-enabled --quiet "$SERVICE_NAME" 2>/dev/null; then
        echo "  Disabling service..."
        if ! systemctl disable "$SERVICE_NAME"; then
            echo -e "  ${RED}ERROR: failed to disable service${NC}" >&2
            UNINSTALL_ERRORS=$((UNINSTALL_ERRORS + 1))
        fi
    fi

    # 2. Remove the loaded module
    if lsmod 2>/dev/null | grep -q "^${MODULE_NAME} "; then
        echo "  Removing loaded module..."
        if ! rmmod "$MODULE_NAME"; then
            echo -e "  ${RED}ERROR: failed to rmmod ${MODULE_NAME}${NC}" >&2
            UNINSTALL_ERRORS=$((UNINSTALL_ERRORS + 1))
        fi
    fi

    # 3. Remove from DKMS (all versions of this project)
    if command -v dkms >/dev/null 2>&1; then
        local ver
        for ver in "$DKMS_VERSION" "1.1" "1.0"; do
            if dkms status 2>/dev/null | grep -q "${DKMS_MODULE}/${ver}"; then
                echo "  Removing DKMS ${DKMS_MODULE}/${ver}..."
                if ! dkms remove -m "$DKMS_MODULE" -v "$ver" --all; then
                    echo -e "  ${RED}ERROR: failed to dkms remove ${ver}${NC}" >&2
                    UNINSTALL_ERRORS=$((UNINSTALL_ERRORS + 1))
                fi
            fi
        done
    fi

    # 4. Remove project files (only files belonging to this project)
    echo "  Removing project files..."
    local f
    for f in "${SYSTEMD_DIR}/${SERVICE_NAME}.service" \
             "$HELPER" \
             "$UDEV_RULE"; do
        if [ -e "$f" ]; then
            if rm -f "$f"; then
                echo "    removed $f"
            else
                echo -e "    ${RED}ERROR: could not remove $f${NC}" >&2
                UNINSTALL_ERRORS=$((UNINSTALL_ERRORS + 1))
            fi
        fi
    done

    # Remove DKMS source trees for this project only
    local src
    for src in "${DKMS_SRC_DIR}"/${DKMS_MODULE}-*; do
        [ -e "$src" ] || continue
        if rm -rf "$src"; then
            echo "    removed $src"
        else
            echo -e "    ${RED}ERROR: could not remove $src${NC}" >&2
            UNINSTALL_ERRORS=$((UNINSTALL_ERRORS + 1))
        fi
    done

    # Remove version marker
    rm -f "$VERSION_FILE" 2>/dev/null || true
    rmdir "$(dirname "$VERSION_FILE")" 2>/dev/null || true

    # 5. Reload systemd/udev
    systemctl daemon-reload 2>/dev/null || true
    if command -v udevadm >/dev/null 2>&1; then
        udevadm control --reload-rules 2>/dev/null || true
    fi
    depmod -a 2>/dev/null || true

    echo ""
    if [ "$UNINSTALL_ERRORS" -eq 0 ]; then
        echo -e "${GREEN}✓ Uninstallation complete${NC}"
    else
        echo -e "${YELLOW}⚠ Uninstallation finished with ${UNINSTALL_ERRORS} error(s)${NC}"
    fi
    echo ""
    echo "The PCIe link will revert to Gen1 on next reboot."
    echo "To restore Gen2: sudo ./install.sh"
}

# ==========================================
# Dry-run plan (fully non-invasive)
# ==========================================
do_dry_run() {
    echo -e "${BLUE}==========================================${NC}"
    echo -e "${BLUE}  PHY Gen2 Injector - DRY RUN v${DKMS_VERSION}${NC}"
    echo -e "${BLUE}  (no changes will be made)${NC}"
    echo -e "${BLUE}==========================================${NC}"
    echo ""
    echo "  Distro:    $DISTRO_NAME ($PKG_MGR)"
    echo "  Kernel:    $(uname -r)"
    echo ""

    # GPU
    local gpus
    gpus="$(detect_gpus)"
    if [ -z "$gpus" ]; then
        echo -e "  ${YELLOW}⚠${NC} No CMP 30HX (10de:2189) detected"
    else
        echo -e "  ${GREEN}✓${NC} CMP 30HX detected:"
        printf '%s\n' "$gpus" | sed 's/^/      /'
    fi
    echo ""

    # Dependencies
    detect_dependencies
    if [ ${#MISSING_PKGS[@]} -eq 0 ]; then
        echo -e "  ${GREEN}✓${NC} All dependencies present"
    else
        echo -e "  ${YELLOW}⚠${NC} Missing packages: ${MISSING_PKGS[*]}"
        echo "      would install: $PKG_MGR install ${MISSING_PKGS[*]}"
    fi
    echo ""

    # Compatibility
    local compat
    compat="$(check_compatibility)"
    echo "  Compatibility: $compat"
    echo ""

    # Secure Boot
    local sb
    sb="$(check_secure_boot)"
    echo "  Secure Boot: $sb"
    if [ "$sb" = "enabled" ]; then
        echo "      module would need MOK signing to load"
    fi
    echo ""

    # Files that would be created/modified
    echo "  Files that would be created/modified:"
    echo "      $HELPER"
    echo "      ${SYSTEMD_DIR}/${SERVICE_NAME}.service"
    echo "      $UDEV_RULE"
    echo "      ${DKMS_SRC_DIR}/${DKMS_MODULE}-${DKMS_VERSION}/ (DKMS source)"
    echo ""

    # DKMS + service
    echo "  DKMS entry that would be registered:"
    echo "      ${DKMS_MODULE}/${DKMS_VERSION}"
    echo ""
    echo "  Service that would be enabled:"
    echo "      ${SERVICE_NAME}.service"
    echo ""

    echo -e "${GREEN}✓ Dry-run complete: no changes made${NC}"
    echo "  Run without --dry-run to install."
}

# ==========================================
# Helper script (installed to /usr/local/bin)
# ==========================================
write_helper() {
    cat > "$HELPER" << 'HELPER_EOF'
#!/bin/bash
# phy-gen2-injector.sh - Wait for nvidia module and inject PHY Gen2
# Used by phy-gen2-injector.service (v2.0)

MAX_WAIT=60

# If the CMP 30HX is not present, there is nothing to do.
# Exit 0 so the service does not show as failed on machines without the
# card. The udev rule handles hotplug when the card appears.
# NOTE: lspci -d returns exit 0 even with no matches, so we must check
# that the OUTPUT is empty, not the exit code.
if [ -z "$(lspci -d 10de:2189 2>/dev/null)" ]; then
    logger -t phy-gen2-injector "CMP 30HX not present, nothing to do"
    exit 0
fi

# Best-effort: wait for the nvidia module so the injection happens after
# nvidia init (nvidia forces Gen1 during its init). But do NOT fail if
# nvidia is not loaded: the module calls pci_enable_device() itself and the
# injection works without nvidia. Many CMP 30HX setups (mining) run with no
# nvidia driver at all, so requiring it would make the service fail.
for i in $(seq 1 "$MAX_WAIT"); do
    if lsmod | grep -q "^nvidia "; then
        break
    fi
    sleep 1
done

if ! lsmod | grep -q "^nvidia "; then
    logger -t phy-gen2-injector "nvidia not loaded after ${MAX_WAIT}s; injecting anyway (module enables the device itself)"
fi

# Check if the module is already loaded
if lsmod | grep -q "^phy_gen2_injector "; then
    logger -t phy-gen2-injector "phy_gen2_injector already loaded"
    exit 0
fi

# Inject using modprobe (DKMS-managed) or insmod (manual)
if command -v modprobe >/dev/null 2>&1 && modinfo phy_gen2_injector >/dev/null 2>&1; then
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
HELPER_EOF
    chmod +x "$HELPER"
}

# ==========================================
# Main installation flow
# ==========================================
do_install() {
    echo -e "${BLUE}==========================================${NC}"
    echo -e "${BLUE}  PHY Gen2 Injector - Installer v${DKMS_VERSION}${NC}"
    echo -e "${BLUE}  CMP 30HX (TU116) PCIe Gen2 Unlock${NC}"
    echo -e "${BLUE}==========================================${NC}"
    echo ""
    echo -e "  Distro: ${GREEN}${DISTRO_NAME}${NC} (${PKG_MGR})"
    echo -e "  Kernel: ${GREEN}$(uname -r)${NC}"
    echo ""

    # --- 1. Dependencies ---
    echo -e "${YELLOW}[1/6]${NC} Checking dependencies..."
    detect_dependencies
    if [ ${#MISSING_PKGS[@]} -gt 0 ]; then
        echo -e "  ${YELLOW}⚠${NC} Missing packages: ${MISSING_PKGS[*]}"
        if [ "$NO_DEPS" = true ]; then
            echo -e "  ${RED}--no-deps set; aborting. Install manually:${NC}"
            echo "    $PKG_MGR install ${MISSING_PKGS[*]}"
            exit 1
        fi
        if confirm "  Install now?"; then
            case "$PKG_MGR" in
                dnf)    dnf install -y "${MISSING_PKGS[@]}" ;;
                apt)    apt update && apt install -y "${MISSING_PKGS[@]}" ;;
                pacman) pacman -S --noconfirm "${MISSING_PKGS[@]}" ;;
                *)      echo -e "${RED}Unknown package manager.${NC}" >&2; exit 1 ;;
            esac
            echo -e "  ${GREEN}✓${NC} Packages installed"
        else
            echo -e "  ${RED}Installation cancelled.${NC}"
            echo "  Install manually with:"
            case "$PKG_MGR" in
                dnf)    echo "    dnf install ${MISSING_PKGS[*]}" ;;
                apt)    echo "    apt install ${MISSING_PKGS[*]}" ;;
                pacman) echo "    pacman -S ${MISSING_PKGS[*]}" ;;
            esac
            exit 1
        fi
    else
        echo -e "  ${GREEN}✓${NC} All dependencies present"
    fi

    # Re-check kernel headers
    if [ ! -d "${MODULES_DIR}/$(uname -r)/build" ]; then
        echo -e "${RED}ERROR: Kernel headers still missing for $(uname -r)${NC}" >&2
        exit 1
    fi
    echo -e "  ${GREEN}✓${NC} Kernel headers: $(uname -r)"

    # --- 2. Compatibility ---
    echo -e "${YELLOW}[2/6]${NC} Checking compatibility..."
    local compat
    compat="$(check_compatibility)"
    case "$compat" in
        tested)        echo -e "  ${GREEN}✓${NC} Compatibility: tested combination" ;;
        untested)      echo -e "  ${YELLOW}⚠${NC} Compatibility: UNTESTED combination (proceed with caution)" ;;
        incompatible)  echo -e "  ${RED}✗${NC} Compatibility: INCOMPATIBLE - aborting" >&2; exit 1 ;;
    esac

    # --- 3. Secure Boot ---
    echo -e "${YELLOW}[3/6]${NC} Checking Secure Boot..."
    local sb
    sb="$(check_secure_boot)"
    if [ "$sb" = "enabled" ]; then
        echo -e "  ${YELLOW}⚠${NC} Secure Boot is ENABLED"
        echo "      The module will need MOK signing to load."
        echo "      See docs/SECURITY.md for signing instructions."
        echo "      (This installer will NOT disable Secure Boot.)"
    else
        echo -e "  ${GREEN}✓${NC} Secure Boot disabled"
    fi

    # --- 4. Build the module ---
    echo -e "${YELLOW}[4/6]${NC} Building kernel module..."
    local build_dir
    build_dir="$(mktemp -d)"
    # The kernel build system does not support spaces in paths.
    cp "${SCRIPT_DIR}/${MODULE_NAME}.c" "$build_dir/"
    cp "${SCRIPT_DIR}/Makefile" "$build_dir/"
    cp -r "${SCRIPT_DIR}/include" "$build_dir/"
    (
        cd "$build_dir"
        make 2>&1 | tee /tmp/phy_gen2_build.log
    )
    if [ ! -f "${build_dir}/${MODULE_NAME}.ko" ]; then
        echo -e "${RED}ERROR: Build failed (see /tmp/phy_gen2_build.log)${NC}" >&2
        rm -rf "$build_dir"
        exit 1
    fi
    echo -e "  ${GREEN}✓${NC} Module built: ${MODULE_NAME}.ko"

    # --- 5. Install via DKMS ---
    echo -e "${YELLOW}[5/6]${NC} Installing via DKMS..."
    local dkms_src="${DKMS_SRC_DIR}/${DKMS_MODULE}-${DKMS_VERSION}"
    mkdir -p "$dkms_src"
    cp "${build_dir}/${MODULE_NAME}.c" "$dkms_src/"
    cp "${build_dir}/Makefile" "$dkms_src/"
    cp -r "${build_dir}/include" "$dkms_src/"
    rm -rf "$build_dir"

    cat > "$dkms_src/dkms.conf" << DKMS_EOF
PACKAGE_NAME="${DKMS_MODULE}"
PACKAGE_VERSION="${DKMS_VERSION}"
AUTOINSTALL=yes

BUILT_MODULE_NAME[0]="${MODULE_NAME}"
DEST_MODULE_LOCATION[0]=/updates/dkms

MAKE[0]="make -C \${kernel_source_dir} M=\${source_dir} modules"
CLEAN[0]="make -C \${kernel_source_dir} M=\${source_dir} clean"
DKMS_EOF

    # Register with DKMS (idempotent: ignore "already exists")
    dkms add -m "$DKMS_MODULE" -v "$DKMS_VERSION" 2>&1 | grep -vi "already" || true

    if dkms build -m "$DKMS_MODULE" -v "$DKMS_VERSION" --force > /tmp/dkms_build.log 2>&1; then
        dkms install -m "$DKMS_MODULE" -v "$DKMS_VERSION" --force 2>&1 | tail -3
        echo -e "  ${GREEN}✓${NC} Module installed via DKMS"
    else
        echo -e "  ${YELLOW}⚠${NC} DKMS build failed, installing manually..."
        echo "      See /tmp/dkms_build.log"
        mkdir -p "${MODULES_DIR}/$(uname -r)/updates/dkms"
        # rebuild locally for manual install
        local manual_dir
        manual_dir="$(mktemp -d)"
        cp "${SCRIPT_DIR}/${MODULE_NAME}.c" "$manual_dir/"
        cp "${SCRIPT_DIR}/Makefile" "$manual_dir/"
        cp -r "${SCRIPT_DIR}/include" "$manual_dir/"
        (cd "$manual_dir" && make >/dev/null 2>&1)
        if [ -f "${manual_dir}/${MODULE_NAME}.ko" ]; then
            cp "${manual_dir}/${MODULE_NAME}.ko" "${MODULES_DIR}/$(uname -r)/updates/dkms/"
            depmod -a
            echo -e "  ${GREEN}✓${NC} Module installed manually"
        else
            echo -e "  ${RED}ERROR: manual install also failed${NC}" >&2
            rm -rf "$manual_dir"
            exit 1
        fi
        rm -rf "$manual_dir"
    fi

    # --- 6. Helper + service + udev ---
    echo -e "${YELLOW}[6/6]${NC} Installing helper, service and udev rule..."
    write_helper
    echo -e "  ${GREEN}✓${NC} Helper: $HELPER"

    cat > "${SYSTEMD_DIR}/${SERVICE_NAME}.service" << SERVICE_EOF
[Unit]
Description=PHY Gen2 Injector for NVIDIA CMP 30HX
After=multi-user.target
Wants=multi-user.target

[Service]
Type=oneshot
ExecStart=${HELPER}
RemainAfterExit=yes

[Install]
WantedBy=multi-user.target
SERVICE_EOF
    systemctl daemon-reload
    systemctl enable "$SERVICE_NAME"
    echo -e "  ${GREEN}✓${NC} Service enabled: ${SERVICE_NAME}.service"

    cat > "$UDEV_RULE" << 'UDEV_EOF'
# Load phy_gen2_injector when a CMP 30HX (10de:2189) is detected.
# Covers hotplug: the systemd service handles boot, this handles the
# card appearing later without a reboot.
SUBSYSTEM=="pci", ATTR{vendor}=="0x10de", ATTR{device}=="0x2189", ACTION=="add", RUN+="/sbin/modprobe phy_gen2_injector"
UDEV_EOF
    chmod 644 "$UDEV_RULE"
    udevadm control --reload-rules 2>/dev/null || true
    echo -e "  ${GREEN}✓${NC} udev rule: $UDEV_RULE"

    # Record installed version (idempotency marker)
    mkdir -p "$(dirname "$VERSION_FILE")"
    echo "${DKMS_VERSION}" > "$VERSION_FILE"

    echo ""
    echo -e "${BLUE}==========================================${NC}"
    echo -e "${GREEN}  Installation complete (v${DKMS_VERSION})${NC}"
    echo -e "${BLUE}==========================================${NC}"
    echo ""
    echo "Useful commands:"
    echo "  systemctl status ${SERVICE_NAME}      # service status"
    echo "  journalctl -u ${SERVICE_NAME} -f      # live logs"
    echo "  ./diagnose.sh                         # full diagnosis"
    echo "  sudo ./install.sh --uninstall         # uninstall"
    echo ""
}

# ==========================================
# Entry point
# ==========================================
detect_distro

if [ "$DO_UNINSTALL" = true ]; then
    if [ "$EUID" -ne 0 ]; then
        echo -e "${RED}ERROR: Uninstallation requires root${NC}" >&2
        echo "Usage: sudo ./install.sh --uninstall" >&2
        exit 1
    fi
    do_uninstall
    exit 0
fi

if [ "$DRY_RUN" = true ]; then
    do_dry_run
    exit 0
fi

if [ "$EUID" -ne 0 ]; then
    echo -e "${RED}ERROR: This script must be run as root${NC}" >&2
    echo "Usage: sudo ./install.sh" >&2
    exit 1
fi

do_install
