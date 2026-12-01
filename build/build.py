#!/usr/bin/env python3
"""Builds the single-file release app: app/rgf21.cmd with every pack in packs/ embedded (base64), so it
runs offline with no server. Output: release/rgf21.cmd (+ .sha256). Usage: python3 build/build.py"""
import base64, hashlib, os, re, sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
PACKS = {
    'FreeEngine': 'free/engine.ps1', 'FreeUiBench': 'free/ui-bench.ps1', 'FreeUiNet': 'free/ui-net.ps1',
    'PremiumEngine': 'premium/engine.ps1', 'PremiumUi': 'premium/ui.ps1', 'PremiumTweaks': 'premium/tweaks.json',
}
MARK = '# @@RGF21-PACKS@@'

def main():
    src = open(os.path.join(ROOT, 'app', 'rgf21.cmd'), 'rb').read().decode('ascii')
    if src.count(MARK) != 1: sys.exit('app/rgf21.cmd must contain the pack marker exactly once')
    version = re.search(r"^\$AppVersion = '([0-9.]+)'", src, re.M).group(1)
    lines = ['# Embedded by build/build.py from packs/ (RGF21 ' + version + '). Edit the files in packs/, not this.',
             '$script:LocalPackData = @{']
    for key, rel in PACKS.items():
        text = open(os.path.join(ROOT, 'packs', rel), 'rb').read().decode('utf-8').replace('\r\n', '\n')
        if rel.endswith('.json'): __import__('json').loads(text)   # must be valid JSON
        lines.append("    %s = '%s'" % (key, base64.b64encode(text.encode('utf-8')).decode('ascii')))
    lines.append('}')
    out = src.replace(MARK, '\r\n'.join(lines))
    os.makedirs(os.path.join(ROOT, 'release'), exist_ok=True)
    path = os.path.join(ROOT, 'release', 'rgf21.cmd')
    open(path, 'wb').write(out.encode('ascii'))
    sha = hashlib.sha256(out.encode('ascii')).hexdigest()
    open(path + '.sha256', 'w').write(sha + '  rgf21.cmd\n')
    print('built release/rgf21.cmd', version, len(out), 'bytes, sha256', sha)

if __name__ == '__main__':
    main()
