#!/bin/bash
# Install / uninstall tablet-mode detection (intel_hid enable_sw_tablet_mode=1).
# Usage: sudo ./install-tablet-mode.sh [--uninstall]
set -e
CONF=/etc/modprobe.d/intel-hid-tablet.conf
HERE="$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")"   # real folder of this script, even via symlink

[[ $EUID -eq 0 ]] || { echo "run with sudo"; exit 1; }

if [[ "$1" == "--uninstall" ]]; then
    rm -f "$CONF"
    mkinitcpio -P
    echo "removed $CONF. Reboot to take effect (folding will no longer switch GNOME to tablet mode)."
    exit 0
fi

install -D -o root -g root -m 0644 "$HERE/intel-hid-tablet.conf" "$CONF"
[[ -n "$INSTALL_ALL" ]] || mkinitcpio -P   # install-all.sh rebuilds once at the end
echo "installed $CONF. Reboot to take effect. Recommended: also install tablet-mode-guard."
