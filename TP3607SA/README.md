# ASUS Vivobook 16 Flip TP3607SA — Linux setup / restore guide

Written 2026-11-27 for restoring this laptop after a wipe. Intended to be read by a future
Claude Code session (or by me) and followed top to bottom.

**Quick install/uninstall commands for every fix: see `INSTALL.md`.** Each fix has an
`install-*.sh` script in `files/` (`--uninstall` removes it). Paths in this guide are relative to this
folder; the folder can live anywhere.

## Machine

| Item | Value |
|---|---|
| Model (DMI product_name) | `ASUS Vivobook 16 Flip TP3607SA_TP3607SA` |
| Vendor (DMI sys_vendor) | `ASUSTeK COMPUTER INC.` |
| BIOS | `TP3607SA.308` |
| CPU / platform | Intel Core Ultra 200V (Lunar Lake) |
| OS | Manjaro Linux, GNOME on Wayland |
| Kernel at time of writing | `linux73` 7.3.6-1 |
| Hostname | `flip16` |
| Audio codec | Realtek ALC294 (PCI SSID 1043:3e30) via SOF (`sof-audio-pci-intel-lnl`) |
| Speaker amps | 2x TI TAS2781 (ACPI `TIAS2781:00`), I2C bus 0, addresses 0x38 (left) and 0x3d (right) |

## What does not work out of the box, and the fix

| Problem | Fix | Status on 2026-11-27 |
|---|---|---|
| Internal speakers silent (TAS2781 amps never initialised) | Block kernel tas2781 driver + i2c register script run by a systemd service at boot and after resume | **Working** |
| No accelerometer / auto-rotate (`ISH loader: cmd 2 failed 10` in dmesg) | Install ASUS-specific ISH firmware | Commands prepared, **not yet confirmed** |
| Folding to tablet mode not detected (keyboard stays on, no auto-rotate toggle in GNOME) | `intel_hid enable_sw_tablet_mode=1` | Installed. **Switch can get stuck in tablet mode** — see section 3 |
| SD reader (Genesys GL9750) drops off the PCI bus on resume; next suspend hangs (hard reboot needed) | udev rule disabling ASPM L1.1/L1.2 for the reader + systemd sleep hook | Files prepared, **not yet installed/confirmed** — see section 4 |

Headphone jack works with current `sof-firmware` (2026.09.2).

All files needed are in `files/` next to this README. **Back this folder up off the laptop**
(USB, cloud) — a wipe deletes it too. The firmware and scripts can also be re-downloaded from
the sources listed at the bottom.

## Packages

```bash
sudo pacman -S --needed i2c-tools iio-sensor-proxy sof-firmware linux-firmware power-profiles-daemon
```

Power management: keep `power-profiles-daemon` (default). Do **not** install TLP alongside it.

## 1. Internal speakers

### Files

| File in `files/` | Install to | Purpose |
|---|---|---|
| `disable-hda-power-save.conf` | `/etc/modprobe.d/disable-hda-power-save.conf` | Contains `blacklist snd_hda_scodec_tas2781_i2c` — stops the kernel driver from grabbing the amps (name is misleading, kept as originally created). |
| `2pa-byps.sh` | `/usr/local/bin/2pa-byps.sh` (mode 755) | Loads `i2c-dev`, writes the TAS2781 init register sequence to bus 0, chips 0x38 then 0x3d. |
| `flip16-speakers.service` | `/etc/systemd/system/flip16-speakers.service` | Runs the script at boot and after suspend/hibernate (`WantedBy=multi-user.target sleep.target`). |

### Install

```bash
cd files   # from this folder
sudo install -Dm644 disable-hda-power-save.conf /etc/modprobe.d/disable-hda-power-save.conf
sudo install -Dm755 2pa-byps.sh /usr/local/bin/2pa-byps.sh
sudo install -Dm644 flip16-speakers.service /etc/systemd/system/flip16-speakers.service
sudo systemctl daemon-reload
sudo systemctl enable --now flip16-speakers.service
sudo mkinitcpio -P   # picks up the modprobe blacklist
```

**Turn system volume down before the first test** — the amps come up at unity gain.

### Verify

```bash
ls /sys/bus/i2c/devices/ | grep TIAS          # i2c-TIAS2781:00 present
readlink /sys/bus/i2c/devices/i2c-TIAS2781:00 # path must contain .../i2c-0/... (bus 0)
journalctl -b -u flip16-speakers              # "Using I2C bus: 0", exit 0/SUCCESS
speaker-test -c2 -t wav                       # "Front Left" from left speaker, "Front Right" from right
```

### Notes / gotchas

- **Bus number:** was 12 before kernel 6.17.7-2, has been 0 since. If the TIAS2781 path shows a
  different `i2c-N`, change `i2c_bus=` in the script.
- **Channel order:** `i2c_addr=(0x38 0x3d)`. The original rraks gist had `(0x3d 0x38)`, which swaps
  left/right on the TP3607SA (my fix, posted on that gist as `timelincoln`).
- No volume-sync service is installed. If the GNOME slider ever stops changing loudness, see the
  optional `tas2781-volume-sync` service in finnbainbridge's speaker gist (Sources).
- Upstream bug: https://github.com/thesofproject/linux/issues/5473 (opened by me) and
  https://bugzilla.kernel.org/show_bug.cgi?id=220303. Kernel has a quirk
  `ALC287_FIXUP_TAS2781_I2C` for 1043:3e30 since 6.12, but it still didn't produce sound as of
  7.0/7.2. To test whether a newer kernel fixes it natively: remove the blacklist, disable the
  service, rebuild initramfs and **cold boot** (warm reboots can keep the amps initialised and give
  a false positive).
- Alternative implementation of the same register writes: https://github.com/Karso2023/vivobook_sound_fix
  (AUR `asus-sound-fix`). Not used — its service doesn't re-run after resume and doesn't load `i2c-dev`.

## 2. Sensors (ISH firmware) — auto-rotate

The generic `intel/ish/ish_lnlm.bin` from linux-firmware is rejected on this ASUS model. The kernel
first looks for `ish_lnlm_<crc32(sys_vendor)>_<crc32(product_name)>.bin`, which for this machine is
`ish_lnlm_ef534c00_e7d353a6.bin`. That file (ASUS ISH firmware 5.8.0.7724, 535040 bytes,
sha256 `d06bbaf0857078cef6cc4ceb4705af02987f9d65a481467f655a46af3b2c689f`) is in `files/`.

Check the CRCs still match (they will unless the BIOS changes the DMI strings):

```bash
python3 -c "import zlib;v=open('/sys/class/dmi/id/sys_vendor').read().strip();p=open('/sys/class/dmi/id/product_name').read().strip();print('ish_lnlm_%08x_%08x.bin'%(zlib.crc32(v.encode()),zlib.crc32(p.encode())))"
```

Install:

```bash
sudo install -Dm644 files/ish_lnlm_ef534c00_e7d353a6.bin \
  /usr/lib/firmware/intel/ish/ish_lnlm_ef534c00_e7d353a6.bin
```

## 3. Tablet mode detection

```bash
sudo install -Dm644 files/intel-hid-tablet.conf /etc/modprobe.d/intel-hid-tablet.conf
sudo mkinitcpio -P
sudo reboot
```

### Known issue: tablet switch stuck ON (2026-11-27)

The tablet switch only appears after the hinge sends its first event (`Intel HID switches` input device,
created on that first event). On 2026-11-27, shortly after this was enabled, the switch went ON and never
went OFF. GNOME stayed in tablet mode, and typed text was wiped — from **both** the hardware and the
on-screen keyboard. After lid close → resume, the lock screen's on-screen keyboard broke (gnome-shell:
`Gjs_ui_keyboard_Keyboard ... has been already disposed`) and the password could not be entered. What
actually deleted the text was not determined.

Check the state (no root needed, user is in group `input`):

```bash
python3 -c "import fcntl,array,glob,os
for p in glob.glob('/dev/input/event*'):
  if 'HID switches' in open('/sys/class/input/'+os.path.basename(p)+'/device/name').read():
    s=array.array('B',[0]*4);fcntl.ioctl(os.open(p,os.O_RDONLY),(2<<30)|(4<<16)|(69<<8)|0x1b,s);print('tablet mode', 'ON' if s[0]&2 else 'OFF')"
```

No output = switch device not created yet = laptop mode.

Recovery, in order: fold fully back and open again → `sudo modprobe -r intel_hid && sudo modprobe intel_hid` → reboot.

Options if it recurs:
- **Ignore the switch** (lose automatic tablet mode): add to `/etc/libinput/local-overrides.quirks`
  ```
  [Ignore unreliable tablet switch]
  MatchName=Intel HID switches
  ModelTabletModeSwitchUnreliable=1
  ```
- **`tablet-mode-guard` service** (built 2026-11-27, see below) — keeps automatic tablet mode but resets
  the switch when it is clearly stuck.

### tablet-mode-guard

| File in `files/` | Install to | Purpose |
|---|---|---|
| `tablet-mode-guard` | `/usr/local/bin/tablet-mode-guard` (mode 755) | Python daemon, no extra packages. Reads input devices, never grabs them. |
| `tablet-mode-guard.service` | `/etc/systemd/system/tablet-mode-guard.service` | Runs the daemon as root at boot. |
| `tablet-mode-guard-sleep` | `/usr/lib/systemd/system-sleep/tablet-mode-guard` (mode 755) | After every resume: if the switch is ON, reset it. |
| `install-tablet-mode-guard.sh` | — | Installs and starts all three, prints status. `--uninstall` removes them. |

What it does while the tablet switch is ON (a "reset" = `modprobe -r intel_hid && modprobe intel_hid`,
which removes the switch device → GNOME returns to laptop mode):

| Trigger | Action |
|---|---|
| ≥ 8 typing keys within 3 s on the internal keyboard, more than 5 s after tablet mode turned on | Reset |
| Volume Down held 3 s (any device) | Reset — escape hatch, works on the lock screen. Lowers the volume as a side effect. |
| Resume from sleep with the switch ON | Reset (sleep hook). Trade-off: waking up already folded gives laptop mode until the hinge moves. |
| Backspace / Delete presses | Counts per device logged when tablet mode ends (and every 60 s while ON). Never logs which keys were typed. |

Resets are at most one per 30 s. Defaults can be changed with `--threshold --window --grace --hold
--cooldown` on the `ExecStart` line.

Install / check:

```bash
sudo files/install-tablet-mode-guard.sh
tablet-mode-guard status                     # switch state, no root needed
journalctl -u tablet-mode-guard -t tablet-mode-guard -b
sudo tablet-mode-guard reset                 # manual reset
```

Test the Volume Down escape once after install: hold it 3 s in laptop mode — the journal should show
`Volume Down held 3.0s but tablet mode is off; nothing to do`. If nothing is logged, the side volume button
comes from a device that is not delivering events (e.g. `Intel HID 5 button array`, which is disabled by
default) — use Fn + volume key instead.

Limitation: GNOME's on-screen keyboard does not go through an input device, so its deletions do not show
up in the Backspace/Delete counts. If the counts stay at 0 while text is being wiped, the cause is inside
GNOME, not a device.

Also noted: the existing `/etc/libinput/local-overrides.quirks` (dated 2026-10-20, not part of this guide)
has `MatchName=AT Translated Set 2 keyboar` — missing the final `d`, so it never matches.

## 4. SD card reader (Genesys GL9750, PCI 17a0:9750)

Symptom (2026-11-27): on resume from s2idle the reader is gone — `mmc0: Reset 0x1 never completed`,
SDHCI register dump all `0xffffffff`, `3.3V regulator output did not become stable`, thousands of
repeated `mmc0: sdhci:` lines; the next suspend never woke up. Known kernel issue: GL9750 enters ASPM
L1.2 after ~4 µs idle but needs far longer to wake, and suspend/resume accesses are spaced further apart
than that (kernel bug 211187).

Test 2026-11-27 (ASPM fix + driver unload only): no error flood and no hang, but the reader did not
survive the resume. The root port `00:1c.4` (only the reader is behind it) was powered off (D3cold) in
s2idle; on resume `pcieport 0000:00:1c.4: Data Link Layer Link Active not set in 100 msec`, the reader was
gone from the bus, and removing/rescanning the root port did not bring it back — only a reboot does.
So the hook now also sets `d3cold_allowed=0` on the reader and its root port before each suspend, and
logs the share of each sleep spent in S0ix (`low_power_idle_system_residency_us`) to show whether that
costs battery. If S0ix drops to ~0 %, the trade-off is: keep the reader, or blacklist `sdhci_pci`.

Retest 2026-11-27 with the updated hook and an SD card mounted (driver stayed loaded): reader survived,
card still mounted and readable, 0 `mmc0` errors, 203 s sleep with 199 s (98 %) in S0ix — no battery cost.

### Files

| File in `files/` | Install to | Purpose |
|---|---|---|
| `80-gl9750-no-l1ss.rules` | `/etc/udev/rules.d/80-gl9750-no-l1ss.rules` | Sets `link/l1_2_aspm` and `link/l1_1_aspm` to 0 for this reader only. Installed 2026-11-27. |
| `gl9750-sleep` | `/usr/lib/systemd/system-sleep/gl9750-sleep` (mode 755) | Before suspend: block D3cold on the reader and its root port, unload `sdhci_pci` (skipped if an SD card is mounted). After resume: logs S0ix share of the sleep. After resume: reload it; if the reader is missing or unbound, PCI remove + rescan; re-apply the ASPM disable. Logs to `journalctl -t gl9750-sleep`. |
| `install-gl9750.sh` | — | Installs both, applies the rule immediately, prints the ASPM values. `--uninstall` removes both. |

### Install

```bash
sudo files/install-gl9750.sh
```

### Verify

```bash
grep . /sys/bus/pci/devices/0000:2c:00.0/link/l1_*_aspm   # both 0
# suspend + resume a few times, then:
journalctl -t gl9750-sleep -b                               # "unloaded sdhci_pci", "resume ok"
journalctl -k -b | grep -c 'mmc0: sdhci'                    # 0
```

If the slot is never used, the simpler alternative is `blacklist sdhci_pci` in
`/etc/modprobe.d/no-sdcard.conf`. Avoid `pcie_aspm=off` — it disables power saving for every device.

## Verify sensors and tablet mode (after reboot)

```bash
journalctl -k -b | grep "ISH loader"   # expect "firmware loaded" and "FW base version: 5.8.0.7724", no "cmd 2 failed 10"
monitor-sensor                         # orientation changes when tilting the laptop
cat /sys/module/intel_hid/parameters/enable_sw_tablet_mode   # Y or 1
```

GNOME then shows **Settings → Displays → Auto Rotate**, and folding into tablet mode disables the
keyboard/touchpad. `iio-sensor-proxy` is D-Bus/udev activated (shows as `static`), no need to enable it.

## Not used (deliberately)

- `toggle_touch_mode.py` and asus-fliplock-driver from the TP3607 repo — KDE only; GNOME handles tablet mode itself.
- `tp3607.conf` (TLP) — conflicts with power-profiles-daemon. If a battery charge limit is wanted,
  write to `/sys/class/power_supply/BAT0/charge_control_end_threshold` (e.g. 80) via a small
  systemd unit instead.
- intel-lpmd (AUR) — optional power-saving daemon, not installed.

## Sources

- https://github.com/WhyKickAmooCow/ASUS-TP3607-Linux — ISH firmware file, speaker script + service
- https://gist.github.com/finnbainbridge/eb26a227ca7a692f6be2e8b685a845a7 — ISH firmware naming, `intel_hid` tablet mode (GNOME)
- https://gist.github.com/finnbainbridge/7e8c260a53f30fa669bc7bef0518a68c — speaker guide + optional volume-sync service
- https://gist.github.com/rraks/4edddb99b50b94fe6298adbf3c9f43eb — original TAS2781 i2c workaround (with my channel-order fix in the comments)
- https://github.com/Karso2023/vivobook_sound_fix — Rust/AUR version of the speaker fix
- https://bugzilla.kernel.org/show_bug.cgi?id=211187 — GL9750 enters ASPM L1.2 too early (suspend/resume failure)
- https://bbs.archlinux.org/viewtopic.php?id=293113 — same `Reset 0x1 never completed` sequence after resume
- ISH firmware original source: ASUS support site → TP3607SA → "Intel Integrated Sensor Solution Driver",
  extract in Windows, file at `Drivers/IshHeciExtensionTemplate/x64/FwImage/0003/`
