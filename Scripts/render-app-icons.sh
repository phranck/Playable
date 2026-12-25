#!/usr/bin/env bash
# Render the pictures of the app icons that Playable shows in its settings, on the About page and at sign-in.
# iOS gives an app no access to its compiled alternate icons. Run this after every change to an icon.
#
# Every icon gets the light look of iOS 18, iOS 26 and iOS 27. An app cannot read whether the Home Screen shows dark
# or tinted icons, so there are no pictures for them. The rim of an icon keeps its width at every size, so each size
# that the Home Screen uses has its own picture.
set -euo pipefail

scripts="$(cd "$(dirname "$0")" && pwd)"
icons="$(cd "${1-$scripts/../App/iOS/AppIcons}" && pwd)"
readonly scripts icons catalog="$icons/AppIcons.xcassets"
# The `ictool` that xcrun finds belongs to the asset compiler and cannot export pictures.
composer="$(xcode-select -p)/../Applications/Icon Composer.app/Contents/Executables/ictool"
work="$(mktemp -d)"
readonly composer work
trap 'rm -rf "$work"' EXIT

# Points and scale. `LWAppIconLookMake` names the iPhones behind the Home Screen sizes. 80 points serve the larger
# pictures on the About page and at sign-in.
readonly flat_sizes="60@2 60@3 64@2 64@3 80@3" glass_sizes="60@2 64@2 64@3 68@3 80@3"
# Corner radius of an iOS 18 icon in relation to its side, measured on the icon masks of iOS.
readonly flat_corner=0.2245

rm -rf "$catalog"
mkdir "$catalog"
printf '{\n  "info" : { "author" : "xcode", "version" : 1 }\n}\n' > "$catalog/Contents.json"

for icon in "$icons"/*.icon; do
    name="$(basename "$icon" .icon)"
    # Only the asset compiler creates the flat picture for iOS 18. For an old system it also writes it to a file.
    # Name the icon after the options, or the compiler ignores them.
    mkdir "$work/$name"
    xcrun actool --compile "$work/$name" --app-icon "$name" --standalone-icon-behavior all --target-device iphone \
        --minimum-deployment-target 9.0 --platform iphoneos --output-partial-info-plist "$work/Info.plist" "$icon" >/dev/null
    for design in 18 26 27; do
        sizes="$glass_sizes"
        if [[ $design == 18 ]]; then sizes="$flat_sizes"; fi
        for size in $sizes; do
            points="${size%@*}" scale="${size#*@}"
            set="$catalog/$name-$design-$points.imageset"
            picture="$set/$name@${scale}x.png"
            mkdir -p "$set"
            if [[ $design == 18 ]]; then
                source="$work/$name/${name}1024x1024.png" corner="$flat_corner"
            else
                source="$work/$name-$design-$size.png" corner=0
                "$composer" "$icon" --export-image --output-file "$source" --platform iOS --rendition Default \
                    --width "$points" --height "$points" --scale "$scale" --design-generation "$design" >/dev/null
            fi
            printf '%s\t%s\t%s\t%s\n' "$source" "$((points * scale))" "$corner" "$picture" >> "$work/pictures"
            if [[ -s $set/images ]]; then printf ',\n' >> "$set/images"; fi
            printf '    { "filename" : "%s", "idiom" : "universal", "scale" : "%sx" }' "$(basename "$picture")" "$scale" >> "$set/images"
        done
    done
done
for set in "$catalog"/*.imageset; do
    # Only the Home Screen sizes must match the real icon exactly, so the large pictures may be compressed.
    properties=""
    if [[ $set == *-80.imageset ]]; then properties=$',\n  "properties" : { "compression-type" : "lossy" }'; fi
    printf '{\n  "images" : [\n%s\n  ],\n  "info" : { "author" : "xcode", "version" : 1 }%s\n}\n' "$(<"$set/images")" "$properties" > "$set/Contents.json"
    rm "$set/images"
done
xcrun swift "$scripts/finish-app-icons.swift" < "$work/pictures"
