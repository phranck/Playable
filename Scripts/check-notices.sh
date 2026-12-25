#!/usr/bin/env bash
#
#  check-notices.sh
#  Keeps the credits in step with the AirplayKit release this app links.
#  Its `NOTICE` lists the dependencies credited in `THIRD-PARTY-NOTICES.md`.
#
#  This keeps a reviewed copy of that package's NOTICE. For a local package it
#  compares the file directly. For an SPM release it binds that copy to the
#  exact resolved version and revision, so an upgrade requires another review.
#
#  Nothing is derived from the notice automatically, because it is prose written
#  for a person and a parser would answer changes in wording as though they were
#  changes in what ships.
#
#      Scripts/check-notices.sh
#      AIRPLAYKIT_CHECKOUT=/path/to/clone Scripts/check-notices.sh --update
#
#  Copyright © 2026 LAYERED. All rights reserved.
#

set -euo pipefail

# Resolve paths from the script so callers can run the check from any directory.
REPOSITORY_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
readonly REPOSITORY_ROOT
readonly PROJECT_FILE="${REPOSITORY_ROOT}/App/Playable.xcodeproj/project.pbxproj"
readonly REFERENCE_NOTICE="${REPOSITORY_ROOT}/Scripts/airplaykit-notice.txt"
readonly RESOLVED_FILE="${REPOSITORY_ROOT}/App/Playable.xcodeproj/project.xcworkspace/xcshareddata/swiftpm/Package.resolved"
readonly RELEASE_FILE="${REPOSITORY_ROOT}/Scripts/airplaykit-release.json"

# A local development reference can compare the package's NOTICE directly.
# The project's own local packages, such as Shared/Books, are not AirplayKit.
relative_path="$(sed -n 's/^[[:space:]]*relativePath = "\{0,1\}\([^";]*AirplayKit\)"\{0,1\};$/\1/p' "${PROJECT_FILE}" | head -1)"

if [ -n "${relative_path}" ]; then
    package_notice="${REPOSITORY_ROOT}/App/${relative_path}/NOTICE"

    if [ ! -f "${package_notice}" ]; then
        echo "AirplayKit carries no NOTICE at ${package_notice}." >&2
        exit 1
    fi

    if [ "${1:-}" = "--update" ]; then
        cp "${package_notice}" "${REFERENCE_NOTICE}"
        echo "Took ${package_notice} as the reference. Commit it with the notices it answers for."
        exit 0
    fi

    if diff -u "${REFERENCE_NOTICE}" "${package_notice}"; then
        echo "Notices: AirplayKit says what it said when THIRD-PARTY-NOTICES.md was last read against it."
        exit 0
    fi

    echo "AirplayKit's NOTICE changed; review THIRD-PARTY-NOTICES.md and run --update." >&2
    exit 1
fi

# Check the same package source before reading or replacing the review record.
python3 - "${1:-}" "${PROJECT_FILE}" "${RESOLVED_FILE}" "${RELEASE_FILE}" "${REFERENCE_NOTICE}" <<'PY'
import hashlib
import json
import os
import subprocess
import sys
from pathlib import Path

# SwiftPM identifies this GitHub repository by its lowercase name.
PACKAGE_URL = "https://github.com/phranck/AirplayKit.git"
PACKAGE_IDENTITY = Path(PACKAGE_URL).stem.lower()

# Only `--update` can replace the review files. The default check is read-only.
mode, *paths = sys.argv[1:]
project, resolved, release_file, notice_file = map(Path, paths)
pins = json.loads(resolved.read_text())["pins"]
# A different repository can have the same SwiftPM identity.
pin = next((pin for pin in pins if pin["identity"] == PACKAGE_IDENTITY), None)
if not pin or pin.get("location") != PACKAGE_URL or pin.get("kind") != "remoteSourceControl":
    raise SystemExit(f"Package.resolved must pin {PACKAGE_IDENTITY} from {PACKAGE_URL}.")
# A branch or revision alone cannot identify the release tag for `--update`.
version, revision = pin["state"].get("version"), pin["state"].get("revision")
if not version or not revision:
    raise SystemExit("Package.resolved must specify the AirplayKit version and revision.")

# Use the repository URL because the display name in an Xcode comment does not select the source.
objects = json.loads(subprocess.check_output(["plutil", "-extract", "objects", "json", "-o", "-", str(project)]))
package = next((obj for obj in objects.values()
                if obj.get("isa") == "XCRemoteSwiftPackageReference" and obj.get("repositoryURL") == PACKAGE_URL), None)
if not package or package.get("requirement") != {"kind": "exactVersion", "version": version}:
    raise SystemExit(f"The Xcode project must pin {PACKAGE_URL} at exactly {version}.")

if mode == "--update":
    # An explicit clone supplies the tag. A regular check needs no checkout.
    checkout = os.environ.get("AIRPLAYKIT_CHECKOUT")
    if not checkout or not (Path(checkout) / ".git").is_dir():
        raise SystemExit("Set AIRPLAYKIT_CHECKOUT to a local clone of the tagged package for --update.")
    tag_revision = subprocess.check_output(
        ["git", "-C", checkout, "rev-parse", f"refs/tags/v{version}^{{commit}}"], text=True
    ).strip()
    if tag_revision != revision:
        raise SystemExit(f"v{version} points to {tag_revision}, but SPM resolved {revision}")
    notice = subprocess.check_output(["git", "-C", checkout, "show", f"{revision}:NOTICE"])
    notice_file.write_bytes(notice)
    release_file.write_text(json.dumps({
        "version": version,
        "revision": revision,
        "noticeSHA256": hashlib.sha256(notice).hexdigest(),
    }, indent=2) + "\n")
    print(f"Recorded AirplayKit v{version} ({revision}) and its NOTICE for review.")
    sys.exit(0)

release = json.loads(release_file.read_text())
if version != release["version"] or revision != release["revision"]:
    raise SystemExit("AirplayKit's resolved version or revision differs from the reviewed NOTICE release.")
if hashlib.sha256(notice_file.read_bytes()).hexdigest() != release["noticeSHA256"]:
    raise SystemExit("The reviewed AirplayKit NOTICE copy changed without a release review.")
print(f'Notices: reviewed AirplayKit v{release["version"]} '
      f'({release["revision"][:12]}) is pinned in Xcode and Package.resolved.')
PY
