#!/usr/bin/env bash
#
#  check-book-symbols.sh
#  Checks which names the C code of the books gives to the app that links it.
#  A function called `close` or `write` would replace the one of the system in
#  the whole app without any message. So all names carry a prefix of their own:
#  `book_` in our renderer, `plutovg_` and `PVG_FT_` in PlutoVG, which contains
#  parts of FreeType and stb.
#
#  It reads the objects of the last build of the package:
#
#      Scripts/check-book-symbols.sh .build/books
#
#  Copyright © 2026 LAYERED. All rights reserved.
#

set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
products="$(swift build --package-path "$root/App/Shared/Books" --scratch-path "$1" --show-bin-path)"

# Print the names an object defines for others, without the underscore of the platform.
exported() {
    nm -gUj "$1" | sed 's/^_//' | sort -u
}

# Stop when an object defines a name without its prefix, or nothing at all.
check() {
    local object="$products/$1" prefix="$2" names foreign
    names="$(exported "$object")"
    if [[ -z $names ]]; then
        echo "error: $object defines no names, so nothing was checked." >&2
        return 1
    fi
    foreign="$(grep -Ev "^($prefix)" <<<"$names" || true)"
    if [[ -n $foreign ]]; then
        echo "error: $1 defines names without the prefix $prefix:" >&2
        echo "$foreign" >&2
        return 1
    fi
}

check Books.o 'book_'
check PlutoVG.o 'plutovg_|PVG_FT_'
echo "Books: every name of the renderer carries its prefix."
