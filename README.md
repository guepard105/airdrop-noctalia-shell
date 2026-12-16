# AirDrop for Noctalia Shell

> 🇫🇷 **Français :** [lire ce README en français](README.fr.md)

[![License](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE)
[![Platform](https://img.shields.io/badge/platform-Linux%20%2F%20Wayland-lightgrey.svg)](#prerequisites)
[![Noctalia](https://img.shields.io/badge/Noctalia-v5.6%2B-8A2BE2.svg)](https://noctalia.dev)
[![Version](https://img.shields.io/badge/version-1.5.0-success.svg)](plugin.toml)

Plugin [Noctalia Shell](https://noctalia.dev) v5 that drives **omdrop** — the free AirDrop/AWDL implementation for Linux — directly from the bar, with an Apple-inspired interface.

Send and receive files with an iPhone, an iPad, or a Mac without leaving the desktop: automatic network switching, right-click sending, automatic opening of received files, and visibility to Apple devices.

<p align="center">
  <img src="docs/apercu.png" alt="Noctalia AirDrop panel" width="300">
</p>
<p align="center">
  This picture is in french because it's just an illustration, it can also be in english.
</p>

## Table of Contents

- [Features](#features)
- [Prerequisites](#prerequisites)
- [Installation](#installation)
- [Usage](#usage)
- [Settings](#settings)
- [AirDrop "Contacts Only"](#airdrop-contacts-only)
- [Command Line and IPC](#command-line-and-ipc)
- [Architecture](#architecture)
- [Troubleshooting](#troubleshooting)
- [Security](#security)
- [Uninstallation](#uninstallation)
- [Credits](#credits)
- [License](#license)

## Features

- **Bar widget** with a "radar" icon: blue (`#0a84ff`) when AirDrop is active, theme color otherwise.
  - Remaining time displayed next to the icon (option).
  - Left click: open the panel; right click: toggle on/off.
  - Status tooltip.
- **Apple-style panel**:
  - Large rounded blue square when active, gray when inactive.
  - Title "AirDrop On" / "AirDrop Off" and subtitle "Visible for m:ss".
  - "Visible to Nearby Devices" toggle.
  - "Send a File" button with a `zenity`, `kdialog`, or `yad` picker.
  - Result message: "Sent ✓" or "Failed".
- **"Send via AirDrop" context menu**: right-click one or more files in **Dolphin** or **Nautilus** → immediate send. The plugin opens a discovery window if AirDrop is off, waits until a device is actually heard, sends, then closes the window and switches back to Ethernet.
- **Automatic opening of received files**: each received file is opened with the default application, with a notification recalling its name. Received **web links** (`.url` / `.webloc`) open in the browser straight away (the `open_links` setting, on by default; untick it to get a notification with an **Open** button instead). Opening always goes through `scripts/airdrop-open-link.sh`, which only accepts `http(s)` URLs (never `file://`, `javascript:`, or app schemes). Executable files are never opened on their own (content supplied by the sender = phishing risk); they are only announced. Files arrive in the folder configured by the `download_dir` setting, which defaults to the system download folder (`xdg-user-dir DOWNLOAD`, e.g. `~/Téléchargements` on a French system).
- **Automatic network switching**: Wi-Fi takes priority as soon as AirDrop is active or a send starts; return to Ethernet as soon as AirDrop is disabled or the window expires. Wi-Fi is never turned off (AWDL needs it); only the IPv4 route metric changes, with no network interruption.
- **Visibility to Apple devices**: the plugin launches the AWDL mDNS responder (`awdl-mdns-respond.py`) provided by omdrop, without which an iPhone sees the `_airdrop._tcp` service but cannot resolve the machine's name.
- **Control center tile**: on/off toggle with remaining time.
- **Background service**: the only component that runs `omdrop`; it publishes the state (active, remaining time, sending, result, error) to the other components via Noctalia's shared state channel.

## Prerequisites

- Linux with **Wayland** (tested on CachyOS / Arch + Hyprland).
- [Noctalia Shell](https://noctalia.dev) **v5.6** or later (`plugin_api` 53; tested up to 5.8).
- **[omdrop](https://github.com/netmojo-systems/omdrop-plugin)** **v0.22** or later, installed and working:
  - Apple Silicon Broadcom cards: [omdrop-awdl](https://github.com/netmojo-systems/omdrop-awdl);
  - other Wi-Fi cards: [omdrop-owl / Owly](https://github.com/t4t5/owly);
  - `omdrop` binary expected in `PATH` (usually `~/.local/bin`).
  - optional but recommended: **omdrop-core** (`omdrop install-core`), the Rust receiver. omdrop's Python receiver is being retired.
- **python3 3.11+** (omdrop reads its config with `tomllib`).
- **NetworkManager** (`nmcli`) for the automatic Wi-Fi/Ethernet switch.
- **zenity** (or `kdialog` / `yad`) for the file picker.
- **notify-send** (`libnotify` package) for notifications.
- **Dolphin** and/or **Nautilus** for the context menu entry (optional).
- `ufw` if you use it as your firewall (see below).

On Arch / CachyOS:

```bash
sudo pacman -S zenity libnotify networkmanager
```

## Installation

```bash
git clone https://github.com/guepard105/airdrop-noctalia-shell.git
cd airdrop-noctalia-shell
./install.sh --polkit
```

`install.sh`:

1. copies the plugin to `${XDG_DATA_HOME:-~/.local/share}/noctalia/plugins/airdrop` ;
2. installs the **Send via AirDrop** entry in Dolphin (`kio/servicemenus`) and Nautilus (`nautilus/scripts`) ;
3. registers `airdrop-noctalia-link.desktop` as the handler for `.url` / `.webloc` links, so double-clicking a received link opens the browser (omdrop's own handler calls `omarchy-launch-browser`, absent outside Omarchy) ;
4. checks dependencies ;
5. with `--polkit`, installs the `airdrop-mdns-ctl` root helper and the polkit rule that avoid password prompts for the mDNS responder ;
6. enables the plugin in Noctalia.

Without `--polkit`, installation is still possible: polkit will simply ask for the password again each time its cache expires (about every 5 minutes), which can interrupt a receive window.

### Firewall

Receiving uses the `awdl0` interface. If `ufw` is active, allow it once:

```bash
sudo ufw allow in on awdl0 comment "AirDrop AWDL"
```

Without this rule, mDNS requests (port 5353) and the receiver (port 8771) are blocked: the machine does not appear.

### Activation

```bash
noctalia msg plugins enable gilles/airdrop
```

Then, in Noctalia:

1. add the **AirDrop** widget via the bar's widget picker ;
2. (optional) add the **AirDrop** tile to the control center.

## Usage

### Bar widget

- Left click: open the panel.
- Right click: toggle on / off.
- The tooltip shows the current state; the remaining time can be displayed next to the icon.

### Panel

The panel shows the on/off state, the remaining visibility time, the "Visible to Nearby Devices" toggle and the "Send a File" button. This button opens a picker (`zenity`, `kdialog`, or `yad`), then starts the send via `omdrop send`. The result appears in the panel ("Sent ✓" or "Failed").

### Right-click sending

1. select one or more files in Dolphin or Nautilus ;
2. right-click → **Send via AirDrop** (Nautilus: *Scripts → Send via AirDrop*) ;
3. if AirDrop is off, a discovery window opens for the duration of the send, then closes.

The destination device must have its AirDrop sheet open to be discovered (on iPhone: Control Center → AirDrop).

### Receiving and automatic opening

During a receive window, `airdrop-open-watch.sh` follows the journal of `airdrop-receiver.service`. Each stored file is opened with the default application and announced by a notification.

To check without waiting for an actual send:

```bash
~/.local/share/noctalia/plugins/airdrop/scripts/airdrop-open-watch.sh --replay
```

### Network switching

| AirDrop state | Default route |
|---|---|
| Off | Ethernet (metric 100) |
| Active / receiving | Wi-Fi (metric 100) |
| Sending in progress | Wi-Fi (metric 100) |

The switch uses `nmcli device reapply`: it cuts neither Wi-Fi (needed by AWDL) nor the active connection, and does not lose the DHCP lease. The return to Ethernet also happens when the receive window expires.

NetworkManager connection names are not hard-coded: the script detects existing Wi-Fi and Ethernet connections.

## Settings

Settings are located in **Settings → Plugins → AirDrop**:

| Setting | Description |
|---|---|
| Target device (`target`) | Optional device passed to `omdrop send`. |
| Refresh interval | From 2 to 60 seconds. |
| Icon (`glyph`) | Glyph used for the widget icon. |
| Receiving folder (`download_dir`) | Folder where received files are saved. Empty = system download folder (`xdg-user-dir DOWNLOAD`, then `~/Downloads`). Changing it applies to new files only. |
| Automatic network switch (`auto_network`) | On by default. Switch the default route to Wi-Fi while AirDrop is active or sending, then back to Ethernet. Disable it if you manage your own routing. |
| Open received links (`open_links`) | On by default. A received web link (`.url` / `.webloc`) opens in the browser as it arrives. Untick it to get a notification with an **Open** button instead. Only `http(s)` links are ever opened. |
| Show remaining time | Option to display the remaining time in the widget. |

## AirDrop "Contacts Only"

By default, the machine uses a **self-signed** identity (`~/.omdrop/keys/certificate.self-signed.pem`). It allows receiving from anyone, or only from authorized senders, and sending to devices set to **Everyone**.

However, an iPhone set to **Contacts Only** will not see the machine: Apple only displays and accepts devices presenting an AirDrop identity **signed by Apple**, whose Apple ID is in the contacts. This is not a plugin limitation but a protocol one; there is no way to "declare" a Linux machine as a contact without such an identity.

Two options:

- **the simplest**: leave the iPhone on "Everyone for 10 Minutes" for the duration of the exchange ;
- **Apple identity**: extract the AirDrop certificate, its private key and the validation record from a Mac signed in to your Apple account (`~/.omdrop/keys/certificate.pem`, `key.pem`, `validation_record.cms`), then import them. omdrop knows how to use them (files or 1Password) but does not obtain them for you; extraction is invasive (SIP disabled, Frida on `sharingd`) and reserved for a Mac you control.

In the other direction, you can restrict **who can send you** files:

```bash
omdrop senders add ton-apple-id@icloud.com   # Apple ID de l'iPhone
omdrop visibility contacts
```

Only devices on this list see the machine and can drop files on it; everything else is rejected before reading data.

## Command Line and IPC

The daemon can be controlled via Noctalia:

```text
noctalia msg plugin gilles/airdrop:daemon all refresh
noctalia msg plugin gilles/airdrop:daemon all toggle
noctalia msg plugin gilles/airdrop:daemon all on
noctalia msg plugin gilles/airdrop:daemon all off
noctalia msg plugin gilles/airdrop:daemon all send
noctalia msg plugin gilles/airdrop:daemon all drop "/chemin/fichier1
/chemin/fichier2"
```

The `drop` event accepts a list of paths separated by line breaks; this is what the context menu uses.

## Architecture

The **background service** (`service.luau`) is the only component that runs `omdrop` commands. It queries `omdrop status`, determines the state (active, remaining time, sending, result, error) and publishes it via Noctalia's shared state channel.

The interface components — bar widget (`widget.luau`), panel (`panel.luau`) and control center tile (`shortcut.luau`) — read this state and send their actions to the daemon.

Bash scripts provide the concrete operations:

| Script | Role |
|---|---|
| `scripts/airdrop-ctl.sh` | Enable / disable under a lock: network → `omdrop` → mDNS responder → receive monitoring, writing `ctl.state`. |
| `scripts/airdrop-network.sh` | Wi-Fi / Ethernet route metric switch, verified against the real default route (`reset` restores automatic metrics). |
| `scripts/airdrop-dir.sh` | Resolves and applies the receiving folder (`xdg-user-dir DOWNLOAD` by default). |
| `scripts/airdrop-send.sh` | Picker, discovery window if needed, `omdrop send`, journal and notifications, writing `send.state`. |
| `scripts/airdrop-menu-send.sh` | Context menu entry, via the daemon. |
| `scripts/airdrop-open-watch.sh` | Follows the receiver journal and opens received files; a received link is opened (or offered, if `open_links` is off). |
| `scripts/airdrop-open-link.sh` | Opens the web link in a `.url` / `.webloc` file: `http(s)` only, `xdg-open` with a `gio` fallback. Also registered as the system handler for both types. |
| `scripts/airdrop-status.sh` | Passes through `omdrop status --json`. |
| `scripts/airdrop-network.sh` | Wi-Fi / Ethernet switching by route metric. |

```text
.
├── plugin.toml
├── service.luau          # daemon: shared state, IPC, omdrop
├── widget.luau           # bar icon
├── panel.luau            # Apple-style panel
├── shortcut.luau         # control center tile
├── scripts/              # concrete operations (bash)
├── translations/         # fr / en
├── docs/
│   └── apercu.png        # panel screenshot
├── packaging/
│   ├── 49-airdrop.rules  # polkit rule (only /usr/lib/omdrop/*)
│   └── airdrop-mdns-ctl  # narrow root helper for the mDNS responder
├── install.sh
├── uninstall.sh
├── LICENSE
├── README.md             # this file (English)
├── README.fr.md          # French version
```

## Troubleshooting

- **The plugin does not appear**: check the Noctalia configuration.

  ```bash
  noctalia config validate
  noctalia msg plugins list | grep airdrop
  ```

- **The state does not update**: inspect omdrop's raw output.

  ```bash
  ~/.local/share/noctalia/plugins/airdrop/scripts/airdrop-status.sh --raw
  ```

- **The "Send via AirDrop" entry does not appear**: check the file and refresh the KIO cache.

  ```bash
  ls ~/.local/share/kio/servicemenus/airdrop-noctalia.desktop
  kbuildsycoca6 --noincremental
  ```

- **A received file does not open**:

  ```bash
  ~/.local/share/noctalia/plugins/airdrop/scripts/airdrop-open-watch.sh --replay
  tail -20 ~/.cache/airdrop-widget.log
  ```

- **The Apple device does not see the machine**: check the `ufw` rule, the mDNS responder and the visibility mode.

  ```bash
  sudo ufw status | grep awdl0
  pgrep -af awdl-mdns-respond.py
  omdrop status --json
  ```

- **Password prompts**: the polkit rule is not installed.

  ```bash
  sudo install -m 644 packaging/49-airdrop.rules /etc/polkit-1/rules.d/
  ```

- **Logs**:
  - Noctalia: `~/.cache/noctalia/noctalia.log`
  - AirDrop scripts (network, sends, openings): `~/.cache/airdrop-widget.log`
  - mDNS responder: `~/.cache/airdrop-responder.log`

## Security

- **polkit rule** (`packaging/49-airdrop.rules`): it allows members of the `wheel` group to run, without a password, only root-owned executables under `/usr/lib/omdrop/` via `pkexec` (in practice the dedicated `airdrop-mdns-ctl` helper), plus the existing omdrop D-Bus actions. Earlier versions also allowed `python3`, `setsid`, `pkill` and `ufw`, which was a trivial root escalation; that has been removed. It is installed only with `./install.sh --polkit` (or manually) and can be removed with `./uninstall.sh --polkit`.
- **Self-signed identity**: AirDrop private keys stay in `~/.omdrop/keys` (mode 600). Never share them in a bug report.
- **Automatic opening**: ordinary files are opened, and `.url` / `.webloc` links open in the browser as they arrive (`open_links`, on by default). Untick it to be offered a notification with an **Open** button instead. Either way, only `http(s)` URLs are opened, and only after the file's first 64 KiB are parsed — anything else is refused with a notification.
- **Network**: the switch only changes the IPv4 route metric of NetworkManager connections; no connection is cut.

## Uninstallation

```bash
./uninstall.sh           # retire le plugin et les menus
./uninstall.sh --polkit  # retire aussi la règle polkit
```

## Credits

- [omdrop](https://github.com/netmojo-systems/omdrop-plugin) — AirDrop/AWDL implementation for Linux, and its [omdrop-awdl](https://github.com/netmojo-systems/omdrop-awdl) / [omdrop-owl](https://github.com/t4t5/owly) backends.
- [Noctalia Shell](https://noctalia.dev) — bar and plugin API.
- The interface reuses Apple's AirDrop visual cues for ergonomics; this project is neither affiliated with nor endorsed by Apple.

## License

[MIT](LICENSE) © 2026 guepard105
