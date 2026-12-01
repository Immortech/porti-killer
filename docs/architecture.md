# Porti Killer architecture

The Swift package targets macOS 14 and later. Its executable owns the menu-bar interface. The PortiKit target owns listener discovery, process identity, and stop operations. Both use Apple frameworks and system tools.

## Menu-bar lifecycle

An AppKit controller owns the `NSStatusItem` and its hover tracking area. A nonactivating `NSPanel` hosts the hover preview so the foreground app keeps keyboard focus. Clicking the icon opens an anchored `NSPopover`. Both use the same SwiftUI content and panel model. The bundle's `LSUIElement` setting makes it a menu-bar utility. [Apple menu-bar item](https://developer.apple.com/documentation/appkit/nsstatusitem) · [Apple tracking areas](https://developer.apple.com/documentation/appkit/nstrackingarea) · [Apple popovers](https://developer.apple.com/documentation/appkit/nspopover) · [Apple agent app setting](https://developer.apple.com/documentation/bundleresources/information-property-list/lsuielement)

The model scans on opening and refreshes every two seconds while visible. PortiKit serializes scans and signal delivery on a background queue. Dismissing the panel cancels polling and any in-flight scan. The model discards late results from a previous opening, preserves the last successful list on a refresh error, and disables new actions until discovery succeeds.

## Listener discovery

1. Launch `/usr/sbin/lsof` directly with `-nP`, `-a`, `-u` followed by the current numeric UID, `-iTCP`, `-sTCP:LISTEN`, and `-Fpcuftn0`. This selects every visible TCP listener owned by the user, including loopback and wildcard bindings. Read its NUL-delimited fields and process/file record boundaries. Surface scan failures separately from a successful empty result. [lsof field output and filters](https://github.com/lsof-org/lsof/blob/master/docs/manpage.md)
2. Enrich each distinct PID with its owner and full-resolution process start time using `proc_pidinfo` and `PROC_PIDTBSDINFO`. Request its working directory using `PROC_PIDVNODEPATHINFO`. A readable directory gives the row a recognizable project label. If the directory is unavailable, show the process name and PID. If identity cannot be verified, keep its row read-only. [Apple process information structures](https://github.com/apple-oss-distributions/xnu/blob/main/bsd/sys/proc_info.h)
3. Group duplicate sockets by process identity and port, retaining their bind addresses. Keep distinct owners as separate rows even when they share a port. Sort ports numerically. Publish a complete snapshot to the UI so the selected process stays attached to its identity as rows move.

## Stopping a process

Selecting **Stop** refreshes the selected owner's listeners. The confirmation names the process, PID, available folder, and every TCP port it is currently listening on. After confirmation, verify the positive PID, current-user ownership, start time, and selected listener again. If identity or endpoint changed, cancel and refresh. If the affected port set changed, show the revised confirmation.

PortiKit obtains the target task's audit token and rechecks its BSD process identity before sending `SIGTERM` through `proc_signal_with_audittoken`. The kernel can reject a recycled PID even if reuse occurs after the final check. A missing token or rejected signal surfaces an error. After one second PortiKit rescans. If the same process still holds the listener, the UI offers **Force Quit**. It sends `SIGKILL` only after a separate confirmation and the same fresh checks. A replacement owner is reported from the observed result. [Apple libproc implementation](https://github.com/apple-oss-distributions/xnu/blob/main/libsyscall/wrappers/libproc/libproc.c) · [Apple kernel process operations](https://github.com/apple-oss-distributions/xnu/blob/main/bsd/kern/proc_info.c)

## Verification

Run `swift test` to exercise parser grouping, ownership, stale PID reuse, confirmation changes, and force-quit eligibility. Integration tests launch disposable servers and cover graceful shutdown, explicit force quit, and a replacement binding the same port. See the [acceptance checklist](acceptance.md) for evidence and remaining manual UI checks.

The host was checked on 1 December 2026. It runs macOS 26.4.1 on Apple silicon with Xcode 26.4.1, Swift 6.3.1, and system lsof 4.91. The active developer directory points to Command Line Tools. Select the installed full Xcode for an individual command as shown below. Check Apple's compatibility table when changing the supported toolchain. [Xcode system requirements](https://developer.apple.com/xcode/system-requirements)

```sh
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcodebuild -version
```
