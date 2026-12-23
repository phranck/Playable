#!/usr/bin/env python3
"""Takes the raw pictures for the App Store, one window at a time.

What it does, in order: builds the Debug app, makes a copy of it that carries its own bundle identifier,
runs that copy once per appearance, and takes a picture of every window the app announces.

The copy is what makes this safe to run whilst Playable is open. Two instances of the same identifier
share one sandbox container, and Parse holds the local store inside it locked, so the second instance
gets no podcasts and photographs an empty grid. The copy carries the identifier of Playable Test, because
an app reaches the staging server with no other one. Playable Test itself therefore has to be closed.

    python3 Scripts/screenshots/capture.py

Pictures land in Screenshots/raw. Nothing else on the machine is touched: the copy lives in a temporary
folder, and the settings it runs with are launch arguments rather than anything written to disk.
"""

import json
import os
import plistlib
import shutil
import signal
import subprocess
import sys
import time
from pathlib import Path

PROJECT = Path(__file__).resolve().parents[2]
RAW = PROJECT / "Screenshots" / "raw"
STAGING = Path("/tmp/playable-shot-app")

SHOT_IDENTIFIER = "work.layered.playable-mac.staging"
CONFIGURATION = PROJECT / "Config" / "Staging" / "Parse.plist"

# One run per appearance. The keys are the app's own settings, handed over as launch arguments so the
# run reads them without writing anything into the settings phranck uses.
RUNS = [
    ("light", ["-LWAppearanceMode", "0", "-DesaturateWhenWindowIsInactive", "YES", "-ChannelFilterCriteria", "0"]),
    ("dark", ["-LWAppearanceMode", "1", "-DesaturateWhenWindowIsInactive", "NO", "-ChannelFilterCriteria", "0"]),
]


def build() -> Path:
    """Builds the Debug app and answers where it landed."""
    subprocess.run([
        "xcodebuild", "-project", str(PROJECT / "App" / "Playable.xcodeproj"),
        "-scheme", "PlayableMac", "-configuration", "Debug",
        "EXCLUDED_SOURCE_FILE_NAMES=Parse.plist", "build",
    ], check=True, capture_output=True)

    settings = subprocess.run([
        "xcodebuild", "-project", str(PROJECT / "App" / "Playable.xcodeproj"),
        "-scheme", "PlayableMac", "-configuration", "Debug", "-showBuildSettings", "-json",
    ], check=True, capture_output=True, text=True).stdout

    for entry in json.loads(settings):
        values = entry["buildSettings"]
        if "BUILT_PRODUCTS_DIR" in values:
            return Path(values["BUILT_PRODUCTS_DIR"]) / values["FULL_PRODUCT_NAME"]

    raise SystemExit("the build settings name no product")


def stage(app: Path) -> Path:
    """Copies the app and gives the copy the identifier and the server of Playable Test."""
    shutil.rmtree(STAGING, ignore_errors=True)
    STAGING.mkdir(parents=True)

    copy = STAGING / app.name
    shutil.copytree(app, copy, symlinks=True)

    info_path = copy / "Contents" / "Info.plist"
    info = plistlib.loads(info_path.read_bytes())
    info["CFBundleIdentifier"] = SHOT_IDENTIFIER
    info_path.write_bytes(plistlib.dumps(info))
    shutil.copyfile(CONFIGURATION, copy / "Contents" / "Resources" / "Parse.plist")

    # Changing anything inside a bundle breaks its signature, and a sandboxed app with a broken one
    # cannot start. Signing it to itself is enough for a local run.
    subprocess.run(["codesign", "--force", "--deep", "--sign", "-", str(copy)], check=True, capture_output=True)

    return copy / "Contents" / "MacOS" / "Playable"


def capture(binary: Path, prefix: str, arguments: list[str]) -> list[str]:
    """Runs one pass and takes a picture each time the app says a window is ready."""
    RAW.mkdir(parents=True, exist_ok=True)

    process = subprocess.Popen(
        [str(binary), "-LWCaptureShots", "YES", "-LWShotPrefix", prefix] + arguments,
        stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, text=True, bufsize=1,
    )

    taken = []
    for line in process.stdout:
        if line.startswith("LWSHOT-INFO"):
            print("   ", line.strip())
            continue

        if not line.startswith("LWSHOT "):
            continue

        _, state, window = line.split()
        time.sleep(0.8)

        target = RAW / f"{state}.png"
        # -l takes one window by its number, -o leaves the shadow off, because the store picture draws
        # its own. What comes out carries the real material behind the window.
        subprocess.run(["screencapture", "-x", "-o", "-l", window, str(target)], check=False)
        taken.append(state if target.exists() else f"{state} MISSED")

        os.kill(process.pid, signal.SIGUSR1)

    process.wait()
    return taken


def main() -> None:
    running = subprocess.run(["pgrep", "-f", "/Applications/Playable Test.app/"], capture_output=True, text=True)
    if running.stdout.strip():
        raise SystemExit("Playable Test is running and shares its data with the copy. Quit it, then run this again.")

    print("building")
    app = build()

    print("staging a copy as", SHOT_IDENTIFIER)
    binary = stage(app)

    for prefix, arguments in RUNS:
        print("capturing", prefix)
        taken = capture(binary, prefix, arguments)
        print("   ", ", ".join(taken) if taken else "nothing")

    shutil.rmtree(STAGING, ignore_errors=True)
    print("raw pictures in", RAW)


if __name__ == "__main__":
    main()
