#!/bin/zsh
# Builds only the menu bar app. The CLI is installed by Homebrew, which runs its
# own release build; nothing here touches that.
set -euo pipefail
cd -- "${0:A:h}"
swift build -c release --product stalker-bar
print 'Built stalker-bar. Quit any older copy from its menu bar icon, then double-click Start.command.'
