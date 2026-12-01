# Working on Porti Killer

Start with the [README](README.md) for installation and the contributor entry point. The [product spec](docs/product.md) owns user-visible behavior, the [architecture](docs/architecture.md) owns technical decisions and sources, and the [acceptance checklist](docs/acceptance.md) records verification. Update the relevant document in the same change as the behavior it describes. Record planned work and observed results separately.

## Implementation

- Use SwiftUI for small declarative views and AppKit for menu-bar interaction. Keep presentation, listener discovery, and process actions in separate components. Keep system calls outside view bodies so tests can substitute fixtures.
- Consult official documentation and use relevant skills. Check native APIs and existing libraries before adding a dependency. When adding or upgrading a library or framework, verify the latest stable release and its compatibility with the supported macOS versions in the upstream docs. Record the selected version and any compatibility constraint.
- Use pnpm for any Node tooling introduced into this project.
- Exercise stop and force-quit flows with disposable test processes. Recheck process identity, ownership, and the selected listener before sending a signal.
- Verify changed behavior through its normal entry point. Include the checks run, their results, and any remaining gaps in the handoff. Suggest a commit message at the end of each Git task.

## Object storage

When a project needs object storage and has no chosen destination, use the imt-spaces skill to ask whether to use the shared DigitalOcean Space `imt-space` under its own project folder. Follow an explicit storage choice.
