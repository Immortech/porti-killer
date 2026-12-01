# Porti Killer

A developer runs `pnpm run dev` in a project and discovers that port 3000 is occupied. Next.js tries 3001, then finds an existing dev server for the same directory. To decide what to do next, the developer needs to see which project owns port 3000 and which other ports would close if that process quit.

## Inspect

Porti Killer lives in the macOS menu bar. Hovering briefly over its icon shows a read-only list while the current app keeps keyboard focus. Moving off the icon and preview dismisses it. Clicking the icon opens the interactive panel directly or keeps an existing preview open. Escape or a click outside dismisses it.

By default, list the signed-in user's listening TCP ports in numeric order, including servers bound to loopback, a specific interface, or all interfaces. Give the port number and project folder the most space. Show the process name and PID, with the full working directory available on inspection. Use the process name when macOS cannot supply a directory. One process can appear under several ports.

For example, seeing **3000 · garden-web** and **3001 · garden-api** lets the developer recognize the two projects even if both processes are named `node`. If the existing server is the one they want, they can dismiss the panel and keep working.

## Stop a server

Selecting **Stop** opens a confirmation with the project or process, PID, and all the TCP ports that process holds. Cancel returns to the list. Confirming requests a graceful stop. The row updates from a fresh scan, including when a supervisor starts a replacement process.

If the same process keeps listening, offer **Force Quit** with its own confirmation. Show which ports will be affected again. A stale selection, a changed owner, or an identity that macOS can no longer verify triggers a refresh and an inline explanation.

## Panel design

Use a compact native list with a stable reading order, system text sizes, and monospaced digits for ports and PIDs. Use a dark appearance in both system themes, with native Liquid Glass controls on macOS 26 and dark material on macOS 14–15. Honor Reduce Transparency, keyboard navigation, VoiceOver labels and Reduce Motion. Reserve the destructive accent for the action the developer is about to confirm.

Show a row-shaped placeholder on first load, a short empty state when the scan succeeds with no listeners, and an inline error with a retry action when discovery fails. Refresh on open and while visible. Closing the panel suspends polling.

See the [architecture](architecture.md) for process discovery and the [acceptance checklist](acceptance.md) for expected behavior on a Mac.

## Server workspace

The compact list shows CPU percentage and resident memory for each readable process. Expand a row for uptime, PID, listening addresses, directory, Git branch, linked worktree and the agent and terminal found in its process ancestry. Unknown values stay unassigned. The browser action uses the local listener address and defaults to HTTP, or HTTPS on 443 and 8443.

Search by port, PID, path, project, command, agent, terminal or branch with Command-F. Sort by port, project, CPU, memory or uptime. Group by agent, terminal or project. Linked worktrees and running Docker or Apple containers appear as expandable sections when detected. Container rows show the image and available published port mappings.

**Tidy up** reviews detached development servers once per process and lists every affected port. Uncheck any server to keep it. Candidates must match a recognized development command and have no attached terminal, supervisor, active stack or established TCP client. The sweep skips busy servers and infrastructure. Review and confirmation are separate. If eligibility or the port set changes, the sweep skips that item and continues. The result counts released listeners by process and reports the prior resident memory of processes confirmed to have exited.

## Keep awake

Choose 15, 30, 60, 120 or 240 minutes, or **While agents work**. Agent mode samples CPU activity in recognized agent process trees. A 90-second grace period covers short pauses between commands. Monitoring continues with the panel closed while that mode is selected. **Off**, timer expiry and quitting release the idle-sleep assertion.

**Keep awake with lid closed** is optional and available during a keep-awake session. macOS requests administrator approval to install a temporary system helper for that session. The helper changes the Mac’s system-wide sleep override only while the app is holding its sleep assertion. It restores an override it enabled and preserves an existing override. Leaving the mode, disabling the option, expiry or app exit ends the helper session. The keep-awake menu shows approval, waiting, active or failure status.
