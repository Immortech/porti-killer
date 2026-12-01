# Porti Killer

See which project owns a busy port and stop its server from the macOS menu bar. Hover to peek at listening ports. Click to see each server’s CPU, resident memory, Git branch, and the agent or terminal that launched it. Search the list, open a server in your browser, or review detached servers with **Tidy up**.

<img src="docs/images/menu-bar.png" width="548" alt="Dark Porti Killer panel with three local servers, their branches, CPU and memory readings, and controls for cleanup and keep-awake">

*The native panel with three disposable Node servers. Their project folders and branches distinguish them at a glance. The resource readings are from the capture.*

## Install from source

You need macOS 14 or later, Git, and a Swift 6 toolchain. If you need Apple’s developer tools, run `xcode-select --install` and finish the installer first.

```sh
git clone https://github.com/Immortech/porti-killer.git
cd porti-killer
./scripts/install.sh
open "$HOME/Applications/Porti Killer.app"
```

Look for **Porti Killer** in the menu bar. **Stop** shows the process and every listening port it owns before asking it to quit. If it keeps listening, **Force Quit** is available with a second confirmation.

**Keep awake** offers a timer or an agent-activity mode. For a MacBook session with the lid closed, select a mode and enable **Keep awake with lid closed**. macOS asks for administrator approval for that session. Porti Killer restores sleep when the session ends and preserves an already enabled system override.

## Contribute

Fork the repo, run `swift test` with Xcode selected, and try your change with a disposable local server. The [contributor guide](CONTRIBUTING.md) covers development setup, testing, and pull requests. [MIT license](LICENSE).

[Product behavior](docs/product.md) · [Architecture](docs/architecture.md) · [Acceptance checks](docs/acceptance.md)
