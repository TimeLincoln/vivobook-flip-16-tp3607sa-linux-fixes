#!/bin/bash
# Install / uninstall the GL9750 SD-reader fixes (udev ASPM rule + systemd sleep hook).
# Usage: sudo ./install-gl9750.sh [--uninstall]
set -e
HOOK=/usr/lib/systemd/system-sleep/gl9750-sleep
RULE=/etc/udev/rules.d/80-gl9750-no-l1ss.rules
HERE="$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")"   # real folder of this script, even via symlink

[[ $EUID -eq 0 ]] || { echo "run with sudo"; exit 1; }

if [[ "$1" == "--uninstall" ]]; then
    rm -f "$HOOK" "$RULE" && echo "removed $HOOK and $RULE"
    exit 0
fi

install -D -o root -g root -m 0644 "$HERE/80-gl9750-no-l1ss.rules" "$RULE"
echo "installed $RULE"
install -D -o root -g root -m 0755 "$HERE/gl9750-sleep" "$HOOK"
echo "installed $HOOK"

# apply the ASPM disable now (no reboot needed)
udevadm control --reload
udevadm trigger --action=add --subsystem-match=pci --attr-match=vendor=0x17a0 --attr-match=device=0x9750
udevadm settle
for d in /sys/bus/pci/devices/*; do
    if [[ "$(cat "$d/vendor")" == 0x17a0 && "$(cat "$d/device")" == 0x9750 ]]; then
        echo "$(basename "$d"): l1_1_aspm=$(cat "$d/link/l1_1_aspm") l1_2_aspm=$(cat "$d/link/l1_2_aspm")"
    fi
done
