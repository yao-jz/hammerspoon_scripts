#!/usr/bin/env bash
# Run isolated tests; never touches real Hammerspoon settings or windows.
set -euo pipefail
cd "$(dirname "$0")"
lua -e 'assert(loadfile("init.lua"))'
TZ=America/New_York lua config/timer/tests/model.lua
lua config/timer/tests/timer.lua
lua config/ui/tests/lifecycle.lua
lua config/ui/tests/time_form.lua
bash config/ui/native/build.sh
config/ui/native/bin/time-form --self-test
