# SpeedBar

A minimal menu bar speed test for macOS 26+ with a horizontal Liquid Glass popover.

<p align="center">
  <img src="docs/screenshots/popover-result.png" alt="SpeedBar popover after a finished test, showing the speedometer, download and upload results, throughput chart, ping and jitter" width="720">
</p>

- **Left click** the menu bar gauge to open the popover. It either starts a test right away or shows a **Start** button, depending on *Settings → General → Start test automatically*.
- **Right click** for a quick menu (Start/Stop, last result, Settings, Quit).
- It measures ping, jitter, download and upload against Cloudflare's public speed test edge (`speed.cloudflare.com`), using parallel streams and skipping a warm-up window.

## Screenshots

| Start screen (auto-start off) | Settings |
| --- | --- |
| <img src="docs/screenshots/popover-start.png" alt="SpeedBar popover before a test, with the lightning Start button in the speedometer and the last result on the right" width="440"> | <img src="docs/screenshots/settings-general.png" alt="SpeedBar Settings window, General tab" width="330"> |

## Build & run

```bash
./build.sh --run        # builds build/SpeedBar.app and launches it
./build.sh --install    # copies it to /Applications and launches it
```

Requires Xcode 26+ (Swift 6.2+). The app is ad-hoc signed and has no Dock icon (`LSUIElement`).

## Settings

| Tab | Options |
| --- | --- |
| General | Auto-start on open, background tests (30 min to 12 h), menu bar display (icon / icon + last result / last result), launch at login, completion sound, show public IP |
| Test | Unit (Mbps / MB/s / Gbps), speedometer scale (100 Mbps to 10 Gbps), duration per phase, parallel connections, latency samples, include upload, restore defaults |
| History | Averages, results table (delete with ⌫ or the context menu), export CSV, clear, keep history |
| About | Version and info |

## Developer flags

```bash
build/SpeedBar.app/Contents/MacOS/SpeedBar --cli-test         # run one test, print the result
build/SpeedBar.app/Contents/MacOS/SpeedBar --snapshot ./snaps # render the popover/settings to PNGs
open build/SpeedBar.app --args --open-popover                 # open the popover on launch
open build/SpeedBar.app --args --open-settings
```

## Layout

```
Sources/SpeedBar/
  App/        main.swift, AppDelegate (status item, popover, settings window, scheduler), DebugTools
  Engine/     SpeedTestEngine (Cloudflare meta, latency, throughput)
  Model/      SpeedTestModel (test state + history), Preferences (UserDefaults-backed)
  Views/      PopoverView, GaugeView, SettingsViews, Theme
scripts/make-icon.swift   generates Support/AppIcon.icns
```
