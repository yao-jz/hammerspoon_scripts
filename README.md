# Hammerspoon Config

Modular macOS shortcuts, window controls, and a lightweight time manager.

## Install

Install [Hammerspoon](https://www.hammerspoon.org/) and Apple's Command Line Tools
(`xcode-select --install`), then run:

```sh
git clone https://github.com/yao-jz/hammerspoon_scripts.git
cd hammerspoon_scripts
./install.sh
```

The installer builds the native input form, backs up existing configuration,
and links this repo into `~/.hammerspoon`. It leaves personal data alone.
Grant Hammerspoon Accessibility access, then choose **Reload Config**.

## Use

**Hyper = Cmd + Option + Control.**

| Shortcut | Action |
| --- | --- |
| Hyper + Space | Command palette |
| Hyper + R | Reload configuration |
| Hyper + E | Open configuration folder |
| Hyper + U | Today's usage summary |
| Hyper + H | Diagnose app shortcuts |
| Hyper + I / V | Invert colors / mouse guide |
| Left Option + key | Toggle apps; bindings in [apps.lua](config/hotkeys/apps.lua) |
| Left Control + Left Option + arrows | Tile windows; more bindings in [tiling.lua](config/window/tiling.lua) |

In the command palette, search **Timer**, **Alarm**, **Time Manager**, or
**Timer History**. Timers support pause/resume; alarms support specific dates
and daily repetition. Dates use **MM/DD/YYYY**. Due reminders stay until you
click **OK**. Sleep or quitting Hammerspoon delays reminders until it runs again.

Edit `ENABLED` in [init.lua](init.lua) to choose modules. Keep `ui` before
`timer` when using the time manager. Usage tracking may also request Chrome
Automation permission.

[Time Manager](config/timer/README.md) · [Custom UI commands](config/ui/README.md)

## Update and test

After pulling updates, rebuild the form and reload Hammerspoon:

```sh
git pull
bash config/ui/native/build.sh
```

With Lua 5.3+ installed, run `./test.sh`. Tests use fake timers and settings;
they do not create real reminders. Desktop appearance still needs a manual check.

Personal usage data and compiled binaries are excluded from Git.

[MIT License](LICENSE)
