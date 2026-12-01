# Porti Killer

See which project owns a busy port and stop its server from the macOS menu bar. Hover to peek at your listening TCP ports. Click the icon to keep the list open, inspect a process, or stop it.

<img src="docs/images/menu-bar.png" width="420" alt="Porti Killer showing garden-web on port 3000 and garden-api on port 3001, each with its own Stop button">

*The app panel with sample projects. Both servers run as `node`. Their project folders tell you which one owns port 3000.*

## Install from source

You need macOS 14 or later, Git, and a Swift 6 toolchain. If you need Apple’s developer tools, run `xcode-select --install` and finish the installer first.

```sh
git clone https://github.com/Immortech/porti-killer.git
cd porti-killer
./scripts/install.sh
open "$HOME/Applications/Porti Killer.app"
```

Look for **Porti Killer** in the menu bar. **Stop** shows the process and every listening port it owns before asking it to quit. If it keeps listening, **Force Quit** is available with a second confirmation.

## Contribute

Fork the repo, run `swift test` with Xcode selected, and try your change with a disposable local server. The [contributor guide](CONTRIBUTING.md) covers development setup, testing, and pull requests. [MIT license](LICENSE).

[Product behavior](docs/product.md) · [Architecture](docs/architecture.md) · [Acceptance checks](docs/acceptance.md)
