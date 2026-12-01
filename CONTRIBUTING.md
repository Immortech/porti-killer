# Contributing

Bug reports, interface improvements, and documentation fixes are welcome. For a bug, include your macOS version, how to reproduce it with a sample project, and what you saw. Replace usernames, private paths, and unrelated processes in screenshots or logs. [Open an issue](https://github.com/Immortech/porti-killer/issues)

## Work locally

1. Fork the repository on GitHub and clone your fork. Open a branch for your change.
2. Use a Mac running macOS 14 or later with a Swift 6 toolchain. Run the following from the repository root.

```sh
swift --version
swift test
./scripts/build-app.sh
open "build/Porti Killer.app"
```

If XCTest is unavailable with Command Line Tools, install a compatible Xcode and run `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift test`. This selects Xcode for that command. [Apple’s Xcode downloads and system requirements](https://developer.apple.com/support/xcode/)

## Find your way around

| Area | Where to start |
| --- | --- |
| Menu-bar interaction and SwiftUI views | `Sources/PortiKiller` and the [product spec](docs/product.md) |
| Listening ports, process identity, and termination | `Sources/PortiKit` and the [architecture](docs/architecture.md) |
| Regression tests and hands-on checks | `Tests/PortiKitTests` and the [acceptance checklist](docs/acceptance.md) |
| Instructions for coding agents | [AGENTS.md](AGENTS.md) |

To update the README screenshot after building, run the following from the repository root. The app renders its own panel with sample listeners so the image is safe to share.

```sh
"build/Porti Killer.app/Contents/MacOS/PortiKiller" --capture-preview docs/images/menu-bar.png
```

## Open a pull request

Keep each change focused. Describe what a user can now do, include the checks you ran, and attach a screenshot for a visible UI change. Update the relevant living doc alongside a behavior change. For stop or force-quit verification, use a server you started for the test.
