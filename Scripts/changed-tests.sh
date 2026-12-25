#!/usr/bin/env bash
#
#  changed-tests.sh
#  Reads changed paths, one per line, and prints which tests they need as a JSON
#  list of `mac` and `iphone`. The workflow starts one Mac runner for each entry.
#
#      git -c core.quotePath=false diff --name-only --no-renames main | Scripts/changed-tests.sh
#
#  Copyright © 2026 LAYERED. All rights reserved.
#

set -euo pipefail

mac='' iphone=''
while IFS= read -r path; do
    case $path in
        # Each app contains a few files from the folder of the other one.
        App/iOS/AppIcons/* | App/macOS/Swift/About/Resources/*) mac=1 iphone=1 ;;
        App/iOS/* | App/LiveActivity/* | App/Tests/iOS/*) iphone=1 ;;
        # The About window of the Mac app shows the notices.
        App/macOS/* | App/Tests/macOS/* | THIRD-PARTY-NOTICES.md) mac=1 ;;
        App/* | Scripts/* | .github/workflows/checks.yml) mac=1 iphone=1 ;;
        # Documents, design files, the book bindings and settings for other tools are in no app.
        *.md | Documents/* | ReleaseNotes/* | Screenshots/* | Ressources/* | Playable-iPhone/* | icon.png | screenshot1.png) ;;
        Catalog/* | .github/* | .claude/* | .pi/* | .serena/* | .gitignore) ;;
        # An unknown path may hold code, so it must not pass without tests.
        *) mac=1 iphone=1 ;;
    esac
done

echo "[${mac:+\"mac\"}${mac:+${iphone:+,}}${iphone:+\"iphone\"}]"
