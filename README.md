# omarchy_led_hp — RGB Lights for the Omarchy bar

A bar widget for the [Omarchy](https://omarchy.org) shell that controls RGB
lighting from one place:

- **HP OMEN desktop case/fan lighting** — which OpenRGB does not support —
  through HP's own BIOS lighting interface (worked out on an OMEN 16L TG03).
- **EPOMAKER TH80 Pro V2 keyboard** over wired USB using the bundled `th80-led` helper.
- **Anything [OpenRGB](https://openrgb.org) supports** (USB and SMBus RGB
  devices; developed with a Razer Firefly V2 mousepad).

Use any combination of these devices.

<p align="center"><img src="preview.png" alt="The RGB Lights card: devices, effects, colour swatches and brightness" width="360"></p>

## Using it

The widget is a lightbulb in the bar.

- **Left click** opens a card with an on/off switch, effects (Static,
  Breathing, Spectrum, Wave — whatever your devices support), colour swatches
  (the last one is your Omarchy theme's accent), brightness and speed.
- **Right click** turns the lights off, or back on.
- Your choice is saved to `~/.local/state/teriannet.rgblights/state.json` and
  re-applied whenever the shell starts, since some devices forget their colour
  on reboot. Until you pick something the widget leaves your lights as they are.
- Nothing polls: the widget only runs its device helpers at start, on
  Refresh, and when you change a setting.

The HP case lighting shows **solid colours only** (no animation was found in its
firmware); while an OpenRGB device runs an animated effect, the HP lights keep
the chosen colour. Brightness on the HP lights is done by scaling the colour.

### Keyboard lighting

Connect the keyboard by cable and click Refresh in RGB Lights. The bundled
helper works independently of the TH80 widget. If USB access is denied,
follow the optional setup below.

Static and Breathing use the shared colour. Wave and Spectrum use the
keyboard's own multicolour effects. Brightness maps to nine keyboard levels.
For the closest colour match across devices, choose Static. The TH80 widget
can still change keyboard lighting independently until the next RGB Lights
change, Refresh or shell startup. Screen slots and images stay untouched.

## Requirements

- Omarchy (the shell plugin API, `omarchy plugin` and `omarchy bar` commands)
- Arch Linux packages, as needed:
  - `python` for the TH80 keyboard (standard library only)
  - `openrgb` for OpenRGB devices
  - `acpi_call-dkms` (installed by the HP setup script) for HP lighting
- `node` only to run the tests

## Install

**The bar widget** — either with Omarchy's plugin command:

```bash
omarchy plugin add https://github.com/teriannetgit/omarchy_led_hp.git --enable
```

or from a checkout (no sudo; validates, copies the widget to
`~/.config/omarchy/plugins/teriannet.rgblights` and puts it in the centre of
the bar):

```bash
git clone https://github.com/teriannetgit/omarchy_led_hp.git
cd omarchy_led_hp
./install.sh
```

Choose the setup steps for your devices.
The setup commands are run from the repository folder: your checkout, or
`~/.config/omarchy/plugins/teriannet.rgblights` if you used `omarchy plugin add`.

**EPOMAKER TH80 Pro V2** (optional, wired USB only)

Run `./th80-led --json status` as your normal user. If it returns
`"ok": true`, you already have access. For `permission_denied`, run
`./setup-th80.sh` once in a terminal, reconnect the cable and click Refresh.
The script uses sudo to install a udev rule granting the active desktop user
read/write access to the keyboard's vendor HID interface (USB `320f:5055`,
interface `03`). This permits other programs in that session to access that
interface too. It leaves any existing TH80 widget rule in place.

**OpenRGB devices** (optional, once, in a terminal):

```bash
sudo pacman -S --needed openrgb
sudo udevadm control --reload && sudo udevadm trigger   # device access without root
openrgb --noautoconnect -l                              # should list your devices
```

**HP OMEN case lighting** (optional, manual setup, once, in a terminal — asks
for sudo; read [Security and safety](#security-and-safety) first):

```bash
./setup-hp-lighting.sh
sudo -n omen-light get-color     # prints the current colour, e.g. ff0000
```

If HP lighting disappears after reboot, run the colour check above again.
If modprobe reports `Key was rejected by service`, the running kernel does
not trust the module signature. This can happen under Secure Boot even when
`dkms status` shows the module as installed. Use a build of `acpi_call` signed
by a key the running kernel trusts. Once the check returns six hex digits,
click Refresh in RGB Lights. `FAIL 0` means the firmware has no colour stored;
picking a colour in RGB Lights sets one.

To update: `omarchy plugin update teriannet.rgblights`, or `git pull` and
`./install.sh` again in a checkout. If the helper changed (or you edit
`helper/omen-light`), run `./setup-hp-lighting.sh` again: it updates only the
files it installed.

## Uninstall

```bash
./setup-th80.sh --remove     # if installed, remove the RGB Lights USB rule and reconnect
./uninstall-hp-lighting.sh   # the HP helper, its sudo rule, its acpi_call boot file
./uninstall.sh               # the bar widget (either install method) and its saved state
```

`omarchy plugin remove teriannet.rgblights` also removes the widget; then delete
`~/.local/state/teriannet.rgblights` yourself. The `openrgb` and
`acpi_call-dkms` packages stay installed; remove them with pacman if unused.

## Security and safety

Please read this before running the HP setup. Controlling the HP lighting means
calling a firmware (ACPI/WMI) method as root.

- `setup-hp-lighting.sh` installs and loads the `acpi_call` kernel module. It
  lets **root** call any ACPI method; normal users cannot use it.
- The helper `/usr/local/bin/omen-light` is root-owned. It only ever sends HP's
  lighting command (WMI `0x20009`), with a fixed set of sub-commands, and checks
  every argument (hex of an exact length; nothing else reaches the firmware).
- A sudo rule (`/etc/sudoers.d/teriannet-rgblights`) lets your user run **only**
  `omen-light get-color` and `omen-light set-color RRGGBB` without a password —
  what the widget needs. The raw table commands used for research
  (`set-anim`, `set-colors`, `set-state`) need a real `sudo` with your password.
- Setup and removal touch only files the plugin installed: the helper, the sudo
  rule and `/etc/modules-load.d/teriannet-rgblights.conf` each carry a
  `# Managed by teriannet.rgblights` line. Setup refuses to replace a file
  without it, and the uninstaller keeps one. The uninstaller does not unload
  `acpi_call`, which other tools may use: unload it yourself with
  `sudo modprobe -r acpi_call` if nothing else needs it, and remove the
  package with `sudo pacman -Rns acpi_call-dkms`.
- The helper refuses to run on non-HP machines, and refuses to write on boards
  other than the tested one (see below).
- The widget treats all command output and the state file as untrusted: device
  names are shown as plain text, every `openrgb` and helper call has a deadline,
  probe output is cut at a byte limit before it is read, sizes are capped, colours and numbers are
  validated, and commands are built as argument lists (no shell interpolation).

This is unofficial, reverse-engineered firmware access. It worked without any
problem on the tested machine, but it comes with no warranty (see LICENSE).

## Other HP models

Tested on: **HP OMEN 16L Gaming Desktop TG03** (board `8D31`, BIOS F.13).

On another HP the helper installs, reads, and refuses writes until you allow
them. To try your model:

```bash
sudo omen-light support                 # PASS 0 ... means the firmware has the lighting command
sudo omen-light get-anim 0              # the lighting table; see docs/HP-LIGHTING.md
sudo mkdir -p /etc/omen-light && sudo touch /etc/omen-light/allow-untested
sudo omen-light set-color ff0000        # do the case lights turn red?
```

If it works, please open an issue or pull request with your model and board
name (`cat /sys/class/dmi/id/board_name`) so it can be added to the tested list.
OMEN laptops are a different case: their keyboard lighting is handled by the
kernel's `hp-wmi` driver.

## How it works

- `manifest.json`, `BarWidget.qml`, `Lights.js`, `i18n/` — the widget (repo
  root, so `omarchy plugin add` works). `Lights.js` holds the pure logic
  (parsing `openrgb -ld`, validating saved state, building commands) so it can
  be unit-tested with node.
- `th80-led` reads the keyboard's configuration and writes only when LEDs
  change. Each write refreshes the clock to local time and preserves image
  slots, orientation, key lock and unrelated settings.
- `helper/omen-light` — the root helper for the HP lighting, calling
  `\_SB.WMID.WMAA` (HP's BIOS WMI method) through `/proc/acpi/call`.
- `docs/HP-LIGHTING.md` — how the HP lighting interface was worked out, and the
  table layout.
- `tools/patch-acpi-call.sh` — optional, for research only: rebuilds acpi_call
  with a larger reply buffer so full 128-byte firmware tables can be read.

## Tests

```bash
tests/run.sh
```

Runs Node.js widget tests, HP dry-run tests, Python keyboard tests with a
simulated USB device, and udev rule validation. No root or hardware needed.

## Licence

MIT — see [LICENSE](LICENSE).
