# Network Monitor

Network Monitor is a lightweight macOS menu bar app that shows real-time upload and download speed.

它是一个很小的 macOS 状态栏工具，用来纵向显示当前网络上行和下行速率。

## Features

- Shows upload and download speed directly in the macOS menu bar
- Shows CPU usage and memory usage
- Uses a compact two-line, fixed-width display to avoid visual jitter
- Refresh interval setting: 0.5s, 1s, 2s, or 5s
- Choose which metrics appear in the menu bar
- Optional menu bar logo
- Launch at login support
- Shows active network interface count in the menu
- Fan control area is reserved in settings, but direct fan speed adjustment is not enabled in this build
- Runs as a menu bar app with no Dock icon
- No third-party runtime dependency

## Requirements

- macOS 13 Ventura or later
- Xcode or Xcode Command Line Tools with Swift

## Build

```bash
./scripts/build_app.sh
```

The app bundle will be generated at:

```text
Network Monitor.app
```

## Run

```bash
open "Network Monitor.app"
```

If macOS blocks the app because it is not notarized, open **System Settings -> Privacy & Security** and allow it, or build it locally from source.

## Settings

Click the menu bar speed text and choose **Settings...**.

Available settings:

- Refresh interval
- Show or hide the menu bar logo
- Show or hide network, CPU, and memory metrics in the menu bar
- Launch at login

The fan section currently stays in system-auto mode. Direct fan speed control on macOS requires SMC/private APIs and usually a privileged helper, so it is intentionally not enabled in the public build yet.

For launch at login, macOS may require approval in **System Settings -> General -> Login Items**.

## Packaging A Release

```bash
./scripts/package_release.sh
```

This creates a zip file under `dist/`, for example:

```text
dist/Network-Monitor-v0.1.0-macOS.zip
```

You can upload that zip to a GitHub Release.

## Privacy

Network Monitor does not send network data anywhere. It reads local network interface byte counters using macOS system APIs and displays the calculated speed locally.

## Notes

- The displayed network speed aggregates active, non-loopback network interfaces.
- CPU usage is calculated from macOS per-processor tick counters.
- Memory usage is calculated from local VM statistics.
- The release build is ad-hoc signed by default. It is not notarized unless you add your own Apple Developer signing and notarization workflow.
- Running `./.build/release/NetworkMonitor` directly is useful for debugging, but launch-at-login registration should be tested from `Network Monitor.app`.

## License

MIT
