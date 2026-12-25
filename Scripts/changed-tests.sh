#!/usr/bin/env bash
#
#  changed-tests.sh
#  Reads changed paths, one per line, and prints which tests they need: `mac`, `iphone`, both or nothing.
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
        App/iOS/AppIcons/* | App/macOS/Swift/About/Resources/*) mac=mac iphone=iphone ;;
        App/iOS/* | App/LiveActivity/* | App/Tests/iOS/*) iphone=iphone ;;
        # The About window of the Mac app shows the notices.
        App/macOS/* | App/Tests/macOS/* | THIRD-PARTY-NOTICES.md) mac=mac ;;
        App/* | Scripts/*) mac=mac iphone=iphone ;;
        # Texts, design files, the book bindings and settings for other tools are in no app.
        *.md | ReleaseNotes/* | Screenshots/* | Ressources/* | icon.png | screenshot1.png) ;;
        Catalog/* | .github/* | .claude/* | .pi/* | .serena/* | .gitignore) ;;
        # An unknown path may hold code, so it must not pass without tests.
        *) mac=mac iphone=iphone ;;
    esac
done

echo "$mac${mac:+${iphone:+ }}$iphone"
