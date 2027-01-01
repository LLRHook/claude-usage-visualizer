# Claude Usage Bar

A native macOS menu bar app that visualizes your Claude API usage in real time.

![Swift](https://img.shields.io/badge/Swift-6.2-F05138?logo=swift&logoColor=white)
![macOS](https://img.shields.io/badge/macOS-14+-000000?logo=apple&logoColor=white)
![SwiftUI](https://img.shields.io/badge/SwiftUI-blue?logo=swift&logoColor=white)

## What It Does

Sits in your macOS menu bar and displays your Claude usage stats at a glance. Click the icon to see a detailed popover with usage charts, pace coaching, and a fun farm-themed visualization. Includes auto-updates via Sparkle.

## Features

- **Menu bar icon** with dynamic usage rendering
- **Usage charts** showing consumption over time
- **Pace coaching** to help manage usage against plan limits
- **Usage history** tracking across sessions
- **Farm scene** with repo-based farm visualization and weather model
- **Settings panel** for credential management
- **Auto-updates** via Sparkle framework
- **Mock server** for local development/testing

## Tech Stack

| Component | Technology |
|-----------|-----------|
| Language | Swift 6.2 |
| UI | SwiftUI |
| Platform | macOS 14+ |
| Auto-update | Sparkle 2.11.2 |
| Testing | Synthetic Swift dashboard checks, XCTest, Python mock server |

## Dashboard checks

Run `make check-dashboard` from the repository root with a Swift 6 toolchain on macOS or Linux. Building the menu bar app and running the full XCTest suite require macOS and Xcode.
This compiles the history, response and pace models directly and runs fixed,
in-memory samples. It needs no app launch, account, saved history, mock server
or package download. CI runs the same check before building the app.

Chart ranges include both endpoints. Sparse windows keep their readings.
Dense windows show means for each occupied time bucket, with the most recent
raw reading shown separately by the dots and legend. Missing percentages
do not create zero readings. Pace estimates use up to five recent samples
and only predict a limit if it comes before the next reset.

## Plan the next hour

Each gauge has its own target in percentage points. The app divides the remaining percentage points evenly over the time until that window resets. With 62.5% used and 150 minutes left, the five-hour gauge shows 15 points for the next hour. A weekly window at 60% with 100 hours left shows 0.4 points for the same hour. Use both independently. They have different denominators.

If less than an hour remains, the target stops at that reset. Missing, invalid and expired values produce no target. The gauge shows a dash for a missing reading. A measured zero is valid. These figures are planning estimates and say nothing about token counts or charges. The separate coaching row estimates the recent trend from actual observations.

The coach reuses local hour boundaries from the previous calculation. It recomputes rates from the current readings, drops expired hours and invalidates the saved boundaries when the calendar or time zone changes.

## Building

The package manifest requires Swift 6.2 or later. CI uses [Xcode 26.6 on macOS 26](https://github.com/actions/runner-images/blob/main/images/macos/macos-26-Readme.md). The deployment target remains macOS 14. XcodeGen and SwiftPM both pin [Sparkle 2.11.2](https://github.com/sparkle-project/Sparkle/releases/tag/2.11.2).

```bash
# Generate the ignored Xcode project from macos/project.yml
make generate

# Build the debug app
make build

# Run
make run

# Clean
make clean
```

## Project Structure

```
macos/Sources/ClaudeUsageBar/
├── ClaudeUsageBarApp.swift     # App entry point
├── AppDelegate.swift           # Menu bar setup
├── MenuBarIconRenderer.swift   # Dynamic icon rendering
├── PopoverView.swift           # Main popover UI
├── UsageChartView.swift        # Usage visualization
├── UsageService.swift          # API data fetching
├── UsageModel.swift            # Usage data model
├── UsageHistoryModel.swift     # Data points and chart ranges
├── UsageHistory.swift          # Rolling history and chart aggregation
├── UsageHistoryService.swift   # History persistence
├── PaceCoachService.swift      # Usage pacing logic
├── SessionPace.swift           # Even share to the next reset
├── RepoFarmModel.swift         # Farm visualization model
├── RepoFarmService.swift       # Farm data service
├── FarmSceneView.swift         # Farm scene rendering
├── FarmWeatherModel.swift      # Weather effects
├── CowView.swift               # Farm cow rendering
├── SettingsView.swift          # Settings panel
├── StoredCredentials.swift     # Secure credential storage
└── AppUpdater.swift            # Sparkle auto-update
scripts/
├── check-dashboard.swift       # Offline model regression checks
└── mock-server.py              # Local mock API for development
```
