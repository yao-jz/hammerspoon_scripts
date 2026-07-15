# Hammerspoon Config

My personal [Hammerspoon](https://www.hammerspoon.org/) configuration, kept in a
repo so it is easy to sync across machines.

## Features

| Module | What it does | Hotkey |
| --- | --- | --- |
| `config/screens/invert.lua` | Toggle screen color inversion and keep the state across focus changes / multiple monitors. | `Hyper` + `I` |
| `config/screens/mouse_vline.lua` | Show a vertical line at the mouse position that follows the cursor (full screen height). | `Hyper` + `V` |
| `config/hotkeys/basic.lua` | Open the config dir, reload config, print today's usage summary, plus a placeholder slot. | `Hyper` + `E` / `R` / `U` / `1` |
| `config/tracker/usage.lua` | Track daily foreground app time (and per-domain time for Chrome), pausing while the screen is locked/asleep. | writes to `data/` |

**`Hyper` = `Cmd` + `Alt` + `Ctrl`.**

## Layout

```
.
├── init.lua                     # Entry point; safe-loads each module
├── config/
│   ├── utils.lua                # Shared log/notify helpers
│   ├── hotkeys/
│   │   ├── init.lua             # hotkeys category entry
│   │   └── basic.lua            # global hotkeys
│   ├── screens/
│   │   ├── init.lua             # screens category entry
│   │   ├── invert.lua           # color inversion toggle
│   │   └── mouse_vline.lua      # mouse vertical line
│   └── tracker/
│       ├── init.lua             # tracker category entry
│       └── usage.lua            # daily usage tracker
├── install.sh                   # Symlink the config into ~/.hammerspoon
├── .gitignore                   # Ignores data/, Spoons/, .DS_Store
└── README.md
```

Each category has an `init.lua` that aggregates its sub-modules, and every
`require` is wrapped in `pcall` so one broken file will not take down the rest
of the config.

## Install on a new machine

1. Install Hammerspoon (e.g. `brew install --cask hammerspoon`) and launch it once.
2. Clone this repo somewhere, e.g.:
   ```sh
   git clone <your-repo-url> ~/dotfiles/hammerspoon
   ```
3. Link it into place:
   ```sh
   cd ~/dotfiles/hammerspoon
   ./install.sh
   ```
   This symlinks `init.lua` and `config/` into `~/.hammerspoon` (backing up any
   existing files as `*.backup-<timestamp>`). Because they are symlinks, a later
   `git pull` updates the live config with no extra steps.
4. Reload Hammerspoon (menu bar → **Reload Config**, or `Hyper` + `R`).
5. Grant Accessibility permission when prompted (System Settings → Privacy &
   Security → Accessibility). The Chrome-domain tracking also uses AppleScript,
   so allow Automation for Chrome if asked.

> Prefer copies over symlinks? Just copy `init.lua` and `config/` into
> `~/.hammerspoon` instead of running `install.sh`.

## Usage tracker

The tracker samples the frontmost app every 10s and flushes to disk every 60s,
writing one JSON file per day to `~/.hammerspoon/data/usage-YYYY-MM-DD.json`.

Inspect stats from the Hammerspoon console:

```lua
require('config.tracker').printSummary()             -- today
require('config.tracker').printSummary('2026-01-20') -- a specific date
```

Or press `Hyper` + `U` for a short on-screen summary of today's top apps.