#!/bin/bash
# Install / uninstall the internal speaker fix (TAS2781 amps via i2c).
# Usage: sudo ./install-speakers.sh [--uninstall]
set -e
BLACKLIST=/etc/modprobe.d/disable-hda-power-save.conf
SCRIPT=/usr/local/bin/2pa-byps.sh
UNIT=/etc/systemd/system/flip16-speakers.service
HERE="$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")"   # real folder of this script, even via symlink

[[ $EUID -eq 0 ]] || { echo "run with sudo"; exit 1; }

if [[ "$1" == "--uninstall" ]]; then
    systemctl disable --now flip16-speakers.service 2>/dev/null || true
    rm -f "$UNIT" "$SCRIPT" "$BLACKLIST"
    systemctl daemon-reload
    mkinitcpio -P
    echo "removed $UNIT, $SCRIPT, $BLACKLIST. Cold boot (power off, then on) to test without the fix."
    exit 0
fi

[[ -n "$INSTALL_ALL" ]] || pacman -S --needed i2c-tools   # install-all.sh installs packages up front
install -D -o root -g root -m 0644 "$HERE/disable-hda-power-save.conf" "$BLACKLIST"
install -D -o root -g root -m 0755 "$HERE/2pa-byps.sh" "$SCRIPT"
install -D -o root -g root -m 0644 "$HERE/flip16-speakers.service" "$UNIT"
systemctl daemon-reload
echo "TURN THE VOLUME DOWN before testing: the amps start at full gain."
systemctl enable --now flip16-speakers.service
[[ -n "$INSTALL_ALL" ]] || mkinitcpio -P   # install-all.sh rebuilds once at the end
journalctl -b -u flip16-speakers --no-pager | tail -3
echo "done. Test: speaker-test -c2 -t wav"
