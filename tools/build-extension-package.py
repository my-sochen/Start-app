#!/usr/bin/env python3
"""Builds the store package of the Edge extension: manifest without the local test key, with icons and a version,
zipped to out/start-app-site-bridge-<version>.zip. Usage: build-extension-package.py [version]. Publishes nothing."""
import json, sys, zipfile, pathlib
root = pathlib.Path(__file__).resolve().parent.parent
src = root / 'extension' / 'edge'
version = sys.argv[1] if len(sys.argv) > 1 else json.loads((src / 'manifest.json').read_text('utf-8'))['version']
m = json.loads((src / 'manifest.json').read_text('utf-8'))
m.pop('key', None)            # the store assigns the extension ID; a test key must not ship
m['version'] = version
m['icons'] = {'128': 'icon-128.png'}
m['action'] = {'default_icon': {'128': 'icon-128.png'}}
out = root / 'out'; out.mkdir(exist_ok=True)
target = out / f'start-app-site-bridge-{version}.zip'
with zipfile.ZipFile(target, 'w', zipfile.ZIP_DEFLATED) as z:
    z.writestr('manifest.json', json.dumps(m, indent=2, ensure_ascii=False))
    z.write(src / 'background.js', 'background.js')
    z.write(src / 'store' / 'icon-128.png', 'icon-128.png')
print(target)
