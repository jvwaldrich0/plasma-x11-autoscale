<p align="center">
  <img src="assets/banner.svg" alt="plasma-x11-autoscale: per-monitor scaling for KDE Plasma on X11" width="100%">
</p>

<p align="center">
  <a href="https://github.com/jvwaldrich0/plasma-x11-autoscale/actions/workflows/tests.yml"><img alt="tests" src="https://github.com/jvwaldrich0/plasma-x11-autoscale/actions/workflows/tests.yml/badge.svg"></a>
  <img alt="KDE Plasma 5 and 6" src="https://img.shields.io/badge/KDE%20Plasma-5%20%7C%206-1d99f3?logo=kde&logoColor=white">
  <img alt="X11" src="https://img.shields.io/badge/session-X11%20%2F%20Xorg-0b1220">
  <img alt="bash" src="https://img.shields.io/badge/made%20with-bash-4EAA25?logo=gnubash&logoColor=white">
  <img alt="MIT license" src="https://img.shields.io/badge/license-MIT-f6b73c">
</p>

<p align="center">
  <b>Laptop at 100%, 4K monitor at 125%, switching automatically when you plug or unplug the cable.</b><br>
  <sub>For people who need to stay on Xorg and can't use Wayland's per-monitor scaling.</sub>
</p>

---

## The problem

On **KDE Plasma under X11** there is **a single global scale** for every display, and changing it requires logging out. If you work on a 4K monitor at 125% and then unplug it, the laptop's 1080p panel is left with huge UI:

<p align="center">
  <img src="assets/before-after.svg" alt="Before: everything is too big on the laptop. After: comfortable size." width="100%">
</p>

Wayland fixes this with per-monitor scaling, but Wayland isn't always an option (drivers, screen capture, legacy apps, corporate VPN, remote-access tools…). This project gives you the same experience **on Xorg**.

## How it works

<p align="center">
  <img src="assets/how-it-works.svg" alt="Diagram: at login it picks the native scale; on hotplug it compensates with xrandr --scale" width="100%">
</p>

Two layers work together:

| Layer | When | What it does | Result |
|---|---|---|---|
| **Login hook** | before Plasma starts | detects connected displays and writes the native scale (`kdeglobals`, `forceFontDPI`, `Xft.dpi`, `QT_SCREEN_SCALE_FACTORS`) | 🔍 **perfectly sharp** |
| **Watcher** | on plug / unplug | listens to `udev` events from the `drm` subsystem, waits for KScreen to lay out the displays, then applies `xrandr --scale` = login scale ÷ desired scale | ⚡ **right size instantly**, no logout |

Example: you logged in with the 4K connected (1.25) and unplugged it. The laptop is now rendered at **2400×1350** and downscaled to 1080p, which looks exactly like 100%. A notification tells you that the next login brings back full native sharpness.

> [!NOTE]
> While the temporary compensation is active, text is slightly softer because the GPU is resampling the image. Log out and back in whenever you want maximum sharpness: the login hook will pick the right native scale.

## Panel widget

A Plasma 6 widget lives in your **top bar**: a display icon with the current scale (an orange dot means the temporary compensation is active). Click it to see the session scale and each display, pick a new scale with one click (applied instantly), clear the compensation, or log out for full sharpness. Middle-click re-applies right away.

<p align="center">
  <img src="assets/topbar.svg" alt="Plasma Autoscale in the top bar: display icon, current scale and an orange dot while compensating" width="100%">
</p>

<p align="center">
  <img src="assets/widget.png" alt="Plasma Autoscale in the top bar, with its popup open" width="460"><br>
  <sub>Click the icon to open the controls.</sub>
</p>

The installer installs it. To put it in your top bar: **right-click the top panel → Add Widgets… → drag "Plasma Autoscale" onto the panel**.

## Installation

```bash
git clone https://github.com/jvwaldrich0/plasma-x11-autoscale.git
cd plasma-x11-autoscale
./install.sh
```

No `sudo` needed. The installer:

- copies `plasma-autoscale` to `~/.local/bin/`;
- installs the login hook in `~/.config/plasma-workspace/env/`;
- adds the watcher to Plasma's autostart (`~/.config/autostart/`);
- creates `~/.config/plasma-autoscale.conf` with the defaults;
- installs the **panel widget** (Plasma 6, via `kpackagetool6`);
- **backs up** `kdeglobals` and `kcmfonts` to `~/.config/plasma-autoscale-backup/`;
- starts the watcher in your current session.

**Dependencies** (almost always already present on Plasma X11): `xrandr`, `xrdb`, `kwriteconfig6` (or `kwriteconfig5`), `udevadm`, `flock` and, optionally, `notify-send`.

<details>
<summary>Installing the dependencies manually</summary>

```bash
# Arch / Manjaro
sudo pacman -S --needed xorg-xrandr xorg-xrdb kconfig libnotify
# Debian / Ubuntu / KDE neon
sudo apt install x11-xserver-utils libkf6config-bin libnotify-bin
# Fedora
sudo dnf install xrandr xrdb kf6-kconfig libnotify
```
</details>

## Configuration

Edit `~/.config/plasma-autoscale.conf`:

```bash
SCALE_HIDPI=1.25      # desired scale on the 4K monitor
SCALE_DEFAULT=1.0     # desired scale on the laptop / 1080p
HIDPI_MIN_WIDTH=3840  # use 2560 to treat 1440p monitors as HiDPI
SETTLE_SECONDS=4      # wait for KScreen after a hotplug
NOTIFY=1              # notify while the compensation is active
```

Laptop too small at 1.0? Try `SCALE_DEFAULT=1.1`.

## Commands

```text
plasma-autoscale status      login scale, displays and current compensation
plasma-autoscale status --json   the same, as JSON (used by the widget)
plasma-autoscale set SCALE_DEFAULT 1.1   change a setting (picked up instantly)
plasma-autoscale doctor      check dependencies, installation and watcher
plasma-autoscale apply -n    print the xrandr command that would be applied
plasma-autoscale apply       apply the compensation now
plasma-autoscale reset       remove the compensation (scale 1x1)
```

```console
$ plasma-autoscale status
plasma-autoscale 1.1.0
login scale : 1.25
targets     : HiDPI (>= 3840px) = 1.25 · default = 1.0

OUTPUT       ACTIVE MODE        TARGET NOW     EXPECTED
eDP-1-1      yes    1920x1080   1.0    1.2500  1.2500
```

Logs: `~/.cache/plasma-autoscale/watch.log` and `login.log`.

## Uninstall

```bash
./install.sh --uninstall
```

It removes the active compensation, the installed files and the widget, and keeps your config and the KDE backup.

## Tests

The tests mock `xrandr`, `kwriteconfig6` and `xrdb`, so they run anywhere, even without a display:

```bash
tests/run.sh
```

Covered scenarios: laptop only, 4K only with the lid closed, side-by-side displays, stacked displays, idempotent compensation, invalid config, dry run, `set` / `status --json`, and install/uninstall (including the widget).

## Limitations

- **X11 only.** On Wayland, Plasma already does per-monitor scaling and you don't need this.
- With **two displays on at the same time** that want different scales, one of them stays compensated until the next login.
- Automatic repositioning keeps side-by-side and stacked displays adjacent. Unusual layouts may need a manual tweak in System Settings.

## License

[MIT](LICENSE)
