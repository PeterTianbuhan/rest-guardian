# Rest Guardian

**A reverse Pomodoro for macOS — defending your rest time without breaking your flow.**

Most timers nag you to keep working. Rest Guardian flips the frame: your focus countdown reminds you to spend your screen time deliberately, and once rest begins, it counts **up** — unlocking `Back to work` after 5 minutes without ever rushing you back.

## How it feels

Rest Guardian never interrupts you with an alert. It lets evening arrive on your screen instead.

- **Two minutes before rest** — warm, low light seeps in from the bottom edge of the screen. No border, no blinking, nothing to click.
- **At `00:00`** — night comes down from the top over 15 seconds while a small capsule under the menu bar says *Finish your thought*. It never takes the keyboard, and it moves on as soon as you stop typing for 3 seconds. `+1 min` and `Rest now` are right there.
- **Rest** — the screen settles into a dark, softened version of itself with the last glow on the horizon. The clock counts **up**. `Back to work` appears after the minimum rest and never asks you to leave.

Around that:

- **Menu bar first** — one ring that empties as the session runs out, and a popover with just the time left and three buttons (`+1 min`, `Pause`, `Rest now`).
- **Time away counts** — stepping away for 2+ minutes recovers focus time at 5×, up to the 50-minute cap.
- **Calls and videos are left alone** — rest waits while the microphone is in use or a video or presentation is fullscreen. No permissions needed.
- **Every screen rests** — the takeover covers all connected displays.

## Build & Run (macOS 13+)

Requires Xcode Command Line Tools (`swiftc`). No external dependencies.

```zsh
zsh build.sh
zsh run.sh
```

See the whole arc in about a minute (nothing is saved or logged):

```zsh
zsh run.sh --demo
```

Render every stage to PNG without putting anything on screen:

```zsh
"build/Rest Guardian.app/Contents/MacOS/RestGuardian" --render-previews /tmp/rest-guardian-previews
```

## Architecture

```text
Sources/
├── main.swift                   # Entry point & CLI flags
├── Models.swift                 # State types, backward-compatible settings & copy
├── SystemSensors.swift          # HID idle tracking, keystroke pause & CoreAudio deferral
├── GuardianEngine.swift         # Reverse Pomodoro state machine & recovery math
├── Theme.swift                  # The three colours, the capsule button, the menu bar ring
├── MenuBarController.swift      # Status bar item & popover
├── OverlayControllers.swift     # The takeover: light, wind-down capsule, rest screen, toast
├── Previews.swift               # Offscreen stills of every stage
└── SettingsWindowController.swift
```

## Legacy Platforms

Windows PowerShell and Android debug prototypes remain in `windows/` and `android/`. Starting with `v0.2`, macOS native Swift is the primary flagship.

## License

MIT
