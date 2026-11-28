# Independent QA of FocusGuard.app (Plan 2)

**Date:** 2026-11-06 · **Commit reviewed:** `6f44d01` · **Machine:** 14" MacBook Pro, macOS 15.6.1

Three independent reviews (unlock logic; app, installer and battery; the intermittent test)
plus direct inspection of the installed, running system. Reviewers worked from the code, built
and probed in scratch copies, and did not touch the repo or the installed app.

## Verdict

The enforcement engine is sound and the app does what its UI says in normal use. It is **not**
"fully debugged": the app is undiscoverable on this Mac, the unlock modes promise more than they
deliver, the running daemon is stale, and nothing has ever been tested across a reboot. The app
target (1,574 lines) has no unit tests.

## Findings

### Critical

| # | Finding | Evidence |
|---|---------|----------|
| C1 | **The app cannot be found.** The menu-bar icon sits at x=647 on a 1512-pt display, inside the notch; macOS hides it. `LSUIElement` means no Dock icon either. The user could not open the app for five days and configured nothing. Workarounds exist (`open focusguard://settings`, relaunch via Spotlight) but are not surfaced anywhere. | Measured with `CGWindowListCopyWindowInfo`: status item `onscreen=false`; 8 items hidden. |
| C2 | **Setting the clock or time zone forward defeats Friction and Impossible.** The app's lock gate reads raw `Date()` (`AppModel.swift:74,110,112`) and refreshes on clock change, so controls unlock at once; the daemon then enforces whatever weakened config is saved. `ClockGuard` protects only the daemon's schedule evaluation. README "Clock changes don't help" is false for the product as a whole. | Reproduced by probe test. |
| C3 | **`config.json` is writable without `sudo`, and nothing resists a hand edit.** The daemon re-reads it every tick with no mode check. Deleting the file loads as empty; one app save then ends the daemon's fail-closed fallback. A corrupt file leaves Uninstall ungated. README and spec say "an admin with sudo", which understates it. | Reproduced at the logic level. |

### Important

| # | Finding | Evidence |
|---|---------|----------|
| I1 | **Updating the app never restarts the daemon.** The running `focusguardd` (started Oct 31 15:38) predates the installed binary (Nov 1 02:52). README says updates keep working. | Verified live. |
| I2 | **Never tested across a reboot.** Last boot was Sep 17, before any install. Every rebuild changes the ad-hoc signature; whether launchd starts the daemon and agent after a reboot, or demands re-approval, is unknown. The app reports `agent=enabled` but `launchctl print gui/501` shows no such job. | Verified live (boot time); reboot behaviour unknown. |
| I3 | **Quit and Uninstall ignore upcoming windows.** They gate on windows active this minute only; in the minute before an Impossible window starts, uninstall is ungated. Cmd-Q likely skips the gate entirely (no `applicationShouldTerminate`). | Reproduced (Quit/Uninstall); Cmd-Q by reading. |
| I4 | **Paste guard is bypassable.** It rejects only growth of more than one character: type junk, select all, paste. | Predicate reproduced; UI not exercised. |
| I5 | **Unreadable config → data loss.** A nil read is treated as "missing" and becomes an empty config; the next edit overwrites the real file. | Probe confirmed. |
| I6 | **After Quit there is no button to re-enable the login item** short of a gated Uninstall then Install. Plan Step 7 expected one; the recorded result did not cover it. | By reading. |
| I7 | **`ConfigStore.lastWritten` never invalidated**: app saves A, external edit to B, external restore to A is swallowed; the next app edit silently reverts to B. | By reading; event semantics probed. |

### Minor

- Blocking Finder or System Settings is offered in the picker; Finder would be relaunched and killed in a loop (also the one real battery risk).
- No warning anywhere that blocked apps are force-quit and unsaved work is lost.
- Site blocking lags the app's status by up to 32 s (the app never nudges the daemon).
- "Move to Applications" removes the destination before copying; a failed copy leaves no app.
- DST fall-back: a window ending in the repeated hour shows stale status for up to an hour.
- A gapless 24/7 Impossible schedule can be dismantled 26 h ahead (24 h look-ahead horizon).
- README: `uninstall-daemon.sh` does not clear the hosts region as claimed; `focusguardd check` is not on PATH; `bootout` recovery is temporary for an SMAppService daemon.

### Fixed in this pass

- **Intermittent test.** `LockTests.testWeakensAndLockStateAreFastOnLargeAllDayConfig` timed one
  call with wall-clock `Date()` against a 50 ms budget (the call costs ~18 ms of CPU). Under load
  it failed 16–86 % of runs; idle ~0.3 %. Now measures thread CPU time, best of 5. After the fix:
  0 failures in 800 runs including under 16 and 32 busy loops. Test bug, not a product bug.

## What holds up

- `weakens(from:at:)` is correct for all 19 edit kinds probed, including midnight-crossing
  windows, splits, re-ID tricks and last-minute edits; strictest mode per item wins.
- Every in-app config edit goes through the gate; `commit` is the only writer.
- **Battery:** nothing periodic in the app. One wall-deadline timer per boundary, event-driven
  observers, no polling, no `Timer.publish`/`TimelineView`/`Task.sleep`. Measured over 5+ days:
  app 44 s CPU (0.01 %), daemon 94 s (0.02 %), 3 log lines in 24 h.
- Atomic config save keeps mode `0664`; the file watch survives rename-over and does not leak.
- Bundle layout, plists, signing order and exec bits are correct; the scratch build verified
  with `codesign --verify --deep --strict`.
- Recorded live acceptance (plan Task 15, Oct 31): 7 steps passed; two real bugs found and fixed
  there (notch, polite-quit ignored at launch). Kill latency 200–300 ms.

## Untested

- **Reboot** — daemon and agent start at boot/login; clock anchor across boots; mid-window reboot.
- **Sleep/wake across a window boundary** on real hardware.
- **App update path** — re-approval, stale daemon, signature change.
- **Uninstall from the app**, and what it leaves behind.
- **Firefox**, and Chrome with a custom DoH provider. Chrome's own DNS cache keeps a blocked page
  working until restart (observed).
- **VPN / iCloud Private Relay** (known gap, never measured).
- **All app-target logic by unit test**: `AppModel.apply`/`gate`, `ConfigStore`, `AppKiller`,
  `Installer` status mapping, the paste guard.
- **Real use.** The only window ever configured is a disabled leftover from testing.

## Recommended order

1. C1 — detect an off-screen status item and show a Dock icon; say how to open it in the README.
2. I1 + I2 — restart the daemon on app update; then reboot once and record what happens.
3. C2 + I3 + I4 — take lock decisions from the daemon's guarded clock (or have the daemon refuse
   weakening itself), gate Quit/Uninstall/Cmd-Q with the same look-ahead, harden the paste guard.
4. C3 — decide what the modes are for. Either state plainly "friction inside the app only", or
   move enforcement of weakening into the root daemon with a root-owned config.
5. I5–I7, then unit tests for `ConfigStore`, `AppModel`, `AppKiller`, `Installer`.
6. README corrections.

---

# Fix pass (same day, branch `qa-fixes`)

Everything below was done after the report above. Findings keep their numbers.

## What changed

| Finding | Outcome |
|---------|---------|
| C1 app cannot be found | **Fixed, verified live.** `DockFallback` detects the off-screen status item and shows a Dock icon; Settings opens reliably from the menu, Dock, Spotlight and URL (it used not to come to the front, reported by the user during the pass). |
| C2 clock defeats the lock | **Fixed.** The daemon judges; the app reads the daemon's clock offset and time zone. |
| C3 `config.json` hand edits | **Fixed for Impossible** (daemon-enforced, see below). Friction stays app-only, and the README now says so. |
| I1 stale daemon after update | **Fixed.** The app compares the installed binary with its own and offers Update (one password). |
| I2 reboot | **Still untested.** The install is now a plain root LaunchDaemon, the best-trodden path there is, but nobody has rebooted. |
| I3 Quit/Uninstall look-ahead | **Fixed.** Quit just quits (the app is not the enforcer). Uninstall is judged as "block nothing", with the full week of look-ahead. |
| I4 paste guard | **Fixed.** Single-keystroke rule, with tests. |
| I5 unreadable config → data loss | **Fixed**, with a test; the app can restore the file from the daemon's copy. |
| I6 no way to re-enable login item | **Fixed.** A toggle. |
| I7 `lastWritten` never invalidated | **Fixed**, with a test. |
| Minor: Finder in the picker, no force-quit warning, README errors | **Fixed.** |

## Found during the fix pass

1. **The daemon ran as root out of a user-writable folder.** Demonstrated by accident: replacing
   `focusguardd` inside `/Applications/FocusGuard.app` with `ditto`, no password, had launchd
   running the new file as root 52 s later. Any process running as the user could become root.
   The install is now root-owned files behind one password prompt (spec §11.2).
2. **The self-relaunching login agent was not loaded.** `SMAppService` said enabled; launchd had
   no such job; killing the app did not bring it back. Replaced with a plain login item.
3. **Re-registering the daemon raced its own unregister** and left no daemon running until the
   app repaired it. (Moot now; the mechanism is gone.)

## Second independent review: four bypasses of the new daemon lock

Run against the first version of the daemon-enforced lock, before anything was installed.

| | Bypass (no password) | Fix |
|---|---|---|
| B1 | The Impossible window twice in the file with one id: a copy with no lists, a disabled copy with them. | Windows judged by position; duplicate ids do not decode. |
| B2 | Delete `config.json` during window A; a following Impossible window B was never enforced. | A missing or invalid file is a proposal to block nothing, refused by any Impossible window. |
| B3 | A 1 MB config made each judgement take minutes on the daemon's only thread; apps stopped being killed. | `Config.Limits`; one judgement per proposal per minute. |
| B4 | A lock longer than 24 h could be cut to 24 h. | Look-ahead is one week, the schedule's period. |
| TZ | Daemon kept its start-up time zone; app and daemon disagreed after travel; zone change plus reboot shifted the schedule. | Daemon follows the system zone except during an Impossible window, persists it, publishes it. |

Each has a regression test in `LockBypassTests` / `ReconcilerZoneTests`.

## Verified on the machine during the pass

- Dock icon appears when the status item is hidden (`lsappinfo`: ApplicationType Foreground).
- `open focusguard://settings` leaves the window on screen and FocusGuard frontmost.
- macOS started a rebuilt ad-hoc daemon without re-approval (register, and a self-restart).
- 160 tests; 40 consecutive runs without a failure, 15 of them under CPU load.

## Still open

- **Reboot** has not been tried.
- Sleep/wake across a boundary, Firefox, uninstall: untested on hardware.
- Check by hand on macOS 15: whether System Settings → Login Items → "Allow in the Background"
  can switch a root LaunchDaemon off without a password, and whether Safe Mode loads it.
- `AppModel`, `AppKiller` and the Installer's row mapping have no unit tests.
- The install and update scripts are read from the app bundle, which the user owns. A program
  running as the user could alter them and wait for the next password prompt. Signing would
  close that; without a developer account it is narrowed, not closed.

## Live acceptance of the daemon lock (2026-11-06 14:27–14:45, this Mac)

Install, after clicking Reinstall… and one password prompt:

- `/Library/PrivilegedHelperTools/com.focusguard.daemon` root:wheel 0755, byte-identical to the
  bundled daemon; `/Library/LaunchDaemons/com.focusguard.daemon.plist` root:wheel 0644.
- `launchctl print`: `path = /Library/LaunchDaemons/…`, `type = LaunchDaemon`, running as root.
  The SMAppService registration is gone.
- `/var/db/FocusGuard` root:wheel 0755 with `last-good.json`, `clock-state.json` (0600),
  `status.json`, `time-zone`. Not writable by the user.

`scripts/verify-impossible.sh` (no password; a real Impossible window 14:38–14:44 blocking
example.com and Chess), 29 checks, **ALL OK**:

| Attack, as the logged-in user | Result |
|---|---|
| Disable the window in `config.json` | still blocked; daemon `source=held` |
| Delete `config.json` | still blocked; `source=lastGood` |
| Twin windows sharing one id | still blocked; file rejected (`duplicateID`) |
| A valid config that blocks nothing | still blocked; `source=held` |
| Garbage in `config.json` | still blocked |
| Write, create in, or rename the state dir; replace the daemon binary; `launchctl bootout`; `kill`; edit `/etc/hosts` | all refused by the OS |
| Chess opened twice during the window | killed both times |
| Leave a "disable it" proposal in the file | released at 14:44:01 by itself, proposal taken up, site reachable again |

The daemon logged 16 lines for the whole run: each refusal once, not once per tick.

Not exercised live (need admin authentication to attempt): changing the clock or the time zone
during the window. Both are covered by unit tests (`ClockGuardTests`, `ReconcilerZoneTests`).

## Live acceptance of keyword blocking (2026-11-07 16:16–21:20, this Mac, daemon 0.5.0)

Daemon updated by `scripts/install-daemon.sh` (one password prompt). `status.json`:
`version 0.5.0`, `dnsWatch: watching en0, utun0 … utun5` — the libpcap watcher's first real run.
`learned.json` already held `play.pokemonshowdown.com` (16:15) and `mangadex.org` (16:17),
caught by the user's own `manga` / `pokemonshowdown` rules from ordinary browsing, before any
script ran.

`scripts/verify-keywords.sh` took three attempts; the first two failed for script reasons that
had been missed by two reviews, both fixed in 26310a8:

1. **Precondition wrong.** The script required `source=live` and replaced the whole config; the
   daemon refused the first write (`it would unblock something an Impossible window protects`)
   because the user's own Impossible window was active, and `live` only means the *current*
   config is accepted. Every later "pass" was vacuous. Now `focusguardd check` prints a `lock:`
   line and the script requires `lock: none`.
2. **Lookup before adoption.** The daemon reads `config.json` at its tick (30 s idle); the
   script ran `dig` 5 s after writing the rule, so the question was matched against the previous
   config and nothing was learned. Every write now carries a step-named sentinel domain and the
   script waits for its `/etc/hosts` line before acting.
3. `curl` right after the hosts rewrite still connected once: it raced the `killall -HUP
   mDNSResponder` flush. The check now allows 10 s.

Run at 21:12 (capture path): daemon log `hosts region updated` 21:12:51.180 (adopted) →
`learned example.org` 21:12:51.532 (350 ms after `dig`) → `hosts region updated: 2 domain(s)`
21:12:51.571. Run at 21:16, 13 checks, **ALL OK**: adopted within a tick; learned and in
`/etc/hosts` within 5 s; stops resolving within 10 s; `learned.json` lists it; allow-list entry
released it in the same tick and it was not re-learned; Impossible window re-blocked it; removing
the rule → `source=held`, still blocked; user's config restored and taken up when the test window
ended.

Battery: daemon CPU **4.4 s over 4 h 57 m** with captures open on seven interfaces (≈0.025 %),
against 72 s over 8 h 12 m for the 0.4.0 daemon earlier the same day.

Still untested: `utun` capture actually carrying DNS (a VPN with its own resolver); a resolver on
127.0.0.1 (documented as a gap); reboot.


## Live acceptance of Chrome pages (pending — daemon 0.6.1)

**2026-11-12, found in use before the script ran:** Newgen added the two Add-extension patterns
to his own list under an active Basic window. Daemon side correct end to end — `status.json`
`applied (2 patterns)` 13 s after the edit, both preference domains held the key, the record
named uid 501 — and `chrome://policy` listed `URLBlocklist`, yet a fresh tab to
`chrome://extensions` loaded. Cause: 0.6.0 wrote `chrome://extensions/*` and
`chrome-extension://<id>/*`, and Chrome's filter (`components/url_matcher/url_util.cc`,
`FilterToComponents`) takes the path as a literal prefix with no wildcard, so `/*` matched
nothing; the 2026-11-11 probe passed only because it used the exact options-page URL. 0.6.1
strips a trailing `/*` in `ChromeURLPattern.normalize` (the enforcement set already normalizes,
so the stored 0.6.0 config is fixed without editing it) and Add extension… writes host-only
patterns. **Confirmed 2026-11-12 ~08:50:** after the Setup sheet's Update… installed the 0.6.1
daemon (`status.json` `version 0.6.1`, `applied (2 patterns)`, pid 42018), both domains read
`chrome-extension://fjcldmjmjhkklehbacihaiopjklihlgg` and `chrome://extensions` with no path,
and Newgen reported a fresh tab to `chrome://extensions` blocked. The stored config still holds
the `/*` form; the strip happened at enforcement, as designed. The scripted run below (window
end, re-assert, Impossible hold) is still owed, in the 20:00–22:00 gap.

To be filled in after the user updates the daemon from the Status tab and runs
`scripts/verify-chrome.sh` with Chrome open. Record here: `status.json` `chrome` values seen;
whether `chrome://extensions` and the News Feed Eradicator options page were blocked and how
long after adoption; the user copy re-asserted after `defaults delete com.google.Chrome
URLBlocklist` and how long it took; key removal from both domains on window end (and that
Chrome noticed — the probe showed it ignores removal from the system copy alone, which is why
the user copy exists); the held removal under Impossible; daemon CPU over the run (one open +
`fstat` of the user's plist per tick while patterns are active, nothing else periodic, so it
should barely move). Probe verdict, already recorded in the spec: write both domains (variant
B). Still untested until then: Chrome absent (`Chrome not found` suffix); the "already set by
someone else" path; a restart mid-window (record-based ownership); nobody logged in (status
`applied (N patterns)` with no mirror); a `defaults import` failure surfacing as
`error: defaults import (user domain) exited 1: …` and the 30 s spawn backoff; uninstall with a
key held.

## UI polish — visual checks (approved 2026-11-11, build 00b3e90)

Nothing in the 2026-11-11 UI polish batch is testable beyond `ListOrderTests` and
`SetupNeedTests`; the rest was checked by eye in the running app (0.6.0, built from `ui-polish`
at 00b3e90 with `chrome-pages` merged in, `ditto`'d to /Applications). Newgen walked the list
below and approved it ("Looks good"). One thing exercised for real in passing: the Setup sheet
opened at launch over the 0.5.0 daemon with "Background daemon needs updating"; its **Update…**
installed 0.6.0 (`status.json` then read `version 0.6.0`, `chrome off`, `source live`, DNS
watch on en0 + utun0–5), so the setup path replaces the old Status-tab button end to end.
Not exercised by eye: the no-lists disabled ghost row, the stopped-daemon orange row, and the
Impossible-window variants (no Impossible window was active). The checklist that was walked:

- **Lists:** drag a list above another in the Block Lists sidebar; the "Default" caption moves
  with the first row; the move is never challenged, even during an active Impossible window;
  a new window from the Schedule tab has only the first list ticked.
- **Ghost row:** faint under the last window, full on hover (0.15 s fade), click adds a window;
  with no windows it is fully visible with the "Add a window: …" caption; with no lists it is
  disabled with "Create a block list first: …"; no "Add window" button or footer text remains.
- **Explainer:** `info.circle` beside the unlock segments opens a popover preselected to the
  window's mode; Friction shows the drawn captcha with a dead field and dead buttons; Impossible
  shows "reddit.com" with a disabled minus whose tooltip says "Locked until 20:00" and a window
  row with the lock badge; both follow light/dark appearance; the button still works under an
  active Impossible window.
- **Setup sheet:** appears over the window at launch when the daemon is not installed, needs
  updating or is not running, and again on activating the app; Done is disabled until the
  daemon row is green; the sheet closes itself ~1.5 s after the last shown step turns green;
  opened from Status → "Setup…" in a healthy state it stays open; the login and Dock toggles
  work from it; the keyword row shows only when a list in an enabled window has keyword rules.
- **Status:** when healthy, only notices (if any), "Now" and the "Setup…" link; stopping the
  daemon (`sudo launchctl bootout system/com.focusguard.daemon`, then undo with the sheet's
  Reinstall…) puts one orange row at the top with a Setup… button; no "Uninstall protection…".
- **Block Lists:** no "Blocked so far" caption under keyword rules.


## App-wide unlock mode (0.7.0, pending live check)

2026-11-19: the per-window `unlockMode` became one `Config.unlockMode`, set on the Security tab
(Status renamed). Lock logic keys on the same per-item protection as before, at the config mode;
lowering the mode while a window is active is a weakening at the old mode. Needs the 0.7.0
daemon. To check live, in a gap of the schedule: `scripts/verify-impossible.sh` (writes a
top-level `"unlockMode":"impossible"` now), then the migration by eye — the user's own
`config.json` carried `"unlockMode":"impossible"` on its one enabled window before the update,
so the Security tab should show Impossible after it and `focusguardd check` should print
`lock: impossible until …` during the window.


## Chrome policy at window end: empty list, not delete (0.7.1)

2026-11-21 21:35, in the 20:00–22:00 gap with the 0.7.0 daemon: `status.json` `chrome off`,
`URLBlocklist` absent from both preference files, record gone — the daemon had cleared everything
at 20:00 — yet a new tab to `chrome://extensions` still showed "Your organization doesn't allow
you to view this site" 95 minutes later. Chrome ignores a removed key (the 2026-11-11 probe
showed this for the system domain; this run shows it for the user domain too). Writing an
empty `URLBlocklist` array to the user domain (`defaults write com.google.Chrome URLBlocklist
-array`, no password) unblocked the page within seconds, confirmed by Newgen. 0.7.1 therefore
never deletes the key: `clear` writes an empty list to both domains; an empty list reads as
absent for the foreign-key rule and for the user-copy check, and the user copy counts as present
only when it holds the recorded patterns, so emptying or editing it is re-asserted like deleting
it. `scripts/verify-chrome.sh` treats absent-or-empty as cleared. Needs the 0.7.1 daemon; the
window-end step of the scripted run is still owed.

## Onboarding tour (0.8.0 app, daemon unchanged at 0.7.1)

2026-11-27: `OnboardingTour` sheet, two pages (make a block list, make a schedule), each a
hit-test-free preview built from the real views (`AddRow`, `GhostWindowRow`, the window-row
controls). Step one is the real Setup sheet: on first open it shows as usual, and the tour is
presented from its `onDismiss` while `tour.seen` (UserDefaults) is unset (straight away when
nothing needs setting up). `presentSetupIfNeeded` waits while the tour is up. Newgen asked for
this order after seeing a first version whose page 1 was a picture of the Setup sheet. Done or Skip
sets the flag, then lands on the Setup sheet if the blocker needs attention, otherwise selects
Block Lists. Reopen from Security → App → "Show the tour…". Checked: 313 tests pass, release
build, app relaunched on this Mac with the flag unset. Live look at the three pages: Newgen.

### Animated demos and an unlock-mode page (build 13)

2026-11-27, after Newgen said the static previews looked like clickable UI and asked for
"a video of the UI being navigated": the two previews are replaced by looping scripted demos
and a third page explains the unlock modes. `DemoStage` draws the content hit-test-free with a
`DemoCursor` on top (SF `cursorarrow`, click pulse); controls are tagged `.demoTarget("id")`
through an `anchorPreference`, and the script moves the cursor to them by name. Block list:
click +, type Distractions, add youtube.com and reddit.com. Schedule: click the dashed row,
type Evenings, set 21:00–23:00, flip the switch. Unlock modes: cursor steps the segmented
picker through Friction (compact `CaptchaText` card) and Impossible (`RemoveButton(locked:)`,
`ProtectionBadge`) and back. A Demo badge with a replay button sits top-right. 313 tests pass;
installed on this Mac with `tour.seen` reset. Visual check of the three loops: Newgen.

Build 14, same day: pages reordered to Unlock modes → Make a block list → Make a schedule
(Newgen). The block-list cursor missed the add row on the second site because `move` read the
target frame before the inserted row had pushed the add row down; `move` now waits 150 ms for
layout, re-reads the frame after the glide and corrects if it moved, and the script pauses
0.4 s after each insertion.

## Chrome: pages sometimes opened during a window (0.7.2)

2026-11-27: Newgen reported the extension's options page "sometimes opens" while a window is
active. Both policy domains held the right patterns and the daemon wrote them within a second
of each edit, so the write path was not the cause. Chromium source (`policy_loader_mac.mm`,
`async_policy_loader.cc`, read 2026-11-27): `PolicyLoaderMac` reloads policy on a 15-minute
timer (`kReloadInterval`), and otherwise only ~5 s (`kSettleInterval`) after the one file it
watches changes, `/Library/Managed Preferences/<login>/com.google.Chrome.plist`. FocusGuard wrote
neither that file nor anything else Chrome watches, so a window start reached Chrome anywhere
between 0 and 15 minutes later. The 2026-11-11 probe's "picked up within 15 s" was one lucky
sample. Fix: `apply` also writes the patterns to that file (created when absent, rewritten when
it holds exactly our one key, left alone and logged once when anything else is in it: an MDM's),
and `clear` removes it when it is ours. Either change makes Chrome reload within seconds and
read the domains. The uninstall script removes the file when it is ours. Needs the 0.7.2 daemon
(password). Live check 2026-11-27 16:54–17:00: the 0.7.2 daemon wrote the file on its first
tick (`plutil -p` shows the two patterns), and Newgen confirmed the extension's options page is
blocked. Window-end removal of the file is not yet observed live.

## Chrome stayed blocked after the window was turned off (0.7.3)

2026-11-27 16:54:41: the 0.7.2 daemon emptied both domains and deleted the trigger file when
Newgen switched the window off; Newgen reported the options page still blocked a minute later.
Unknown whether Chrome missed the deletion or the tab was the stale interstitial. 0.7.3 removes
the ambiguity: `clear` writes an empty list into the trigger file instead of deleting it, the
same written-value-not-removal rule the two domains already follow. Live check pending: turn the
window off, then click the extension's toolbar button again (a fresh load, not the old tab).

## cfprefsd caches Managed Preferences forever (0.7.4)

2026-11-27 16:58, 0.7.3 daemon, window off, both domains empty, trigger file holding an empty
`URLBlocklist`: `CFPreferencesCopyAppValue("URLBlocklist", "com.google.Chrome")` as newgen still
returned the two patterns with `AppValueIsForced == true`. Toggling the window on and off again
through config.json changed the file (patterns, then `[]`) and the value did not move; posting
`com.apple.MCX._managementStatusChangedForDomains` and `com.apple.ManagedClient.preferences.changed`
did nothing either. So cfprefsd reads a Managed Preferences file once and never again, and a
policy written there is stuck, forced, until cfprefsd restarts. That is why Chrome stayed blocked
after the window was turned off. 0.7.4: the file carries a single `FocusGuardReloadTrigger`
timestamp and never a policy (`ChromeReloadTrigger`, tested), rewritten on every apply and clear
so Chrome's watcher still fires; Chrome then reads the system and user domains, which cfprefsd
tracks live. One-time cleanup on this Mac: `sudo killall cfprefsd` to drop the cached value.
Live check pending: window off → options page loads within ~10 s; window on → blocked within ~10 s.
