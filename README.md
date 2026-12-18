# Floating Clock

A small, bright, round clock for macOS that floats **above every window**, including your browser and full-screen apps, with a built-in **queue of timers** that run one after another.

<p align="center"><img src="icon.png" width="180" alt="Floating Clock icon"></p>

## Features

- **Always on top:** stays visible over every app, on every desktop/Space and in full screen.
- **Fluorescent face:** neon green with black hands, so it's easy to spot at a glance.
- **Drag anywhere:** it remembers its position and size (right-click → Small / Medium / Large).
- **Timer queue:** list several timers and they run back to back.
  - A pink countdown ring around the edge, turning red in the last minute
  - Time left shown on the clock face and in the menu bar
  - A soft sound at 1 minute left, a chime when each timer ends, and a final sound when the list is done
  - Pause, Resume, Skip and Stop
- **Menu bar icon (⏱):** open Timers, bring the clock to the current screen, hide or quit.
- No Dock icon while running, and no dependencies. It's a single Swift file.

## Install

You need macOS 12 or later and the Xcode Command Line Tools (`xcode-select --install`).

```bash
git clone <this-repo-url>
cd FloatingClock
./build.sh            # builds and installs ~/Applications/FloatingClock.app
./build.sh --login    # same, and also starts the clock automatically at login
```

Then open **Floating Clock** from Spotlight (⌘ Space → "Floating") or Launchpad.

## Using the timers

Click the clock (or the ⏱ menu bar icon → **Timers…**) and write one timer per line, with the time at the end:

```
Deep work 50 min
Break 10
Email 15m
Mock interview 1.5h
```

Press **Start** and the timers run in order. You can also paste rows straight from a table: row numbers, a `#` header line and a `Total` line are ignored.

## Controls

| Action | How |
|---|---|
| Move the clock | Drag it |
| Open / close timers | Click the clock |
| Resize, quit | Right-click the clock |
| Find a lost clock | ⏱ menu bar icon → **Bring Clock Here** |
| Start again after quitting | Spotlight → "Floating", or keep it in your Dock |

## Uninstall

```bash
launchctl bootout gui/$(id -u)/local.floatingclock 2>/dev/null
rm -f ~/Library/LaunchAgents/local.floatingclock.plist
rm -rf ~/Applications/FloatingClock.app
defaults delete local.floatingclock
```

## Files

- `clock.swift`: the whole app
- `build.sh`: builds the `.app` bundle and installs it
- `make_icon.swift`: draws `icon.png`. To convert it to `AppIcon.icns`, use `sips` and `iconutil`.
