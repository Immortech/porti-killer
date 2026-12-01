# App acceptance checklist

The 0.1.0 verification covers real local servers and the macOS menu bar. The checklist below tracks the remaining interaction and regression scenarios.

## Fixtures and evidence

Create two temporary project folders named `garden-web` and `second-project`. Start disposable TCP servers bound to loopback under the test user. Use ports 3000 and 3001 when free, or choose an unused adjacent pair. Record each fixture’s folder, PID and ports at startup. Reserve all stop and force-quit tests for these fixtures.

The automated fixtures choose ephemeral ports and return their own PID in an HTTP response. Each child has a dedicated shutdown pipe and a 30-second lifetime limit. Use a test double for process identities, inaccessible directories and scan failures that are difficult to reproduce reliably on a Mac.

## Pending interaction and regression checks

- [ ] **Identify the project.** Start one server per folder on adjacent ports. Hover over the icon while typing in another app. The preview shows both ports in numeric order with the matching folder names, and typing continues in the original app. Click to pin the panel and inspect each PID and working directory. Compare both rows with the fixture records.
- [ ] **Operate the panel.** Move the pointer off a hover preview and verify it dismisses. Click the icon, move the pointer away and verify the panel stays open. Use the keyboard to reach a row action and cancel its confirmation. Verify Escape and an outside click each dismiss the pinned panel. Both servers should still accept connections.
- [ ] **Stop one process with multiple ports.** Give one fixture two listening ports. The stop confirmation should identify its PID and both ports. Cancel once and check both sockets, then confirm. Record that both listeners disappear after the graceful stop and the adjacent project's server remains reachable.
- [ ] **Handle a changed owner.** Open a stop confirmation for server A. Let A exit and bind server B to the same port before confirming. The panel should refresh to B and B should still answer a connection. Repeat with a test double that reuses the PID with a different start time, and assert the signal sender receives zero calls for that stale selection.
- [ ] **Force quit a persistent listener.** Use a fixture that records and ignores a graceful stop. Confirm a stop, observe its receipt and verify the socket remains open. Force Quit should become available. Cancel the separate confirmation and reconnect, then confirm Force Quit and verify the listener closes. Repeat the changed-owner case during force-quit confirmation and verify the replacement survives.
- [ ] **Handle partial visibility.** Simulate a current-user listener whose directory is unavailable and a listener owned by a different user. The first should remain identifiable by port, process and PID. The second should be absent. Simulate an owner change before stopping and verify no signal is sent.
- [ ] **Distinguish loading, empty and error states.** Inject a delayed scan, a successful scan with zero listeners and a failed scan. Check the state shown in each case. Restore a successful scan and verify the correct rows and actions return.

## Live service verification

On 2026-12-01 the initial 0.1.0 working tree passed all three cases in `swift test --filter LiveListenerTests` on macOS 26.4.1 with Xcode 26.4.1. The tests use the production service and real child processes. [Live listener tests](../Tests/PortiKitTests/LiveListenerTests.swift)

- [x] **Graceful stop.** Two ports matched one fixture PID and project directory. The stop plan included both. Both listeners disappeared after stopping that process. The second project's listener remained in the scan and returned its PID over HTTP.
- [x] **Force quit.** A fixture recorded its receipt of SIGTERM and still answered HTTP. The service reported that it was still listening. The explicit force action then released the listener.
- [x] **Port reuse.** A replacement fixture acquired the first server's port before the old stop plan was submitted. The service rejected that plan, reported the new owner and the replacement answered HTTP.

A separate check on the same Mac launched two `node` servers from different project folders on adjacent ports. A sibling process using PortiKit identified both projects, stopped `garden-web`, and verified `garden-api` still accepted a new connection. This exercises the same ownership relationship as a menu-bar app managing a server launched from a terminal.

## Menu-bar verification

On 2026-12-01 the native menu-bar item on macOS 26.4.1 passed the following checks using a disposable listener and a separate test window.

- Hover opened the preview while the foreground app kept focus. Moving the pointer away dismissed the preview.
- Clicking opened the interactive panel. It stayed open as the pointer moved away. The macOS accessibility action on the menu-bar item also opened the panel.
- Stop opened a confirmation for the disposable listener. Cancel returned to the list. Escape dismissed the panel, and a click on the separate test window dismissed a reopened panel.
- With the panel pinned, a new disposable server appeared with its project name. Its row disappeared after the fixture exited. Both changes appeared automatically.
- Monitoring the app’s own `lsof` children detected two scans during 4.4 seconds with the panel open. An equal interval after dismissal detected zero scans.

## Contributor installation

An anonymous clone of the public repository built and installed 0.1.0 into a temporary Applications directory on the same Mac. The installed bundle passed `codesign --verify --strict` and rendered the README panel at 840 × 586 pixels.

When a pending check passes, record the revision, date, macOS version and observed result. Identify simulations and manual observations explicitly.

## Dark workspace and keep-awake verification

Checked on 2 December 2026 on macOS 26.4.1, Apple silicon, using Xcode 26.4.1 and Swift 6.3.1.

- The full Swift suite ran 16 tests with zero failures. The existing live tests exercised graceful stop, explicit force quit and port reuse. New tests covered resource readings, launcher ancestry, linked and detached Git HEADs, Docker and Apple container formats, and protection of a detached HTTP server that acquired a client after cleanup review.
- The packaged menu-bar app passed strict code-signature verification. Through its real menu item, searching for the three disposable garden servers showed their ports, branches, CPU and resident memory. Expanding a row exposed the loopback address, uptime and browser link. Opening and cancelling Stop showed the affected ports. The README image captures the native panel using these measured fixture processes.
- The cleanup review correctly showed an empty state with the attached fixtures. A separate disposable detached HTTP server became the only selected candidate. Confirming in the panel stopped it and reported its previous 22.4 MB RSS.
- Selecting a 15-minute timer in the menu produced a process-owned PreventUserIdleSystemSleep assertion in pmset. Returning to Off released it. In agent mode, a disposable busy worker named codex was detected, the panel showed one working agent, and Off released the assertion.
- The administrator prompt script compiled. The same shell program embedded in the launchd job ran in an isolated test directory with a simulated power setting. It enabled the override only during an active assertion, restored it on idle or app lease loss, preserved a pre-existing override through timer expiry, and recovered a journal after a simulated reboot. The plist test checked the fixed executable, session identities and restart policy.
- Hallmark’s renderer accepts web sources. The visual check for this SwiftUI app used the native capture and AppKit accessibility tree.

### Remaining device checks

- Approve the temporary launchd job on a MacBook, test a physical lid close and reopen, and verify power policy restoration after ending the session. The administrator helper was not installed on the development Mac.
- Exercise container sections with a running Docker daemon and Apple container runtime. Parser tests covered both formats. Docker was stopped and the Apple CLI was unavailable on the test Mac.
- Check the native material fallback on macOS 14–15 and exercise VoiceOver and Reduce Transparency on-device.
