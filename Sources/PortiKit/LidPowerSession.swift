import Darwin
import Foundation

/// The authorized job runs only system executables and fixed code captured in its root-owned plist.
/// launchd can restart it after a crash or reboot to restore an interrupted power-setting change.
public enum LidPowerSession {
    public static let label = "org.immortech.PortiKiller.LidSession"
    public static let statePath = "/private/var/db/" + label
    static let plistPath = "/Library/LaunchDaemons/" + label + ".plist"

    public static func bootSession() throws -> UUID {
        var bytes = [CChar](repeating: 0, count: 64)
        var size = bytes.count
        guard sysctlbyname("kern.bootsessionuuid", &bytes, &size, nil, 0) == 0,
              let uuid = UUID(uuidString: String(decoding: bytes.prefix(while: { $0 != 0 }).map(UInt8.init(bitPattern:)), as: UTF8.self))
        else { throw CocoaError(.fileReadUnknown) }
        return uuid
    }

    public static func installation(app: Int32, lease: Int32, owner: uid_t, boot: UUID, id: UUID, deadline: Date?) throws -> String {
        let arguments = ["/bin/sh", "-c", watcher, label, String(app), String(lease), String(owner),
                         boot.uuidString, id.uuidString, String(Int(deadline?.timeIntervalSince1970 ?? 0))]
        let plist: [String: Any] = [
            "Label": label, "ProgramArguments": arguments, "RunAtLoad": true,
            "KeepAlive": ["SuccessfulExit": false], "ThrottleInterval": 3
        ]
        let data = try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
        // The only interpolated payload is base64, without line breaks or shell metacharacters.
        return """
        set -eu
        umask 022
        file=\(plistPath)
        tmp=$(/usr/bin/mktemp /Library/LaunchDaemons/.porti-lid.XXXXXXXX)
        trap '/bin/rm -f "$tmp"' EXIT
        printf '%s' '\(data.base64EncodedString())' | /usr/bin/base64 -D > "$tmp"
        /usr/bin/plutil -lint "$tmp" >/dev/null
        /bin/chmod 644 "$tmp"
        /bin/ln "$tmp" "$file" || { echo 'Another lid session is active or recovering.' >&2; exit 1; }
        /bin/launchctl bootout system/\(label) >/dev/null 2>&1 || true
        /usr/bin/install -d -m 755 -o root -g wheel \(statePath)
        if ! /bin/launchctl bootstrap system "$file"; then /bin/rm -f "$file"; exit 1; fi
        """
    }

    static let watcher = #"""
    set -eu
    export LC_ALL=C
    app=$1 lease=$2 owner=$3 boot=$4 session=$5 deadline=$6
    state=/private/var/db/org.immortech.PortiKiller.LidSession
    plist=/Library/LaunchDaemons/org.immortech.PortiKiller.LidSession.plist
    restore() {
        if [ -e "$state/owned" ]; then
            /usr/bin/pmset -a disablesleep 0
            /bin/rm -f "$state/owned"
        fi
    }
    report() {
        if [ "$(/bin/cat "$state/status" 2>/dev/null || true)" != "$session $1" ]; then
            printf '%s %s\n' "$session" "$1" > "$state/status.next"
            /bin/mv -f "$state/status.next" "$state/status"
        fi
    }
    live() {
        [ "$(/usr/sbin/sysctl -n kern.bootsessionuuid)" = "$boot" ] || return 1
        [ "$deadline" = 0 ] || [ "$(/bin/date +%s)" -lt "$deadline" ] || return 1
        /bin/ps -p "$lease" -o ppid=,uid=,comm= |
            /usr/bin/awk -v p="$app" -v u="$owner" '$1==p && $2==u && $3=="/bin/cat" {seen=1} END {exit !seen}'
    }
    trap 'restore; exit 1' HUP INT TERM
    while live; do
        assertions=$(/usr/bin/pmset -g assertions)
        if printf '%s\n' "$assertions" | /usr/bin/awk -v p="$app" '
            $1=="pid" && index($2,p "(")==1 && /PreventUserIdleSystemSleep named: "Porti Killer keep awake"/ {seen=1}
            END {exit !seen}'; then
            settings=$(/usr/bin/pmset -g)
            printf '%s\n' "$settings" | /usr/bin/grep -q 'System-wide power settings:'
            if ! printf '%s\n' "$settings" | /usr/bin/grep -Eq '^[[:space:]]*SleepDisabled[[:space:]]+1'; then
                # Journal ownership before mutation, so a restarted job can always restore it.
                : > "$state/owned"
                /usr/bin/pmset -a disablesleep 1
            fi
            report awake
        else
            restore
            report waiting
        fi
        /bin/sleep 2
    done
    restore
    /bin/rm -f "$state/status" "$state/status.next"
    if [ -d "$state" ]; then /bin/rmdir "$state"; fi
    /bin/rm -f "$plist"
    """#
}
