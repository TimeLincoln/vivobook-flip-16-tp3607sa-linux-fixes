# ASUS Vivobook 16 Flip (TP3607SA) — Linux fixes

Fixes for hardware that does not work, or misbehaves, on Linux on the **ASUS Vivobook 16 Flip TP3607SA**
(Intel Core Ultra 200V / Lunar Lake). Tested on Manjaro with GNOME on Wayland, kernel 7.3.

| # | Problem | Fix |
|---|---|---|
| 1 | Internal speakers silent (TI TAS2781 amps never initialised) | i2c init script + systemd service, kernel amp driver blocked |
| 2 | No accelerometer / auto-rotate (`ISH loader: cmd 2 failed 10`) | ASUS-specific ISH sensor firmware |
| 3 | Folding to tablet mode not detected | `intel_hid enable_sw_tablet_mode=1` |
| 4 | Tablet switch gets stuck ON — keyboard input wiped, lock screen unusable | `tablet-mode-guard` daemon: resets the switch when you type in "tablet mode", on resume, or on a 3 s Volume Down hold |
| 5 | SD reader (Genesys GL9750) dies on resume, next suspend hangs | Keep reader + PCIe port powered during sleep, disable ASPM L1.1/L1.2, unload driver around suspend |

## Quick start

```bash
git clone https://github.com/TimeLincoln/vivobook-flip-16-tp3607sa-linux-fixes.git
cd vivobook-flip-16-tp3607sa-linux-fixes/TP3607SA
files/install-all.sh            # installs everything, validates, offers a reboot (asks for sudo)
files/install-all.sh --check    # validate only, changes nothing
```

Every fix can also be installed or removed on its own (`sudo files/install-<fix>.sh [--uninstall]`).

- **[TP3607SA/INSTALL.md](TP3607SA/INSTALL.md)** — files, install/uninstall commands, checks
- **[TP3607SA/README.md](TP3607SA/README.md)** — background, diagnosis, troubleshooting, sources

## Before you run anything

- These fixes are **specific to the TP3607SA**. `install-all.sh` refuses to run on other models; the
  individual scripts do not check. Read what a script does before running it with sudo.
- Arch-based distros (uses `pacman` and `mkinitcpio`). Other distros: install the files by hand per INSTALL.md.
- Turn the volume down before the speaker fix — the amps start at full gain.
- No warranty. You run these at your own risk.

## License

Scripts and documentation: [MIT](LICENSE).

`TP3607SA/files/ish_lnlm_ef534c00_e7d353a6.bin` is ASUS's Intel Integrated Sensor Solution firmware. It is
**not** covered by the MIT license; all rights belong to ASUS / Intel. It is included unmodified for
convenience, as in [WhyKickAmooCow/ASUS-TP3607-Linux](https://github.com/WhyKickAmooCow/ASUS-TP3607-Linux).
Original source: ASUS support site → TP3607SA → "Intel Integrated Sensor Solution Driver".
