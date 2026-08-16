# Hammerspoon Config

My personal [Hammerspoon](https://www.hammerspoon.org/) configuration, kept in a
repo so it is easy to sync across machines.

Every feature is a **self-contained module**. You choose which ones to load by
editing a single `ENABLED` list in `init.lua` — nobody has to install all of
them. See [Choosing modules](#choosing-which-modules-to-load) below.

## Modules

Each module is registered in `init.lua` under a short **module name** (the value
you put in the `ENABLED` list) and lives in its own file.

| Module name | File | What it does | Hotkey |
| --- | --- | --- | --- |
| `screens.invert` | `config/screens/invert.lua` | Toggle screen color inversion and keep the state across focus changes / multiple monitors. | `Hyper` + `I` |
| `screens.mouse_vline` | `config/screens/mouse_vline.lua` | Show a vertical line at the mouse position that follows the cursor (full screen height). | `Hyper` + `V` |
| `hotkeys.basic` | `config/hotkeys/basic.lua` | Open the config dir, reload config, print today's usage summary, diagnose dead Option hotkeys, plus a placeholder slot. | `Hyper` + `E` / `R` / `U` / `H` / `1` |
| `hotkeys.apps` | `config/hotkeys/apps.lua` | Toggle apps: focus if not frontmost, hide if frontmost. Fires only on the **left** Option key. | `LOpt` + `C` → VS Code, `1` → Finder, `2` → Chrome, `[` → System Settings, `S` → Slack, `T` → Teams, `A` → Outlook, `Q` → 网易有道翻译, `Y` → Preview |
| `tracker.usage` | `config/tracker/usage.lua` | Track daily foreground app time (and per-domain time for Chrome), pausing while the screen is locked/asleep. | writes to `data/` |
| `window.tiling` | `config/window/tiling.lua` | Move/resize the focused window: halves, thirds, quarters, maximize, plus undo. Fires only on **left** Control + **left** Option. | `LCtrl`+`LOpt` + arrows / `D`·`F`·`G` / `U`·`I`·`J`·`K` / `Return` / `Delete` |

**`Hyper` = `Cmd` + `Alt` + `Ctrl`.**

Notes on individual modules:

- **`hotkeys.basic`** is more useful alongside `tracker.usage` (its `Hyper`+`U`
  and reload-flush behavior read the tracker), but it works on its own too.
- **`hotkeys.apps`** and **`window.tiling`** use an `hs.eventtap` so they can
  require the **left**-hand modifier keys specifically. Both need Accessibility
  permission. `window.tiling` also transparently handles Chromium/Electron apps
  (Cursor, VS Code, Chrome) that otherwise resist programmatic resizing.
- **`tracker.usage`** uses AppleScript to read Chrome's active-tab domain, so
  macOS may ask you to allow Automation for Chrome.

### When the Left-Option hotkeys stop working

Every `hs.eventtap` on the system goes deaf while macOS has **secure input**
turned on — something an app enables for a password field and occasionally
forgets to turn off again (VS Code's integrated terminal is a repeat offender).
`hotkeys.apps` and `window.tiling` then silently do nothing, while the `Hyper`
hotkeys in `hotkeys.basic` keep working, because those are Carbon hotkeys rather
than event taps.

`hotkeys.apps` watches for this: it re-arms its tap if macOS disables it, and
shows an alert naming the offending app when secure input comes on or goes off.
Press `Hyper` + `H` at any time for the current state. To confirm from a shell:

```bash
ioreg -n Root -d1 -w 0 | grep -o 'kCGSSessionSecureInputPID"=[0-9]*'
```

No output (or `=0`) means secure input is off. Otherwise look up that PID with
`ps -p <pid> -o command=`, then dismiss whatever password prompt that app is
showing — or quit and reopen it. The hotkeys recover immediately; no Hammerspoon
reload needed.

### `window.tiling` chord reference

All of these use **Left Control + Left Option + key**:

| Key | Result |
| --- | --- |
| `←` / `→` | left / right half |
| `↑` / `↓` | top / bottom half |
| `D` / `F` / `G` | left / middle / right third |
| `U` / `I` / `J` / `K` | upper-left / upper-right / lower-left / lower-right quarter |
| `Return` | maximize |
| `Delete` (Backspace) | return the window to its last un-structured position |

## Choosing which modules to load

Open `init.lua` and edit the `ENABLED` list. Comment out (prefix with `--`) or
delete anything you don't want:

```lua
local ENABLED = {
  "screens.invert",
  "screens.mouse_vline",
  "hotkeys.basic",
  "hotkeys.apps",
  "tracker.usage",
  "window.tiling",
}
```

Then reload Hammerspoon (menu bar → **Reload Config**, or `Hyper` + `R` if
`hotkeys.basic` is enabled). Unknown names or modules that fail to load are
reported in the Hammerspoon console and never take down the rest of the config.

### Install presets

Copy one of these into the `ENABLED` list in `init.lua`.

**Everything (default):**

```lua
local ENABLED = {
  "screens.invert",
  "screens.mouse_vline",
  "hotkeys.basic",
  "hotkeys.apps",
  "tracker.usage",
  "window.tiling",
}
```

**Window management only** (just the tiling chords):

```lua
local ENABLED = {
  "window.tiling",
}
```

**App launcher + window management** (no tracking, no screen tweaks):

```lua
local ENABLED = {
  "hotkeys.apps",
  "window.tiling",
}
```

**Usage tracking only** (with the `Hyper`+`U` / reload hotkeys):

```lua
local ENABLED = {
  "hotkeys.basic",
  "tracker.usage",
}
```

**Screen/display tweaks only:**

```lua
local ENABLED = {
  "screens.invert",
  "screens.mouse_vline",
}
```

Each module exposes a uniform `start()` function; `init.lua` just requires and
starts the ones listed in `ENABLED`. Every load is wrapped in `pcall` so one
broken module will not take down the rest of the config.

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
4. Edit the `ENABLED` list in `init.lua` to pick your modules (see above).
5. Reload Hammerspoon (menu bar → **Reload Config**, or `Hyper` + `R`).
6. Grant Accessibility permission when prompted (System Settings → Privacy &
   Security → Accessibility). The Chrome-domain tracking also uses AppleScript,
   so allow Automation for Chrome if asked.

> Prefer copies over symlinks? Just copy `init.lua` and `config/` into
> `~/.hammerspoon` instead of running `install.sh`.

## Usage tracker

The tracker samples the frontmost app every 10s and flushes to disk every 60s,
writing one JSON file per day to `~/.hammerspoon/data/usage-YYYY-MM-DD.json`.

Inspect stats from the Hammerspoon console:

```lua
require('config.tracker.usage').printSummary()             -- today
require('config.tracker.usage').printSummary('2026-01-20') -- a specific date
```

Or press `Hyper` + `U` for a short on-screen summary of today's top apps.

## License

Released under the [MIT License](LICENSE).
