# Network Monitor

[中文](README.md) | [English](README_EN.md)

Network Monitor is a lightweight macOS menu bar utility that displays real-time upload speed, download speed, CPU usage, and memory usage. It runs entirely in the menu bar without a Dock icon.

## Features

- Displays real-time upload and download speed in the menu bar
- Displays CPU and memory usage
- Uses a compact, fixed-width two-line layout to reduce visual jitter
- Supports refresh intervals of `0.5`, `1`, `2`, or `5` seconds
- Lets you show or hide network, CPU, and memory metrics independently
- Lets you show or hide the menu bar logo
- Supports launch at login
- Shows detailed metrics and the active network interface count in its menu
- Aggregates all active, running, non-loopback network interfaces
- Requires no third-party runtime or external service

> The fan section currently shows "System Auto" as a placeholder. This version does not read or control fan speed.

## Requirements

### To run the app

- macOS 13 Ventura or later

### To build from source

- macOS 13 Ventura or later
- Xcode or Xcode Command Line Tools with the Swift compiler

## Installation

### Install from a GitHub Release

1. Open the project's **Releases** page.
2. Download `Network-Monitor-vX.Y.Z-macOS.zip`.
3. Extract the archive and move `Network Monitor.app` to `/Applications`.
4. Open `Network Monitor.app` from Applications.

Public builds currently use ad-hoc signing and are not notarized by Apple. If macOS blocks the first launch:

1. Control-click `Network Monitor.app` in Finder and choose **Open**.
2. If it is still blocked, open **System Settings -> Privacy & Security** and allow Network Monitor to open.

### Build from source

```bash
git clone https://github.com/s65b40/network-monitor.git
cd network-monitor
./scripts/build_app.sh
open "Network Monitor.app"
```

The app bundle is generated as `Network Monitor.app` in the project root. The build script targets the current Mac's processor architecture and applies an ad-hoc signature.

## Usage

### Read the live status

Network Monitor does not open a main window or appear in the Dock. After launch, check the macOS menu bar:

- `↑`: current upload speed
- `↓`: current download speed
- `CPU`: current CPU usage
- `MEM`: current memory usage

Click the menu bar item to see:

- Upload and download speed
- CPU usage
- Used memory, total memory, and usage percentage
- Active network interface count
- Fan placeholder status

The network rate may briefly show `0 B/s` after launch because two samples are required to calculate a rate.

### Change settings

Click Network Monitor in the menu bar and choose **Settings...**:

- **Refresh interval**: choose `0.5 s`, `1 s`, `2 s`, or `5 s`
- **Show logo**: show or hide the menu bar icon
- **Menu bar metrics**: independently control network, CPU, and memory metrics
- **Launch at login**: start the app after you log in to macOS

Settings are saved automatically and applied immediately. At least one of the network, CPU, or memory metrics must remain enabled.

The application UI currently uses Chinese labels. The English labels above describe the corresponding controls.

### Enable launch at login

Move the app to `/Applications` and run the complete `Network Monitor.app` bundle first. Then:

1. Open **Settings...**.
2. Enable **Launch at login** (`登录时自动启动`).
3. If approval is required, open **System Settings -> General -> Login Items** and allow Network Monitor.

Running `.build/release/NetworkMonitor` directly is useful for debugging but cannot reliably test login item registration.

### Quit the app

Click Network Monitor in the menu bar and choose **Quit Network Monitor** (`退出 Network Monitor`).

## Metric Details

- **Network rate**: reads local macOS network interface byte counters and calculates their change per second across active, non-loopback interfaces.
- **CPU usage**: calculates usage from macOS per-processor tick counters.
- **Memory usage**: calculates usage from physical memory and local VM statistics.
- **Active interfaces**: counts interfaces that are up, running, and not loopback interfaces.

When multiple network interfaces are active, the displayed rate is their combined rate rather than the rate of a single Wi-Fi or Ethernet interface.

## Project Structure

```text
.
├── .github/
│   ├── ISSUE_TEMPLATE/          # Issue templates
│   └── workflows/build.yml      # Build and release automation
├── Resources/
│   ├── AppIcon.icns             # Application icon
│   └── Info.plist               # Application metadata and version
├── Sources/NetworkMonitor/
│   └── main.swift               # AppKit application source
├── docs/
│   ├── RELEASE.md               # Release process
│   └── release-notes/           # Version-specific release notes
├── scripts/
│   ├── build_app.sh             # Builds the .app bundle
│   ├── generate_icon.swift      # Icon generator source
│   └── package_release.sh       # Creates the release zip
├── CHANGELOG.md
├── LICENSE
└── Package.swift
```

`.build/`, `dist/`, and `Network Monitor.app/` are generated locally and are not committed to Git.

## Packaging and Releases

Create a release archive:

```bash
./scripts/package_release.sh
```

Example output:

```text
dist/Network-Monitor-v0.1.0-macOS.zip
```

When a `v*` tag matching the version in `Resources/Info.plist` is pushed, GitHub Actions verifies the version, builds the app, and creates a GitHub Release:

```bash
git tag v0.1.0
git push origin v0.1.0
```

See [docs/RELEASE.md](docs/RELEASE.md) for the complete process.

## Privacy

Network Monitor does not upload network traffic, system metrics, or other data. All metrics are read through local macOS system APIs and calculated on the device. The app does not inspect packet contents.

## Known Limitations

- The application UI currently uses Chinese.
- This version does not read or control fan speed.
- Default release builds use ad-hoc signing and are not Developer ID signed or notarized by Apple.
- Network speed is aggregated across all active, non-loopback interfaces.

## Acknowledgements

This tool was developed with the assistance of OpenAI Codex.

## License

This project is available under the [MIT License](LICENSE).
