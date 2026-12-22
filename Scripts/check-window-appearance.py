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
commands = [line for line in log.splitlines()
            if '/usr/bin/clang ' in line and ' -o ' in line
            and line.endswith('/Debug/Podlive.app/Contents/MacOS/Podlive')]
if not commands:
    sys.exit('The build log does not contain the Debug app link command.')
arguments = shlex.split(commands[-1])
index = arguments.index('-filelist')
objects = pathlib.Path(arguments[index + 1]).read_text().splitlines()
arguments[index:index + 2] = [path for path in objects if not path.endswith('/main.o')]
for flag in ['-object_path_lto', '-dependency_info']:
    if flag in arguments:
        index = arguments.index(flag)
        del arguments[index - 1:index + 3]
if '-no_adhoc_codesign' in arguments:
    index = arguments.index('-no_adhoc_codesign')
    del arguments[index - 1:index + 1]

with tempfile.TemporaryDirectory(prefix='podlive-toolbar-check-') as temporary:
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
