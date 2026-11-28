<p align="center"><img src="docs/icon.png" width="128" alt="Taurine's icon: a can of energy drink with a face"></p>

# Taurine

A menu bar app that keeps your Mac awake: for a while, until a time, until you
stop it, or by itself while something's going on, such as Claude Code working,
a build running, a download or a chosen app being open. The can in the menu bar
is open while your Mac is kept awake, and the drink goes down as a timer runs out.

Free and open source (MIT). macOS 14 Sonoma or later.

<p align="center">
  <img src="docs/panel-light.png" width="300" alt="The panel with a timer running">
  <img src="docs/panel-automatic.png" width="300" alt="The panel kept awake by triggers">
</p>

## Install

```
brew install --cask rossnicholson/tap/taurine
```

This also installs the `taurine` command line tool. Or download the DMG from
[Releases](https://github.com/RossNicholson/taurine/releases).

## What it does

**Timers.** Click the can for the panel: keep awake for 15 minutes to 8 hours,
until you stop it, for a length of your own, or until a time of day. Add 30
minutes or an hour while it runs. Right-click the can (or use your keyboard
shortcut) to turn it on or off straight away, for the default length you choose.

**Triggers.** Keep your Mac awake by itself:

| Trigger | Keeps it awake |
|---|---|
| While a command runs | while `claude`, `xcodebuild`, `brew`, `make`… is running. "Only while working" ignores an idle Claude Code session sitting at its prompt |
| While an app is open | while any of the apps you choose is running |
| While an app is in front | only while you're using one of them |
| While downloading | while data goes in or out faster than you choose |
| While the Mac is busy | while the processor is working hard (renders, exports) |
| While plugged in | whenever it's on the charger |
| On a Wi-Fi network | at home, at the office… |
| With an external display | while a monitor is plugged in |
| During set hours | e.g. weekdays 9 to 5, or overnight |

Bursty ones (commands, downloads, a busy Mac) wait a couple of minutes before
letting go, so a short pause doesn't let the Mac sleep.

**Power.**
- Keep the screen on too, or only the Mac (the screen can turn off while it keeps working).
- Stop when the battery gets low, and pause triggers until you plug in.
- Stop the timer when you unplug.
- **Closed-lid mode**: shut a MacBook's lid and it keeps running, without the
  charger, display and keyboard Apple's clamshell mode needs. See below.

**Also.** A notification when time's up (with buttons for more time), the time
left in the menu bar, a global keyboard shortcut, start at login, start
straight away when Taurine opens, weekly stats, and "Look active in chat apps".

### Look active in chat apps
Teams, Slack and the like mark you away when you haven't touched the Mac for a
while; keeping the Mac awake doesn't change that. With this on, while Taurine
keeps your Mac awake, it nudges the pointer after a minute idle, without moving
it. It needs the Accessibility permission (System Settings → Privacy & Security
→ Accessibility).

### Closed-lid mode
macOS only lets a MacBook run with its lid shut through its "never sleep"
setting (`pmset disablesleep`), which needs administrator rights. Taurine
installs a tiny helper for this, which you approve in System Settings → General
→ Login Items. The helper does nothing but switch that one setting, and:

- it's only on while Taurine is keeping your Mac awake;
- it's switched off when Taurine stops, quits or crashes (the helper notices
  the connection go), when the Mac restarts, and when the battery gets low;
- by default it only works while you're plugged in. A MacBook running shut in
  a bag can get hot.

## Command line

```
taurine                     what Taurine is doing now
taurine 2h                  stay awake for a while: 90 (minutes), 45m, 2h, 1h30m
taurine forever             until you turn it off
taurine until 18:30         until a time: 18:30, 6pm, 6:30pm
taurine off                 stop (triggers keep working)
taurine toggle
taurine while make release  run a command, stay awake until it ends (keeps its exit code)
taurine wait 1234           stay awake until a process ends
taurine status --json
```

Homebrew installs it for you. With the DMG, link it once:

```
sudo mkdir -p /usr/local/bin && sudo ln -sf /Applications/Taurine.app/Contents/Helpers/taurine /usr/local/bin/taurine
```

## Shortcuts and links

Shortcuts gets **Keep Mac Awake** (minutes, or empty for the default), **Keep
Mac Awake Until**, **Stop Keeping Mac Awake**, **Toggle Keeping Mac Awake** and
**Is Mac Kept Awake?**.

Other apps and scripts can open `taurine://` links:

```
taurine://on                  the default length
taurine://on?for=1h30m        or ?minutes=90
taurine://forever
taurine://until?time=18:00
taurine://off
taurine://toggle
```

## Privacy

Taurine works on your Mac and sends nothing anywhere. It only goes online to
check for updates (GitHub). Location permission is only asked for by the Wi-Fi
trigger, because macOS won't tell apps the network's name without it; Taurine
never looks at where you are.

## Building

Needs Xcode 26 and [XcodeGen](https://github.com/yonaskolb/XcodeGen).

```
make run          # a signed dev build
make test
make screenshots  # renders the panel into build/screenshots
make icon         # redraws the app icon from the mascot
```

Made by [Ross Nicholson](https://rossnicholson.dev). Part of a set of Mac apps
that share a look: [BrewDock](https://github.com/RossNicholson/brewdock),
[ClawdBar](https://github.com/RossNicholson/clawdbar),
[Mop Up](https://github.com/RossNicholson/mop-up),
[KeyBar](https://github.com/RossNicholson/KeyBar),
[Repo Radar](https://github.com/RossNicholson/reporadar) and
[MacPing](https://github.com/RossNicholson/macping).
