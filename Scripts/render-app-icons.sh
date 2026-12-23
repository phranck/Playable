#!/usr/bin/env bash
# Render the pictures of the app icons that Playable shows in its settings, on the About page and at sign-in.
# iOS gives an app no access to its compiled alternate icons. Run this after every change to an icon.
set -euo pipefail

readonly icons="${1-$(cd "$(dirname "$0")/.." && pwd)/App/iOS/AppIcons}"
# The About page shows the largest picture, 80 points wide on a threefold display.
readonly points=80 scale=3
# The `ictool` that xcrun finds belongs to the asset compiler and cannot export pictures.
composer="$(xcode-select -p)/../Applications/Icon Composer.app/Contents/Executables/ictool"
readonly composer

for icon in "$icons"/*.icon; do
    name="$(basename "$icon" .icon)"
    pictures="$icons/AppIcons.xcassets/$name-Preview.imageset"
    mkdir -p "$pictures"
    for rendition in Default Dark; do
        "$composer" "$icon" --export-image --output-file "$pictures/$rendition.png" \
            --platform iOS --rendition "$rendition" --width "$points" --height "$points" --scale "$scale" >/dev/null
    done
    cat > "$pictures/Contents.json" <<JSON
{
  "images" : [
    { "filename" : "Default.png", "idiom" : "universal", "scale" : "${scale}x" },
    {
      "appearances" : [ { "appearance" : "luminosity", "value" : "dark" } ],
      "filename" : "Dark.png", "idiom" : "universal", "scale" : "${scale}x"
    }
  ],
  "info" : { "author" : "xcode", "version" : 1 }
}
JSON
done
