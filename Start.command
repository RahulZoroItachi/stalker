#!/bin/zsh
# Starts the menu bar app and leaves it running after this window closes. Nothing
# installs it and no launchd job owns it, so this is how it comes up.
set -euo pipefail
cd -- "${0:A:h}"
# Unconditional: `swift build` is a no-op when nothing changed, and the cost of
# that check is better than silently running a stale binary.
./build.command > /dev/null
nohup .build/release/stalker-bar > .build/stalker-bar.log 2>&1 < /dev/null &
print 'stalker-bar started. Click its briefcase icon in the menu bar to set the goal or quit.'
