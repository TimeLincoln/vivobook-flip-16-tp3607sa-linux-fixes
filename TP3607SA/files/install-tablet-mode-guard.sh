#!/bin/bash
# Install / uninstall tablet-mode-guard (daemon + systemd unit + sleep hook).
# Usage: sudo ./install-tablet-mode-guard.sh [--uninstall]
set -e
BIN=/usr/local/bin/tablet-mode-guard
UNIT=/etc/systemd/system/tablet-mode-guard.service
HOOK=/usr/lib/systemd/system-sleep/tablet-mode-guard
HERE="$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")"   # real folder of this script, even via symlink

[[ $EUID -eq 0 ]] || { echo "run with sudo"; exit 1; }

if [[ "$1" == "--uninstall" ]]; then
    systemctl disable --now tablet-mode-guard.service 2>/dev/null || true
    rm -f "$BIN" "$UNIT" "$HOOK"
    systemctl daemon-reload
    echo "removed $BIN, $UNIT, $HOOK"
    exit 0
fi

install -D -o root -g root -m 0755 "$HERE/tablet-mode-guard" "$BIN"
install -D -o root -g root -m 0644 "$HERE/tablet-mode-guard.service" "$UNIT"
install -D -o root -g root -m 0755 "$HERE/tablet-mode-guard-sleep" "$HOOK"
systemctl daemon-reload
systemctl enable --now tablet-mode-guard.service
sleep 1
systemctl --no-pager --lines=5 status tablet-mode-guard.service || true
"$BIN" status
