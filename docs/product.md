# Porti Killer

A developer runs `pnpm run dev` in a project and discovers that port 3000 is occupied. Next.js tries 3001, then finds an existing dev server for the same directory. To decide what to do next, the developer needs to see which project owns port 3000 and which other ports would close if that process quit.

## Inspect

Porti Killer lives in the macOS menu bar. Hovering briefly over its icon shows a read-only list while the current app keeps keyboard focus. Moving off the icon and preview dismisses it. Clicking the icon opens the interactive panel directly or keeps an existing preview open. Escape or a click outside dismisses it.

List the signed-in user's listening TCP ports in numeric order, including servers bound to loopback, a specific interface, or all interfaces. Give the port number and project folder the most space. Show the process name and PID, with the full working directory available on inspection. Use the process name when macOS cannot supply a directory. One process can appear under several ports.

For example, seeing **3000 · garden-web** and **3001 · garden-api** lets the developer recognize the two projects even if both processes are named `node`. If the existing server is the one they want, they can dismiss the panel and keep working.

## Stop a server

Selecting **Stop** opens a confirmation with the project or process, PID, and all the TCP ports that process holds. Cancel returns to the list. Confirming requests a graceful stop. The row updates from a fresh scan, including when a supervisor starts a replacement process.

If the same process keeps listening, offer **Force Quit** with its own confirmation. Show which ports will be affected again. A stale selection, a changed owner, or an identity that macOS can no longer verify triggers a refresh and an inline explanation.

## Panel design

Use a compact native list with a stable reading order, system text sizes, and monospaced digits for ports and PIDs. Support light and dark appearance, keyboard navigation, VoiceOver labels for the icon and actions, and Reduce Motion. Reserve the destructive accent for the action the developer is about to confirm.

Show a row-shaped placeholder on first load, a short empty state when the scan succeeds with no listeners, and an inline error with a retry action when discovery fails. Refresh on open and while visible. Closing the panel suspends polling.

See the [architecture](architecture.md) for process discovery and the [acceptance checklist](acceptance.md) for expected behavior on a Mac.
