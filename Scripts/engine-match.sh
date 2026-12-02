#!/bin/sh
# Builds sjeng and the engine-match tool in Release, then plays a match.
#
#     Scripts/engine-match.sh [--games N] [--variant NAME] [--max-plies N] swift:LEVEL sjeng:LEVEL
#
# Examples:
#     Scripts/engine-match.sh --games 20 swift:5 sjeng:5
#     Scripts/engine-match.sh --games 20 --variant crazyhouse swift:4 swift:3
#
# Run it from the repository's root, where sjeng's opening book is in Resources/sjeng.
set -e
cd "$(dirname "$0")/.."
swift build -c release --product sjeng >/dev/null
swift build -c release --product engine-match >/dev/null
exec "$(swift build -c release --show-bin-path)/engine-match" "$@"
