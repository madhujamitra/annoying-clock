# Annoying Clock

A small, bright, round clock for macOS that floats **above every window**, including your browser and full-screen apps. It runs your timers one after another (your own list, or Pomodoro), and when time is up it puts a **big “Time's up!” screen** in front of you that you can't miss.

<p align="center"><img src="icon.png" width="160" alt="Annoying Clock icon"></p>

## Screenshots

<p align="center">
  <img src="screenshots/analog.png" width="220" alt="Analog clock with a timer running">
  &nbsp;&nbsp;
  <img src="screenshots/digital.png" width="340" alt="Digital clock with a timer running">
</p>
<p align="center"><em>The two looks: analog and digital, both with a timer running.</em></p>

<p align="center"><img src="screenshots/timesup-list.png" width="640" alt="Time's up screen for a list timer"></p>
<p align="center"><em>When a timer in your list ends: a big screen you can't miss, with one click to start the next one.</em></p>

<p align="center"><img src="screenshots/timesup-pomodoro.png" width="640" alt="Time's up screen in Pomodoro mode, with snooze buttons"></p>
<p align="center"><em>In Pomodoro mode you can also snooze for a few more minutes.</em></p>

<p align="center"><img src="screenshots/panel.png" width="320" alt="Timers panel, Pomodoro tab"></p>
<p align="center"><em>The Timers panel: My list, Pomodoro and Settings.</em></p>

## Features

- **Always on top:** stays visible over every app, on every desktop/Space and in full screen.
- **Two looks:** a round **analog** clock (neon green with black hands) or a rectangular **digital** clock (big hours:minutes, with the date and seconds). Switch from the right-click menu, the ⏱ menu bar icon, or Settings.
- **Drag anywhere:** it remembers its position and size (right-click → Small / Medium / Large / Extra large).
- **Two timer modes:**
  - **My list:** write several timers and they run back to back.
  - **Pomodoro:** focus / short break rounds, ending with a long break. All lengths are adjustable.
- **Time's up screen:** a big window (about 40% of the screen) that says what finished and what's next.
  - **My list:** one button, **Next → …**, starts the next timer in your list
  - **Pomodoro:** also has **Snooze** buttons (+5 / +10 / +15 min by default; you choose the minutes)
  - **Stop all timers** at any time
  - Keeps ringing every few seconds until you click a button (can be turned off)
- **On the clock:** a pink countdown ring (a progress bar on the digital clock), red in the last minute, and the time left. After time is up it shows how long you're over, like `+1:23`.
- **Menu bar icon (⏱):** time left, open Timers, bring the clock to the current screen, hide or quit.
- No Dock icon while running, and no dependencies. It's a single Swift file.

## Install

You need macOS 12 or later and the Xcode Command Line Tools (`xcode-select --install`).

```bash
git clone https://github.com/madhujamitra/annoying-clock.git
cd annoying-clock
./build.sh            # builds and installs ~/Applications/Annoying Clock.app
./build.sh --login    # same, and also starts the clock automatically at login
```

Then open **Annoying Clock** from Spotlight (⌘ Space → "Annoying") or Launchpad.

## Using the timers

Click the clock (or the ⏱ menu bar icon → **Timers…**). The panel has three tabs:

**My list:** one timer per line, with the time at the end:

```
Deep work 50 min
Break 10
Email 15m
Mock interview 1.5h
```

You can also paste rows straight from a table: row numbers, a `#` header line and a `Total` line are ignored.

**Pomodoro:** set focus, short break, long break, number of rounds, and how often the long break comes. The default is 4 × 25 min focus with 5 min breaks, ending with a 15 min long break.

**Settings:**
- Show the big “Time's up!” screen (when off, you just hear a chime and the next timer starts by itself)
- Keep ringing until you click a button
- Clock style: Analog or Digital
- Show numbers 1–12 on the analog clock
- Pomodoro snooze button lengths, e.g. `1, 5, 10`

Press **Start** to run the list or the Pomodoro plan. **Pause**, **Skip** and **Stop** work at any time.

## Controls

| Action | How |
|---|---|
| Move the clock | Drag it |
| Open / close timers | Click the clock |
| Analog / digital, resize, quit | Right-click the clock |
| Find a lost clock | ⏱ menu bar icon → **Bring Clock Here** |
| Start again after quitting | Spotlight → "Annoying", or keep it in your Dock |

## Uninstall

```bash
launchctl bootout gui/$(id -u)/local.annoyingclock 2>/dev/null
rm -f ~/Library/LaunchAgents/local.annoyingclock.plist
rm -rf ~/Applications/"Annoying Clock.app"
defaults delete local.annoyingclock
```

## Files

- `clock.swift`: the whole app
- `build.sh`: builds the `.app` bundle and installs it
- `make_icon.swift`: draws `icon.png`. To convert it to `AppIcon.icns`, use `sips` and `iconutil`.

## License

MIT. See [LICENSE](LICENSE).
