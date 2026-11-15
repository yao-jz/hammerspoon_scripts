# Time Manager

Open the command palette with **Cmd + Option + Control + Space**:

| Search | Action |
| --- | --- |
| Timer | New countdown with a title and reminder |
| Alarm | Reminder on a date/time or every day |
| Time Manager | Live timers and alarms |
| Timer History | Past records and reusable settings |

- Durations: `25`, `25m`, `90s`, or `1h 30m` (1 second–24 hours).
- Dates: **MM/DD/YYYY**, default today. Daily alarms use local time.
- Select a live item to pause/resume, enable/disable, edit, or cancel.
- Saving an edit restarts the countdown or reschedules the alarm.
- Due reminders use a custom Canvas window and require **OK**. Long text has pages.
- History and active items survive reloads. History is not automatically deleted.
- Sleep or quitting Hammerspoon delays delivery until wake/start. Missed daily
  reminders are combined while awaiting OK.

## Setup

Enable `ui` then `timer` in the root `init.lua`. The installer builds the
AppKit form. After changing its Swift source, rebuild and reload:

```sh
bash config/ui/native/build.sh
```

Requires Apple's Command Line Tools or Xcode. All tasks share one scheduler;
the input helper exits when closed. Data stays in local Hammerspoon settings
(`atelier.time.v2`). No WebKit, network service or system notifications.

## Lua usage

```lua
local time = require("config.timer") -- Already started by init.lua
local id = time.begin(300, "Tea", "Check the kettle")
time.add({kind="alarm", title="Stretch", time="15:00", daily=true})
time.manager()          -- Live
time.manager("history") -- History
time.togglePause(id)
```

The Lua API uses ISO dates (`date="2027-03-04"`); the UI displays **03/04/2027**.
Run `./test.sh` from the repo root for scheduling, history, date-format and UI tests.
