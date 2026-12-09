#!/bin/bash
#
# uninstall.sh - Uninstaller for PHY Gen2 Injector (CMP 30HX) v2.0
#
# Usage: sudo ./uninstall.sh
#
# This is a convenience wrapper that calls install.sh --uninstall
# Documentation: README.md (EN), README.es.md (ES), README.vi.md (VI)
#

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

if [ "$EUID" -ne 0 ]; then
    echo "ERROR: This script must be run as root"
    echo "Usage: sudo ./uninstall.sh"
    exit 1
fi

exec bash "${SCRIPT_DIR}/install.sh" --uninstall