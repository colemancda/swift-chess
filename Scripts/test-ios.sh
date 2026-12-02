#!/bin/sh
# Builds the iOS app and runs the package's tests on an iOS Simulator.
#
#     Scripts/test-ios.sh [simulator UDID]
#
# Without an argument it uses the first available iPhone simulator on the newest iOS runtime.
#
# The package is tested from a copy without SwiftChess.xcodeproj: next to the project, xcodebuild
# opens it instead of the package and finds no package scheme. The copy also leaves out .build
# and .git, so it is quick to make. The manifest refers to the External/sjeng submodule, so it
# must be checked out, though nothing built for iOS uses it.
set -e
cd "$(dirname "$0")/.."
root=$(pwd)
work=${TMPDIR:-/tmp}/swift-chess-ios
mkdir -p "$work"

if [ -n "$1" ]; then
    simulator=$1
else
    simulator=$(xcrun simctl list devices available -j | /usr/bin/python3 -c '
import json, sys
runtimes = json.load(sys.stdin)["devices"]
ios = sorted((key for key in runtimes if ".iOS-" in key and runtimes[key]),
             key=lambda key: [int(part) for part in key.rsplit("iOS-", 1)[1].split("-")])
for key in reversed(ios):
    for device in runtimes[key]:
        if device["name"].startswith("iPhone"):
            print(device["udid"])
            sys.exit()
sys.exit("No iPhone simulator is available.")
')
fi
echo "Simulator: $simulator"

echo "Building the app…"
xcodebuild -project SwiftChess.xcodeproj -scheme "SwiftChess iOS" \
    -destination "platform=iOS Simulator,id=$simulator" \
    -derivedDataPath "$work/app" \
    CODE_SIGNING_ALLOWED=NO build -quiet

echo "Testing the package…"
rsync -a --delete --exclude .build --exclude .git --exclude SwiftChess.xcodeproj --exclude .swiftpm \
    "$root/" "$work/package/"
cd "$work/package"
xcodebuild -scheme swift-chess-Package \
    -destination "platform=iOS Simulator,id=$simulator" \
    -derivedDataPath "$work/package-build" \
    test
