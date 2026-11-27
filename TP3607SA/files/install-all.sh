#!/bin/bash
# Install every TP3607SA fix, validate the result, report errors, then offer a reboot.
#
# Usage:
#   ./install-all.sh            install all fixes (asks for sudo if needed), validate, offer reboot
#   ./install-all.sh --check    validate only; no changes, no root needed
#
# A full log of each run is written to ../logs/install-all-<date>.log

SELF="$(readlink -f "${BASH_SOURCE[0]}")"   # real path of this script, even via symlink
HERE="$(dirname "$SELF")"
MODE=install
[[ "$1" == "--check" ]] && MODE=check
if [[ -n "$1" && "$1" != "--check" ]]; then
    echo "usage: $0 [--check]"; exit 2
fi

if [[ -t 1 ]]; then R=$'\e[31m'; G=$'\e[32m'; Y=$'\e[33m'; B=$'\e[1m'; N=$'\e[0m'; else R= G= Y= B= N=; fi

ERRORS=()
err()  { ERRORS+=("$1"); echo "${R}ERROR:${N} $1"; }
step() { echo; echo "${B}== $1${N}"; }

# ---------------------------------------------------------------- preflight
step "Preflight"

if [[ -z "$HERE" || ! -d "$HERE" ]]; then
    echo "${R}ERROR:${N} cannot determine the script directory ($0)"; exit 1
fi

# root / sudo (install mode only)
if [[ $MODE == install && $EUID -ne 0 ]]; then
    if ! command -v sudo >/dev/null; then
        echo "${R}ERROR:${N} not running as root and sudo is not installed"; exit 1
    fi
    echo "root required; asking sudo for $(id -un)..."
    if ! sudo -v; then
        echo "${R}ERROR:${N} user '$(id -un)' does not have sudo privileges (or the password was wrong)."
        echo "       Ask an administrator to add you to the 'wheel' group, or run this as root."
        exit 1
    fi
    exec sudo --preserve-env=TERM "$SELF" "$@"
fi

REQUIRED_FILES=(
    install-speakers.sh 2pa-byps.sh flip16-speakers.service disable-hda-power-save.conf
    install-ish-firmware.sh ish_lnlm_ef534c00_e7d353a6.bin
    install-tablet-mode.sh intel-hid-tablet.conf
    install-tablet-mode-guard.sh tablet-mode-guard tablet-mode-guard.service tablet-mode-guard-sleep
    install-gl9750.sh 80-gl9750-no-l1ss.rules gl9750-sleep
)
missing=0
for f in "${REQUIRED_FILES[@]}"; do
    if [[ ! -f "$HERE/$f" ]]; then err "file not found: $HERE/$f"; missing=1; fi
done
[[ $missing -eq 0 ]] && echo "${G}ok${N}  all ${#REQUIRED_FILES[@]} files present in $HERE"

for cmd in systemctl udevadm python3 cmp sha256sum; do
    command -v "$cmd" >/dev/null || err "required command not found: $cmd"
done
if [[ $MODE == install ]]; then
    for cmd in pacman mkinitcpio modprobe; do
        command -v "$cmd" >/dev/null || err "required command not found: $cmd"
    done
fi

product=$(cat /sys/class/dmi/id/product_name 2>/dev/null)
if [[ "$product" != *TP3607SA* ]]; then
    err "this is not a TP3607SA (product_name: '${product:-unknown}'); these fixes are machine-specific"
fi

# log file (owned by the invoking user, not root)
LOGDIR="$(dirname "$HERE")/logs"
LOG=/dev/null
if mkdir -p "$LOGDIR" 2>/dev/null; then
    LOG="$LOGDIR/install-all-$(date +%Y%m%d-%H%M%S).log"
    : > "$LOG"
    [[ -n "$SUDO_USER" ]] && chown "$SUDO_USER:" "$LOGDIR" "$LOG" 2>/dev/null
    echo "log: $LOG"
else
    err "cannot create log directory $LOGDIR; continuing without a log"
fi

if [[ ${#ERRORS[@]} -gt 0 ]]; then
    echo; echo "${R}Preflight failed; nothing was changed.${N}"
    for e in "${ERRORS[@]}"; do echo "  - $e"; done
    exit 1
fi

# ---------------------------------------------------------------- install
if [[ $MODE == install ]]; then
    step "Packages"
    if pacman -S --needed i2c-tools iio-sensor-proxy; then
        echo "${G}ok${N}  packages"
    else
        err "pacman failed to install i2c-tools / iio-sensor-proxy (offline? database locked?)"
    fi

    export INSTALL_ALL=1
    FIXES=(
        "Speakers|install-speakers.sh"
        "Sensors (ISH firmware)|install-ish-firmware.sh"
        "Tablet-mode detection|install-tablet-mode.sh"
        "Stuck tablet-switch recovery|install-tablet-mode-guard.sh"
        "SD reader suspend fix|install-gl9750.sh"
    )
    for entry in "${FIXES[@]}"; do
        name=${entry%%|*}; script=${entry#*|}
        step "Install: $name"
        { echo; echo "===== $name ($script) $(date)"; } >> "$LOG"
        bash "$HERE/$script" 2>&1 | tee -a "$LOG"
        rc=${PIPESTATUS[0]}
        if [[ $rc -eq 0 ]]; then echo "${G}ok${N}  $name"
        else err "$name: $script exited with code $rc (see $LOG)"; fi
    done
    unset INSTALL_ALL

    step "Rebuild initramfs (mkinitcpio -P)"
    { echo; echo "===== mkinitcpio -P $(date)"; } >> "$LOG"
    mkinitcpio -P >> "$LOG" 2>&1
    rc=$?
    if [[ $rc -eq 0 ]]; then echo "${G}ok${N}  initramfs rebuilt"
    else err "mkinitcpio -P exited with code $rc (see $LOG)"; fi
fi

# ---------------------------------------------------------------- validate
step "Validate"
RESULTS=()
check() {   # check "<fix>" "<what>" <command...>
    local fix=$1 what=$2 rc; shift 2
    "$@" >/dev/null 2>&1; rc=$?
    if [[ $rc -eq 0 ]]; then
        RESULTS+=("${G}PASS${N}|$fix|$what")
    elif [[ $rc -eq 2 ]]; then
        RESULTS+=("${Y}SKIP${N}|$fix|$what (needs root to check)")
    else
        RESULTS+=("${R}FAIL${N}|$fix|$what")
        ERRORS+=("$fix: $what")
    fi
}
same() {   # 0 identical, 1 missing/different, 2 exists but unreadable (needs root)
    [[ -e "$2" ]] || return 1
    [[ -r "$2" ]] || return 2
    cmp -s "$1" "$2" && return 0 || return 1
}
aspm_off() {
    local d
    for d in /sys/bus/pci/devices/*; do
        [[ $(cat "$d/vendor") == 0x17a0 && $(cat "$d/device") == 0x9750 ]] || continue
        [[ $(cat "$d/link/l1_1_aspm") == 0 && $(cat "$d/link/l1_2_aspm") == 0 ]]; return
    done
    return 1
}
in_initramfs() {   # file present in every non-fallback initramfs
    local img found=0
    command -v lsinitcpio >/dev/null || return 1
    for img in /boot/initramfs-*.img; do
        [[ $img == *fallback* ]] && continue
        [[ -r $img ]] || return 2
        lsinitcpio "$img" 2>/dev/null | grep -qx "${1#/}" || return 1
        found=1
    done
    [[ $found -eq 1 ]]
}
speakers_ran() { [[ $(systemctl show flip16-speakers.service -p ExecMainStatus --value) == 0 && \
                    $(systemctl show flip16-speakers.service -p ExecMainExitTimestampMonotonic --value) != 0 ]]; }

F=$HERE
check "1 Speakers" "amp init script installed"        same "$F/2pa-byps.sh" /usr/local/bin/2pa-byps.sh
check "1 Speakers" "service file installed"           same "$F/flip16-speakers.service" /etc/systemd/system/flip16-speakers.service
check "1 Speakers" "kernel amp driver blocked"        same "$F/disable-hda-power-save.conf" /etc/modprobe.d/disable-hda-power-save.conf
check "1 Speakers" "service enabled"                  systemctl is-enabled --quiet flip16-speakers.service
check "1 Speakers" "service ran successfully"         speakers_ran
check "1 Speakers" "i2c-tools installed"              command -v i2cset
check "2 Sensors"  "firmware installed"               same "$F/ish_lnlm_ef534c00_e7d353a6.bin" /usr/lib/firmware/intel/ish/ish_lnlm_ef534c00_e7d353a6.bin
check "2 Sensors"  "iio-sensor-proxy installed"       pacman -Q iio-sensor-proxy
check "3 Tablet"   "intel_hid option installed"       same "$F/intel-hid-tablet.conf" /etc/modprobe.d/intel-hid-tablet.conf
check "3 Tablet"   "option in initramfs"              in_initramfs /etc/modprobe.d/intel-hid-tablet.conf
check "3 Tablet"   "speaker blacklist in initramfs"   in_initramfs /etc/modprobe.d/disable-hda-power-save.conf
check "4 Guard"    "daemon installed"                 same "$F/tablet-mode-guard" /usr/local/bin/tablet-mode-guard
check "4 Guard"    "service file installed"           same "$F/tablet-mode-guard.service" /etc/systemd/system/tablet-mode-guard.service
check "4 Guard"    "sleep hook installed"             same "$F/tablet-mode-guard-sleep" /usr/lib/systemd/system-sleep/tablet-mode-guard
check "4 Guard"    "service enabled"                  systemctl is-enabled --quiet tablet-mode-guard.service
check "4 Guard"    "service running"                  systemctl is-active --quiet tablet-mode-guard.service
check "5 SD"       "udev rule installed"              same "$F/80-gl9750-no-l1ss.rules" /etc/udev/rules.d/80-gl9750-no-l1ss.rules
check "5 SD"       "sleep hook installed"             same "$F/gl9750-sleep" /usr/lib/systemd/system-sleep/gl9750-sleep
check "5 SD"       "deep sleep states off (L1.1/L1.2)" aspm_off

for r in "${RESULTS[@]}"; do
    IFS='|' read -r st fix what <<< "$r"
    printf '  %s  %-12s %s\n' "$st" "$fix" "$what"
done
printf '%s\n' "${RESULTS[@]}" | sed 's/\x1b\[[0-9;]*m//g' >> "$LOG"

# ---------------------------------------------------------------- summary
step "Summary"
if [[ ${#ERRORS[@]} -eq 0 ]]; then
    echo "${G}All fixes installed and validated.${N}"
else
    echo "${R}${#ERRORS[@]} problem(s):${N}"
    for e in "${ERRORS[@]}"; do echo "  - $e"; done
    [[ $LOG != /dev/null ]] && echo "Full output: $LOG"
fi
echo "Not checkable before a reboot: sensor firmware loading, intel_hid tablet option taking effect."
[[ $LOG != /dev/null ]] && printf 'ERRORS: %s\n' "${ERRORS[@]:-none}" >> "$LOG"

[[ $MODE == check ]] && { [[ ${#ERRORS[@]} -eq 0 ]]; exit; }

# ---------------------------------------------------------------- reboot
echo
[[ ${#ERRORS[@]} -gt 0 ]] && echo "${Y}There were errors; you may want to fix them before rebooting.${N}"
if [[ -t 0 ]]; then
    read -rp "Reboot now? [y/N] " ans
    if [[ $ans =~ ^[Yy]$ ]]; then
        echo "rebooting..."; systemctl reboot
    else
        echo "Not rebooting. Reboot later to finish: sudo reboot"
    fi
else
    echo "No terminal for the prompt. Reboot later to finish: sudo reboot"
fi
[[ ${#ERRORS[@]} -eq 0 ]]
