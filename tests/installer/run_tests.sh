#!/bin/bash
#
# run_tests.sh - Installer test suite for install.sh (v2.0)
#
# Uses simulated commands (fake lspci/dkms/systemctl/mokutil) and
# temporary sandbox directories. Never modifies the real system.
#
# Usage: ./run_tests.sh
#
# Tests that require root (full install/uninstall flow) are skipped
# automatically when not running as root.
#

set -u

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_DIR="$(cd "$SCRIPT_DIR/../.." && pwd)"
INSTALL_SH="$REPO_DIR/install.sh"

PASSED=0
FAILED=0
SKIPPED=0

pass() { printf '  \033[0;32mPASS\033[0m: %s\n' "$1"; PASSED=$((PASSED + 1)); }
fail() { printf '  \033[0;31mFAIL\033[0m: %s\n' "$1"; FAILED=$((FAILED + 1)); }
skip() { printf '  \033[0;33mSKIP\033[0m: %s\n' "$1"; SKIPPED=$((SKIPPED + 1)); }

# ------------------------------------------------------------------
# Sandbox setup: fake commands + overridable paths
# ------------------------------------------------------------------
SANDBOX=""

new_sandbox() {
    SANDBOX="$(mktemp -d)"
    mkdir -p "$SANDBOX/bin" "$SANDBOX/etc" "$SANDBOX/src" \
             "$SANDBOX/modules" "$SANDBOX/varlib" "$SANDBOX/localbin" \
             "$SANDBOX/udev"

    # Fake lspci: prints the contents of $SANDBOX/lspci_gpus (empty = none)
    cat > "$SANDBOX/bin/lspci" <<'EOF'
#!/bin/bash
[ -f "$SANDBOX/lspci_gpus" ] && cat "$SANDBOX/lspci_gpus"
exit 0
EOF
    chmod +x "$SANDBOX/bin/lspci"

    # Fake mokutil: prints $SANDBOX/mokutil_state for --sb-state
    cat > "$SANDBOX/bin/mokutil" <<'EOF'
#!/bin/bash
if [ "${1:-}" = "--sb-state" ] && [ -f "$SANDBOX/mokutil_state" ]; then
    cat "$SANDBOX/mokutil_state"
fi
exit 0
EOF
    chmod +x "$SANDBOX/bin/mokutil"

    # Fake dkms: prints $SANDBOX/dkms_status for "status"
    cat > "$SANDBOX/bin/dkms" <<'EOF'
#!/bin/bash
if [ "${1:-}" = "status" ] && [ -f "$SANDBOX/dkms_status" ]; then
    cat "$SANDBOX/dkms_status"
fi
exit 0
EOF
    chmod +x "$SANDBOX/bin/dkms"

    # Fake systemctl: is-enabled/is-active driven by $SANDBOX/svc_* files
    cat > "$SANDBOX/bin/systemctl" <<'EOF'
#!/bin/bash
cmd="${1:-}"
case "$cmd" in
    is-enabled) [ -f "$SANDBOX/svc_enabled" ] && exit 0 || exit 1 ;;
    is-active)  [ -f "$SANDBOX/svc_active" ] && exit 0 || exit 1 ;;
    *) exit 0 ;;
esac
EOF
    chmod +x "$SANDBOX/bin/systemctl"

    # Default: no GPU, secure boot disabled
    : > "$SANDBOX/lspci_gpus"
    echo "SecureBoot disabled" > "$SANDBOX/mokutil_state"
}

cleanup_sandbox() {
    [ -n "$SANDBOX" ] && rm -rf "$SANDBOX"
    SANDBOX=""
}

# Run install.sh inside the sandbox with overridden paths/PATH.
# Args: pass through to install.sh. Captures stdout+stderr to $SANDBOX/out.
run_install() {
    env SANDBOX="$SANDBOX" \
        PATH="$SANDBOX/bin:$PATH" \
        OS_RELEASE="$SANDBOX/etc/os-release" \
        MODULES_DIR="$SANDBOX/modules" \
        DKMS_SRC_DIR="$SANDBOX/src" \
        INSTALL_DIR="$SANDBOX/localbin" \
        SYSTEMD_DIR="$SANDBOX/etc" \
        UDEV_RULE="$SANDBOX/udev/99-phy-gen2-injector.rules" \
        VERSION_FILE="$SANDBOX/varlib/version" \
        bash "$INSTALL_SH" "$@" > "$SANDBOX/out" 2>&1
    return $?
}

# ------------------------------------------------------------------
# Tests
# ------------------------------------------------------------------

test_no_gpu() {
    new_sandbox
    : > "$SANDBOX/lspci_gpus"   # no GPU
    run_install --dry-run
    local rc=$?
    if [ $rc -eq 0 ] && grep -q "No CMP 30HX" "$SANDBOX/out"; then
        pass "no GPU: dry-run warns and exits 0"
    else
        fail "no GPU: expected warning + exit 0 (rc=$rc)"
    fi
    cleanup_sandbox
}

test_one_gpu() {
    new_sandbox
    echo "0000:01:00.0 3D controller: NVIDIA Corporation TU116 [CMP 30HX] [10de:2189] (rev a1)" > "$SANDBOX/lspci_gpus"
    run_install --dry-run
    local rc=$?
    if [ $rc -eq 0 ] && grep -q "0000:01:00.0" "$SANDBOX/out"; then
        pass "one GPU: dry-run lists the BDF"
    else
        fail "one GPU: expected BDF in output (rc=$rc)"
    fi
    cleanup_sandbox
}

test_two_gpus() {
    new_sandbox
    cat > "$SANDBOX/lspci_gpus" <<'EOF'
0000:01:00.0 3D controller: NVIDIA Corporation TU116 [CMP 30HX] [10de:2189] (rev a1)
0000:02:00.0 3D controller: NVIDIA Corporation TU116 [CMP 30HX] [10de:2189] (rev a1)
EOF
    run_install --dry-run
    local rc=$?
    local n
    n="$(grep -c "0000:0" "$SANDBOX/out" || true)"
    if [ $rc -eq 0 ] && [ "$n" -ge 2 ]; then
        pass "two GPUs: dry-run lists both BDFs"
    else
        fail "two GPUs: expected 2 BDFs (rc=$rc, found=$n)"
    fi
    cleanup_sandbox
}

test_secure_boot_enabled() {
    new_sandbox
    echo "SecureBoot enabled" > "$SANDBOX/mokutil_state"
    run_install --dry-run
    local rc=$?
    if [ $rc -eq 0 ] && grep -q "Secure Boot: enabled" "$SANDBOX/out" && grep -qi "MOK" "$SANDBOX/out"; then
        pass "secure boot enabled: reported with MOK guidance"
    else
        fail "secure boot: expected enabled + MOK guidance (rc=$rc)"
    fi
    cleanup_sandbox
}

test_unknown_distro() {
    new_sandbox
    cat > "$SANDBOX/etc/os-release" <<'EOF'
ID=weirdos
PRETTY_NAME="WeirdOS 1.0"
EOF
    run_install --dry-run
    local rc=$?
    if [ $rc -eq 0 ] && grep -q "WeirdOS" "$SANDBOX/out"; then
        pass "unknown distro: handled gracefully"
    else
        fail "unknown distro: expected graceful handling (rc=$rc)"
    fi
    cleanup_sandbox
}

test_missing_deps() {
    new_sandbox
    # Realistic Fedora distro so dep_package resolves real package names
    cat > "$SANDBOX/etc/os-release" <<'EOF'
ID=fedora
PRETTY_NAME="Fedora 44"
EOF
    # MODULES_DIR has no build/ dir -> headers missing
    run_install --dry-run
    local rc=$?
    if [ $rc -eq 0 ] && grep -q "Missing packages" "$SANDBOX/out" && grep -q "kernel-devel" "$SANDBOX/out"; then
        pass "missing deps: dry-run lists missing packages"
    else
        fail "missing deps: expected missing-package report (rc=$rc)"
    fi
    cleanup_sandbox
}

test_paths_with_spaces() {
    new_sandbox
    # Recreate sandbox under a path with spaces
    local spaced="$SANDBOX/path with spaces"
    mkdir -p "$spaced/bin" "$spaced/etc" "$spaced/src" "$spaced/modules" \
             "$spaced/varlib" "$spaced/localbin" "$spaced/udev"
    cp "$SANDBOX/bin/"* "$spaced/bin/" 2>/dev/null || true
    : > "$spaced/lspci_gpus"
    echo "0000:01:00.0 3D controller: NVIDIA [10de:2189]" > "$spaced/lspci_gpus"
    echo "SecureBoot disabled" > "$spaced/mokutil_state"

    env SANDBOX="$spaced" \
        PATH="$spaced/bin:$PATH" \
        OS_RELEASE="$spaced/etc/os-release" \
        MODULES_DIR="$spaced/modules" \
        DKMS_SRC_DIR="$spaced/src" \
        INSTALL_DIR="$spaced/localbin" \
        SYSTEMD_DIR="$spaced/etc" \
        UDEV_RULE="$spaced/udev/99-phy-gen2-injector.rules" \
        VERSION_FILE="$spaced/varlib/version" \
        bash "$INSTALL_SH" --dry-run > "$spaced/out" 2>&1
    local rc=$?
    if [ $rc -eq 0 ] && grep -q "0000:01:00.0" "$spaced/out"; then
        pass "paths with spaces: dry-run works"
    else
        fail "paths with spaces: expected success (rc=$rc)"
    fi
    rm -rf "$SANDBOX"
    SANDBOX=""
}

test_dry_run_no_side_effects() {
    new_sandbox
    echo "0000:01:00.0 3D controller: NVIDIA [10de:2189]" > "$SANDBOX/lspci_gpus"
    run_install --dry-run
    local rc=$?
    # No files should have been created in the sandbox target dirs
    local created=0
    [ -e "$SANDBOX/localbin/phy-gen2-injector.sh" ] && created=1
    [ -e "$SANDBOX/etc/phy-gen2-injector.service" ] && created=1
    [ -e "$SANDBOX/src/phy-gen2-injector-2.0" ] && created=1
    if [ $rc -eq 0 ] && [ $created -eq 0 ]; then
        pass "dry-run: no files created (non-invasive)"
    else
        fail "dry-run: side effects detected (rc=$rc, created=$created)"
    fi
    cleanup_sandbox
}

# ------------------------------------------------------------------
# Root-only tests (full install/uninstall flow)
# ------------------------------------------------------------------
test_install_idempotent() {
    if [ "$(id -u)" -ne 0 ]; then
        skip "install idempotency (requires root)"
        return
    fi
    new_sandbox
    echo "0000:01:00.0 3D controller: NVIDIA [10de:2189]" > "$SANDBOX/lspci_gpus"
    run_install --yes
    local rc1=$?
    run_install --yes
    local rc2=$?
    # Service file should exist exactly once (not duplicated)
    local svc_count
    svc_count="$(ls "$SANDBOX/etc/" 2>/dev/null | grep -c "phy-gen2-injector.service" || true)"
    if [ $rc1 -eq 0 ] && [ $rc2 -eq 0 ] && [ "$svc_count" -le 1 ]; then
        pass "install idempotency: re-run does not duplicate service"
    else
        fail "install idempotency: rc1=$rc1 rc2=$rc2 svc=$svc_count"
    fi
    cleanup_sandbox
}

# ------------------------------------------------------------------
# Main
# ------------------------------------------------------------------
echo "=========================================="
echo "  Installer test suite (install.sh v2.0)"
echo "=========================================="
echo ""

echo "[Dry-run / detection tests]"
test_no_gpu
test_one_gpu
test_two_gpus
test_secure_boot_enabled
test_unknown_distro
test_missing_deps
test_paths_with_spaces
test_dry_run_no_side_effects
echo ""

echo "[Flow tests]"
test_install_idempotent
echo ""

echo "=========================================="
printf "  Results: %d passed, %d failed, %d skipped\n" "$PASSED" "$FAILED" "$SKIPPED"
echo "=========================================="
[ "$FAILED" -eq 0 ] || exit 1
exit 0
