#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later WITH AdditionRef-Terpoir-AppStore-exception
# Copyright (C) 2026 The Terpoir Authors
# See LICENSING.md for the additional permission under GPLv3 section 7.
#
# Draws the App Store screenshots (ios/StoreScreenshots) on the largest
# iPhone simulator available, which App Store Connect takes for every
# iPhone size, into OUT. Run after ios/scripts/build-core.sh, as the tests
# are (CI: the iOS workflow, run by hand with "screenshots").
#
# Usage: ios/scripts/store-screenshots.sh OUT

set -euo pipefail

out=$(cd "$(dirname "$1")" && pwd)/$(basename "$1")
mkdir -p "$out"
cd "$(dirname "$0")/.."
xcodegen generate --spec project.yml
udid=$(xcrun simctl list devices available --json | python3 -c '
import json, sys
devices = json.load(sys.stdin)["devices"]
print(next(d["udid"] for runtime, ds in sorted(devices.items(), reverse=True)
           if "iOS" in runtime for d in ds if d["name"].endswith("Pro Max")))')
echo "Simulator: $udid"
# The test reads TERPOIR_SCREENSHOTS; xcodebuild passes TEST_RUNNER_* on.
TEST_RUNNER_TERPOIR_SCREENSHOTS="$out" xcodebuild test -project Terpoir.xcodeproj -scheme TerpoirScreenshots \
    -destination "id=$udid" CODE_SIGN_IDENTITY=- 2>&1 \
    | grep -E "Test (Case|Suite)|Executed|error:|TEST (SUCCEEDED|FAILED)"
count=$(find "$out" -name '*.png' | wc -l | tr -d ' ')
if [ "$count" -ne 5 ]; then
    echo "::error::expected 5 screenshots in $out, found $count"
    exit 1
fi
ls -l "$out"
