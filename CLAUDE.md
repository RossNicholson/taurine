# Taurine

Open-source (MIT) macOS menu bar app that keeps the Mac awake. Same look as BrewDock, ClawdBar, Mop
Up, KeyBar, Repo Radar and MacPing via the shared HouseStyle package. GitHub: RossNicholson/taurine
(public). Cask (at release): `taurine` in RossNicholson/homebrew-tap (draft in RELEASING.md).

Ross's decisions (2026-11-28): name Taurine, icon/mascot an energy drink can (no real brands), open
source, and **every feature on the list**: timers + presets + custom/until, draining can icon, screen
on/off choice, right-click toggle, global shortcut, end notification with +time, launch at login,
start on launch, low-battery + unplug stops, 9 triggers, closed-lid mode, CLI, Shortcuts, URL
scheme, weekly stats, "look active" jiggler. Ross's feedback: the first mascot/icon looked like a
battery (now a round can: oval lid, ridges, curved base, wavy stripe, no bolt on the can; the menu
bar drink has an oval surface); "Crack one open" sounded dumb (button is now "Keep awake",
setting "Default length"). Keep the wording plain.

## Layout
- `Shared/`: `Command` (taurine:// links, `Length`, `ClockTime`, `StatusFile` in Application
  Support/Taurine/status.json), compiled into app + CLI. `HelperProtocol` (XPC, code requirements).
- `Taurine/Model/`: `AwakeController` (timer, holds from the CLI, trigger reasons → assertions,
  closed lid, jiggler, status file, stats; battery rules), `Preferences`, `Notifier`, `Demo` (Debug).
- `Taurine/Power/`: `PowerAssertion` (IOPM idle system/display), `PowerSource` (+ `MacHardware.hasLid`),
  `ClosedLid` (SMAppService.daemon + XPC), `Jiggler` (zero-distance mouse move; needs Accessibility),
  `HotKey` (Carbon RegisterEventHotKey).
- `Taurine/Triggers/`: `Trigger` (kinds, settings, pure `TriggerEvaluator` with grace), `SystemProbe`
  (`ProcessScanner` with process-tree CPU, `NetworkMeter` en* interfaces, `CPUMeter`, Wi-Fi, displays).
- `Taurine/Views/`: `PanelView`, `StatusCard` (+ `LengthPicker`), `AutomaticSection`, `TriggerEditor`,
  `StatsCard`, `SettingsView` (General/Power/Extras tabs, `CappedScroll`), `ShortcutRecorder`.
- `Taurine/Intents/`: App Intents for Shortcuts. `Helper/`: root helper (`pmset -a disablesleep`).
  `CLI/`: the `taurine` tool (posix_spawn for `while`, waits for status `writeID` change).

## Commands
- `make run`: signed (Developer ID) dev build, opens it. Run unsandboxed.
- `make test`, `make screenshots`, `make icon`. `-demo YES` (Debug): sample state, no assertions.
  `defaults write com.rossnicholson.Taurine pretendLaptop -bool YES` (any build): shows the
  battery/lid settings on a desktop.
- Release: `make release VERSION=x.y.z` (RELEASING.md). Ask Ross before releasing.

## Gotchas
- The CLI target's product is `taurine`; its module is `TaurineCLI`, because the disk ignores case
  and a `taurine` module clashes with the app's `Taurine`. It lives in Contents/Helpers for the same reason.
- `ProcessScanner` reads argv only for interpreters (bash, ruby, python, node…): `brew` is bash
  running brew.sh. Claude Code's process is named `claude`. Busy = ≥1% of a core across its process
  tree; measured: Claude Code waiting on a tool with its spinner ≈1.4%.
- `IOPMAssertionDeclareUserActivity` does NOT reset HIDIdleTime (tested), so "look active" posts a
  mouseMoved at the pointer's own position, which does (tested).
- Tests run inside the app and share its defaults: use `Preferences(defaults:)` with a suite.
- After dev builds, `lsregister -u` the build copy so it can't hijack launches of an installed copy.

## Where we left off (2026-11-28)
- Everything built; 32 unit tests pass. Ross: "looks good to me". Tried live on Ross's desktop:
  CLI, links, assertions, command/display/network triggers, and the closed-lid helper from a
  signed Release copy in /Applications (approved in Login Items): "never sleep" goes on with a
  timer and off on `taurine off`, on quit and on a kill -9.
- Release prep done: all 6 Actions secrets set on the repo; `Casks/taurine.rb` committed on a
  LOCAL `taurine` branch of /Volumes/t7ssd/Dev/homebrew-tap (not pushed: it 404s until a release
  exists). CI clones the tap fresh, so merge that branch to main and push it right before
  `make release VERSION=1.0.0`.
- After the release: HouseStyle More apps entry (new HouseStyle version), BrewDock Discover,
  rossnicholson.dev page. Ask Ross before releasing.
- Not tried live: "look active" Accessibility prompt, Wi-Fi trigger (Location prompt),
  notifications, keyboard shortcut, closed-lid on a real MacBook with the lid shut.
