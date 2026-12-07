#!/usr/bin/env python3
"""Create a clean, reviewable source export and optional development app zip."""
from pathlib import Path
import ipaddress
import plistlib
import re
import shutil
import subprocess
import zipfile

root = Path(__file__).resolve().parent.parent
version = plistlib.loads((root / 'Sources/Info.plist').read_bytes())['CFBundleShortVersionString']
dist = root / 'dist'
stage = dist / 'exit-monitor-source'
dist.mkdir(exist_ok=True)
if stage.exists():
    shutil.rmtree(stage)
stage.mkdir()
files = ['Package.swift', 'README.md', 'README.en.md', 'LICENSE', 'CONTRIBUTING.md', '.gitignore']
folders = ['Sources', 'Tests', 'Examples', 'scripts', 'docs', '.github']
for name in files:
    shutil.copy2(root / name, stage / name)
for name in folders:
    shutil.copytree(root / name, stage / name, ignore=shutil.ignore_patterns('.DS_Store', '__pycache__', '*.pyc', '*.local.json'))

# This workspace also contains historical personal builds. The export is a
# whitelist, and text examples must not carry a real public IP or home path.
for path in stage.rglob('*'):
    if not path.is_file() or path.suffix.lower() == '.png':
        continue
    text = path.read_text(encoding='utf-8')
    if re.search(r'/Users/[A-Za-z0-9_.-]+/', text):
        raise SystemExit(f'Personal home path in export: {path.relative_to(stage)}')
    for value in re.findall(r'(?<![\w.])(?:\d{1,3}\.){3}\d{1,3}(?![\w.])', text):
        try:
            address = ipaddress.ip_address(value)
        except ValueError:
            continue
        if address.is_global:
            raise SystemExit(f'Replace real public IP in {path.relative_to(stage)} with a documentation address')

archive = dist / f'exit-monitor-{version}-source.zip'
with zipfile.ZipFile(archive, 'w', compression=zipfile.ZIP_DEFLATED) as output:
    for path in sorted(stage.rglob('*')):
        if path.is_file():
            output.write(path, Path('exit-monitor') / path.relative_to(stage))
print(archive)
app = root / 'build/Exit Monitor.app'
if app.exists():
    binary = app / 'Contents/MacOS/ExitMonitor'
    arches = subprocess.check_output(['xcrun', 'lipo', '-archs', str(binary)], text=True).split()
    suffix = 'universal' if {'arm64', 'x86_64'} <= set(arches) else '-'.join(arches)
    app_archive = dist / f'exit-monitor-{version}-macos-{suffix}-development.zip'
    subprocess.run(['/usr/bin/ditto', '-c', '-k', '--norsrc', '--keepParent', str(app), str(app_archive)], check=True)
    print(app_archive)
