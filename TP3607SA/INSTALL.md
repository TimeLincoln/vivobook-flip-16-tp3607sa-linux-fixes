# TP3607SA fixes — install guide

ASUS Vivobook 16 Flip TP3607SA, Manjaro, GNOME on Wayland. Background and troubleshooting are in `README.md`.

All paths below are relative to this folder (the one containing this file). The folder can be moved
or copied anywhere; every script finds its files relative to its own location, also when run from another
directory or through a symlink.

## Directory structure

```
TP3607SA/                            can live anywhere; scripts find their own files
├── INSTALL.md                       this guide
├── README.md                        background, verification, troubleshooting, sources
├── logs/                            created by install-all.sh (one log per run)
└── files/
    ├── install-all.sh               installs + validates everything, offers reboot
    ├── install-speakers.sh          ┐
    ├── 2pa-byps.sh                  │ 1. Speakers
    ├── flip16-speakers.service      │
    ├── disable-hda-power-save.conf  ┘
    ├── install-ish-firmware.sh      ┐ 2. Sensors / auto-rotate
    ├── ish_lnlm_ef534c00_e7d353a6.bin ┘
    ├── install-tablet-mode.sh       ┐ 3. Tablet-mode detection
    ├── intel-hid-tablet.conf        ┘
    ├── install-tablet-mode-guard.sh ┐
    ├── tablet-mode-guard            │ 4. Stuck tablet-switch recovery
    ├── tablet-mode-guard.service    │
    ├── tablet-mode-guard-sleep      ┘
    ├── install-gl9750.sh            ┐
    ├── 80-gl9750-no-l1ss.rules      │ 5. SD card reader suspend fix
    └── gl9750-sleep                 ┘
```

## Files

| File | Installed to | Purpose |
|---|---|---|
| `2pa-byps.sh` | `/usr/local/bin/2pa-byps.sh` | Writes the init registers to both speaker amps over i2c |
| `flip16-speakers.service` | `/etc/systemd/system/flip16-speakers.service` | Runs `2pa-byps.sh` at boot and after resume |
| `disable-hda-power-save.conf` | `/etc/modprobe.d/disable-hda-power-save.conf` | Blocks the kernel amp driver (`snd_hda_scodec_tas2781_i2c`) |
| `ish_lnlm_ef534c00_e7d353a6.bin` | `/usr/lib/firmware/intel/ish/` | ASUS sensor-hub firmware; enables the accelerometer |
| `intel-hid-tablet.conf` | `/etc/modprobe.d/intel-hid-tablet.conf` | Turns on tablet-mode reporting (`intel_hid enable_sw_tablet_mode=1`) |
| `tablet-mode-guard` | `/usr/local/bin/tablet-mode-guard` | Daemon: resets a stuck tablet switch (typing while in tablet mode, or Volume Down held 3 s) |
| `tablet-mode-guard.service` | `/etc/systemd/system/tablet-mode-guard.service` | Runs the daemon at boot |
| `tablet-mode-guard-sleep` | `/usr/lib/systemd/system-sleep/tablet-mode-guard` | After resume: resets the tablet switch if it is on |
| `80-gl9750-no-l1ss.rules` | `/etc/udev/rules.d/80-gl9750-no-l1ss.rules` | Disables the SD reader's deep PCIe sleep states (L1.1/L1.2) |
| `gl9750-sleep` | `/usr/lib/systemd/system-sleep/gl9750-sleep` | Before suspend: keeps the reader and its PCIe port powered, unloads the driver. After resume: restores the reader, logs deep-sleep (S0ix) share |
| `install-*.sh` | — | One per fix: installs; `--uninstall` removes |
| `install-all.sh` | — | Runs all five installers, validates, reports errors, offers reboot; `--check` validates only |

## Install everything

```bash
files/install-all.sh           # asks for sudo itself
files/install-all.sh --check   # validate only, no changes, no sudo
```

`install-all.sh`:

1. **Preflight** — stops with a clear error, before changing anything, if: a file in `files/` is missing,
   the user has no sudo privileges, a required command (`pacman`, `mkinitcpio`, `systemctl`, …) is missing,
   or the machine is not a TP3607SA.
2. **Install** — packages, then fixes 1–5 in order. A failing fix is reported and the rest still run.
   `mkinitcpio -P` runs once at the end.
3. **Validate** — PASS / FAIL per item: installed files match `files/`, services enabled and running,
   initramfs contains the modprobe options, SD reader deep sleep states off. With `--check` and no sudo,
   items needing root show SKIP.
4. **Summary** — lists every error; full output in `logs/install-all-<date>.log`.
5. **Reboot prompt** — `y` reboots, anything else leaves it for later.

To remove everything, run each fix's `--uninstall` below.

## Install / uninstall one fix

All scripts: `sudo <script>` to install, `sudo <script> --uninstall` to remove. Run from anywhere.

```bash
cd files   # from this folder
```

| # | Fix | Install | Uninstall | Then |
|---|---|---|---|---|
| 1 | Speakers | `sudo ./install-speakers.sh` | `sudo ./install-speakers.sh --uninstall` | Turn volume down first. Uninstall: cold boot |
| 2 | Sensors / auto-rotate | `sudo ./install-ish-firmware.sh` | `sudo ./install-ish-firmware.sh --uninstall` | Reboot |
| 3 | Tablet-mode detection | `sudo ./install-tablet-mode.sh` | `sudo ./install-tablet-mode.sh --uninstall` | Reboot |
| 4 | Stuck tablet-switch recovery | `sudo ./install-tablet-mode-guard.sh` | `sudo ./install-tablet-mode-guard.sh --uninstall` | Active immediately |
| 5 | SD reader suspend fix | `sudo ./install-gl9750.sh` | `sudo ./install-gl9750.sh --uninstall` | Active immediately |

Fresh install order: 1 → 2 → 3 → 4 → 5, one reboot at the end. Fix 4 only matters if fix 3 is installed.

## Check

```bash
journalctl -b -u flip16-speakers                 # 1: "Using I2C bus: 0"
journalctl -k -b | grep "ISH loader"             # 2: "firmware loaded", no "cmd 2 failed 10"
cat /sys/module/intel_hid/parameters/enable_sw_tablet_mode   # 3: 1
tablet-mode-guard status                         # 4: switch state
journalctl -u tablet-mode-guard -b               # 4: daemon log
grep . /sys/bus/pci/devices/0000:2c:00.0/link/l1_*_aspm      # 5: both 0
journalctl -t gl9750-sleep -b                    # 5: after a suspend/resume
```

## Status (2026-11-27, after install-all.sh + reboot)

| # | Fix | State |
|---|---|---|
| 1 | Speakers | Installed, working |
| 2 | Sensors | Installed |
| 3 | Tablet-mode detection | Installed; switch turned on and off correctly after reboot |
| 4 | Stuck tablet-switch recovery | Installed, running; no reset needed yet |
| 5 | SD reader | Working: survives suspend (tested with a card mounted), 0 errors, 98 % of sleep in S0ix |

**Back this folder up off the laptop** — a wipe deletes it too.
