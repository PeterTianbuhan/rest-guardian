# Rest Guardian

**A reverse Pomodoro for macOS — defending your rest time without breaking your flow.**

Most timers nag you to keep working. Rest Guardian flips the frame: your focus countdown reminds you to spend your screen time deliberately, and once rest begins, it counts **up** — unlocking `Back to work` after 5 minutes without ever rushing you back.

## What's New in v0.2 (Experience Overhaul)

- **Menu-Bar-First Interface** — Lives quietly in your macOS menu bar with a compact Linear-style popover (`+1m`, `Pause`, `Rest`, `Smart Defer`), eliminating floating window clutter.
- **Graceful Wind-Down (No Hard Cuts)** — In the final 2 minutes, a subtle warm screen-edge glow cues you to wrap up. At `00:00`, a 15-second soft-landing veil fades in and transitions automatically once you stop typing for 3 seconds.
- **Automatic Idle Recovery** — Stepping away from your Mac for 2+ minutes automatically triggers the 5× focus recovery (1 min away restores 5 min of focus budget, up to the 50-minute cap) with a gentle welcome-back toast. Does not trigger while watching fullscreen media or in an active call.
- **Smart Deferral** — Detects active microphone usage (calls/meetings via CoreAudio, zero permissions required) and fullscreen media/presentations, silently deferring rest until you're done.
- **Multi-Screen Breathing Rest Space** — Frosted glass overlay across all connected displays with a slow breathing halo, calm micro-prompts, and a 10-second accidental-tap undo for manual breaks.

## Build & Run (macOS 13+)

Requires Xcode Command Line Tools (`swiftc`). No external dependencies.

```zsh
zsh build.sh
zsh run.sh
```

Or test with a fast cycle:

```zsh
zsh run.sh --work-minutes 1 --rest-minutes 5 --wind-down-seconds 10
```

## Architecture

```text
Sources/
├── main.swift                   # Entry point & CLI flags
├── Models.swift                 # State types, backward-compatible settings & copy
├── SystemSensors.swift          # HID idle tracking, keystroke pause & CoreAudio deferral
├── GuardianEngine.swift         # Reverse Pomodoro state machine & recovery math
├── MenuBarController.swift      # Status bar item & popover control center
├── OverlayControllers.swift     # Edge glow, soft wind-down, multi-screen rest & toast
└── SettingsWindowController.swift
```

## Legacy Platforms

Windows PowerShell and Android debug prototypes remain in `windows/` and `android/`. Starting with `v0.2`, macOS native Swift is the primary flagship.

## License

MIT
