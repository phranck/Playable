"""Run isolated AppKit regression checks using a fresh xcodebuild Debug log.

Usage: python3 Scripts/check-window-appearance.py /path/to/debug-build.log
The log must include the app's link command (Ld), not just an up-to-date build.
No app delegate is run and no user or backend data is accessed.
"""

import pathlib
import shlex
import subprocess
import sys
import tempfile

project = pathlib.Path(__file__).resolve().parents[1]
# The standalone check needs the same Objective-C headers as the Mac target.
mac_sources = project / 'App/macOS/Objective-C'
log = pathlib.Path(sys.argv[1]).read_text()
# The Debug build links the app objects into this executable or its companion library.
app_binary = '/Debug/Playable.app/Contents/MacOS/Playable'
for line in reversed(log.splitlines()):
    if '/usr/bin/clang ' not in line or ' -o ' not in line or ' -filelist ' not in line:
        continue
    # Inspect the output argument because the launcher also names the library as an input.
    arguments = shlex.split(line)
    if not arguments[arguments.index('-o') + 1].endswith((app_binary, app_binary + '.debug.dylib')):
        continue
    # The launcher passes `-filelist` through `-Xlinker` and has no app object list.
    index = arguments.index('-filelist')
    if arguments[index + 1] == '-Xlinker':
        continue
    # Only the app list contains the entry point that the check replaces.
    objects = pathlib.Path(arguments[index + 1]).read_text().splitlines()
    # Keep every other object, including the package dependencies.
    main_object = next((path for path in objects if pathlib.Path(path).name == 'main.o'), None)
    if main_object:
        objects.remove(main_object)
        arguments[index:index + 2] = objects
        break
else:
    sys.exit('The build log does not contain a Debug link command with the Playable app objects.')

# The check is an executable with its own `main`, even when the app links as a library.
if '-dynamiclib' in arguments:
    arguments.remove('-dynamiclib')
if '-install_name' in arguments:
    index = arguments.index('-install_name')
    del arguments[index:index + 2]

# Each linker option and each of its values has its own `-Xlinker` prefix.
# Drop the Debug entry point alias and keep all linker writes out of the app build.
for flag, value_count in [('-alias', 2), ('-object_path_lto', 1), ('-dependency_info', 1), ('-no_adhoc_codesign', 0)]:
    if flag in arguments:
        index = arguments.index(flag)
        del arguments[index - 1:index + 1 + 2 * value_count]

with tempfile.TemporaryDirectory(prefix='playable-toolbar-check-') as temporary:
    directory = pathlib.Path(temporary)
    executable = directory / 'check'
    object_file = directory / 'check.o'
    subprocess.run(['xcrun', 'clang', '-mmacosx-version-min=15.0', '-fobjc-arc', '-fmodules',
                    '-I', str(project / 'App/Shared/Catalog'),
                    '-I', str(mac_sources),
                    '-I', str(mac_sources / 'Categories/Appkit'),
                    '-I', str(mac_sources / 'Classes/LWToolbarActionButton'),
                    '-c', str(project / 'App/Tests/macOS/WindowAppearanceCheck.m'), '-o', str(object_file)], check=True)
    arguments[arguments.index('-o') + 1] = str(executable)
    arguments.append(str(object_file))
    subprocess.run(arguments, check=True)
    subprocess.run([str(executable)], check=True)
