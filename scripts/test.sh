#!/bin/zsh
# Runs the tests and checks the English translation. Needs only the Command Line Tools:
# without Xcode, Swift Testing lives outside the default search paths, hence the flags.
set -euo pipefail
cd "$(dirname "$0")/.."
FLAGS=()
DEV="$(xcode-select -p)"
if [[ "$DEV" == */CommandLineTools ]]; then
  F="$DEV/Library/Developer/Frameworks"
  FLAGS=(-Xswiftc -F -Xswiftc "$F" -Xlinker -F -Xlinker "$F" 
         -Xlinker -rpath -Xlinker "$DEV/Library/Developer/usr/lib")
fi
swift test "${FLAGS[@]}" "$@"
./scripts/check-localization.py
