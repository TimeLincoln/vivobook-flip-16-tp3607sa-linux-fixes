#!/bin/bash
# Install / uninstall the ASUS ISH sensor firmware (accelerometer / auto-rotate).
# Usage: sudo ./install-ish-firmware.sh [--uninstall]
set -e
FW=ish_lnlm_ef534c00_e7d353a6.bin
DEST=/usr/lib/firmware/intel/ish/$FW
SHA=d06bbaf0857078cef6cc4ceb4705af02987f9d65a481467f655a46af3b2c689f
HERE="$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")"   # real folder of this script, even via symlink

[[ $EUID -eq 0 ]] || { echo "run with sudo"; exit 1; }

if [[ "$1" == "--uninstall" ]]; then
    rm -f "$DEST"
    echo "removed $DEST. Reboot to take effect."
    exit 0
fi

# the kernel looks for ish_lnlm_<crc32(vendor)>_<crc32(product)>.bin; make sure it is still this name
want=$(python3 -I -c "import zlib;v=open('/sys/class/dmi/id/sys_vendor').read().strip();p=open('/sys/class/dmi/id/product_name').read().strip();print('ish_lnlm_%08x_%08x.bin'%(zlib.crc32(v.encode()),zlib.crc32(p.encode())))")
if [[ "$want" != "$FW" ]]; then
    echo "this machine expects $want, not $FW (BIOS changed the DMI strings?). Install it under that name:"
    echo "  sudo install -Dm644 '$HERE/$FW' /usr/lib/firmware/intel/ish/$want"
    exit 1
fi
echo "$SHA  $HERE/$FW" | sha256sum -c --quiet
[[ -n "$INSTALL_ALL" ]] || pacman -S --needed iio-sensor-proxy   # install-all.sh installs packages up front
install -D -o root -g root -m 0644 "$HERE/$FW" "$DEST"
echo "installed $DEST. Reboot, then check: journalctl -k -b | grep 'ISH loader'"
