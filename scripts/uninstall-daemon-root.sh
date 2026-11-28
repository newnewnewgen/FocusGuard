#!/bin/bash
# Remove the FocusGuard daemon and everything it wrote. MUST RUN AS ROOT.
# Called by FocusGuard.app behind one macOS password prompt, and by scripts/uninstall-daemon.sh.
# Leaves /Library/Application Support/FocusGuard/config.json (your lists and schedule) in place.
set -uo pipefail

LABEL=com.focusguard.daemon
loaded() { launchctl print "system/$LABEL" >/dev/null 2>&1; }

[ "$(id -u)" = 0 ] || { echo "uninstall-daemon-root.sh: must run as root" >&2; exit 1; }

# The daemon clears its /etc/hosts region when it receives SIGTERM. launchd gives it up to 20 s
# before killing it, so wait longer than that.
if loaded; then
    launchctl bootout "system/$LABEL" 2>/dev/null || true
    for _ in $(seq 120); do
        loaded || break
        sleep 0.25
    done
fi

rm -f "/Library/LaunchDaemons/$LABEL.plist" "/Library/PrivilegedHelperTools/$LABEL" /usr/local/libexec/focusguardd
# The daemon removes its Chrome URLBlocklist key on SIGTERM. If it was killed instead, the
# ownership record is still here and the key is ours to remove (never anyone else's). The
# record names the user whose domain holds the mirror; the console user is only the fallback
# for a record from before that field existed. A staleMirrorUID is a previous user whose
# mirror the daemon could not remove when the console user changed: removed here too.
record=/var/db/FocusGuard/chrome-policy.json
if [ -f "$record" ]; then
    # An empty list first: Chrome reloads on a written value and ignores a removed key.
    defaults write /Library/Preferences/com.google.Chrome URLBlocklist -array 2>/dev/null || true
    defaults delete /Library/Preferences/com.google.Chrome URLBlocklist 2>/dev/null || true
    target_uid=$(/usr/bin/python3 -c 'import json,sys
r=json.load(open(sys.argv[1]))
u=r.get("uid")
print(int(u) if isinstance(u,int) and u>0 else "")' "$record" 2>/dev/null || true)
    stale_uid=$(/usr/bin/python3 -c 'import json,sys
r=json.load(open(sys.argv[1]))
u=r.get("staleMirrorUID")
print(int(u) if isinstance(u,int) and u>0 else "")' "$record" 2>/dev/null || true)
    if [ -z "${target_uid:-}" ]; then
        console_user=$(stat -f %Su /dev/console 2>/dev/null || true)
        if [ -n "$console_user" ] && [ "$console_user" != root ]; then
            target_uid=$(id -u "$console_user" 2>/dev/null || true)
        fi
    fi
    # The trigger file Chrome watches (/Library/Managed Preferences/<user>/…): only when it is
    # ours, i.e. a plist whose single key is FocusGuardReloadTrigger (or URLBlocklist, from
    # 0.7.2–0.7.3). Anything else is an MDM's.
    for login in $(/usr/bin/python3 -c 'import json,sys
r=json.load(open(sys.argv[1])); n=r.get("name")
print(n if isinstance(n,str) and n else "")' "$record" 2>/dev/null) $(stat -f %Su /dev/console 2>/dev/null); do
        f="/Library/Managed Preferences/$login/com.google.Chrome.plist"
        [ -f "$f" ] || continue
        if /usr/bin/python3 -c 'import plistlib,sys
d=plistlib.load(open(sys.argv[1],"rb")); sys.exit(0 if set(d) in ({"FocusGuardReloadTrigger"},{"URLBlocklist"}) else 1)' "$f" 2>/dev/null; then
            rm -f "$f"
        fi
    done
    for uid in ${target_uid:-} ${stale_uid:-}; do
        [ "$uid" != 0 ] && [ "$uid" != "${done_uid:-}" ] || continue
        launchctl asuser "$uid" sudo -n -H -u "#$uid" defaults write com.google.Chrome URLBlocklist -array 2>/dev/null || true
        launchctl asuser "$uid" sudo -n -H -u "#$uid" defaults delete com.google.Chrome URLBlocklist 2>/dev/null || true
        done_uid=$uid
    done
fi
rm -rf /var/db/FocusGuard "/Library/Application Support/FocusGuard/state"

# Belt and braces: if the daemon was killed rather than stopped, its region is still in
# /etc/hosts. Only a complete START…END block is removed; nothing else is touched.
if grep -q "^# FOCUSGUARD START" /etc/hosts && grep -q "^# FOCUSGUARD END" /etc/hosts; then
    sed -i '' '/^# FOCUSGUARD START/,/^# FOCUSGUARD END/d' /etc/hosts
    dscacheutil -flushcache
    killall -HUP mDNSResponder 2>/dev/null || true
elif grep -q "^# FOCUSGUARD START" /etc/hosts; then
    echo "uninstall-daemon-root.sh: /etc/hosts has a FOCUSGUARD START line with no END; remove the FocusGuard lines by hand" >&2
fi
echo "uninstalled"
