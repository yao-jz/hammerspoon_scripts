# Atelier UI

Press **Cmd + Option + Control + Space** to open the command palette.
English controls, dark/light/system appearance, native inputs and Canvas notices.

## Add a command

Register it after `ui.start()`, or add it to [commands.lua](commands.lua):

```lua
local ui = require("config.ui")
ui.register({
  id = "my.command",
  title = "My Command",
  input = { label = "Text", value = "" },
  action = function(value)
    ui.toast("Received", { message = value })
  end,
})
```

Omit `input` for an action with no text prompt.

| API | Purpose |
| --- | --- |
| `register(command)` / `unregister(id)` | Manage commands |
| `palette()` / `close()` | Show / hide the palette |
| `prompt({title, onSubmit})` | Native text input |
| `alert({title, message, onConfirm})` | Native confirmation |
| `toast(title, {message, kind})` | Brief Canvas notification |
| `setTheme("dark" / "light" / "auto")` | Change appearance |
| `start()` / `stop()` | Start / release UI resources |

Native `prompt` and `alert` block Lua while open. [Time Manager](../timer/README.md)
uses a separate asynchronous AppKit form and persistent Canvas reminders instead.
There is no WebKit or third-party UI framework.

Run all checks from the repo root with `./test.sh`.
