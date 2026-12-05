# M7 Control

Lightweight native macOS menu bar app for controlling **Samsung Smart Monitors** (M7 / M8 / M5) over local Wi-Fi.

Samsung Smart Monitors don't support DDC/CI over USB-C or HDMI. M7 Control talks directly to the monitor's local **Samsung IP Control** HTTPS JSON-RPC API (port `1516`)—no cloud account, no software dimming, zero external dependencies.

## Features

- **Hardware brightness (`0–100%`)** — adjusts the actual panel backlight
- **Volume & mute** — direct speaker volume control
- **Input switching** — `USB-C`, `HDMI 1`, `HDMI 2`
- **Picture tweaks** — Contrast, Color, Sharpness, Black Level
- **Power / Standby** — with Wake-on-LAN fallback
- **Shortcuts & native HUD** — optional `⌘ + Brightness Keys`, Mac Volume keys, or custom recorded shortcuts
- **Auto-discovery & Launch at Login**

## Setup

1. On your Samsung monitor, enable **IP Remote**:
   `Settings → All Settings → Connection → Network → Expert Settings → IP Remote → Enable`
2. Build and run (requires Xcode Command Line Tools):
   ```bash
   ./build.sh
   open "build/M7 Control.app"
   ```
   *(Optional: drag `build/M7 Control.app` into `/Applications`.)*
3. Click the menu bar icon → **Settings (⚙)** → **Find** → **Pair Now**, then click **Allow** on your monitor with the remote while on your Mac's input.

Config and token are stored locally at `~/.config/m7ctl/config.json` (`0600`).

## Releases

Every push to `main` is built and signed by GitHub Actions and published to [GitHub Releases](https://github.com/matejgerek/m7-control/releases).
The app is installed and kept up to date through [Hub](https://github.com/matejgerek/hub).

## License

MIT
