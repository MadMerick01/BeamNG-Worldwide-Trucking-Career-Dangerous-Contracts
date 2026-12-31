#!/usr/bin/env python3
"""Builds a Merick 500 test ZIP for MadMerick: the bike as the mod ships it, plus the ride logger, which the released
game leaves out. In the ZIP the bike loads merick500Logger and numpad 5 starts and stops a ride log.

    python tools/merick500/make_test_zip.py /path/to/merick500-test-15.zip
"""
import json
import re
import sys
import zipfile
from pathlib import Path

REPO = Path(__file__).resolve().parents[2]
MOD = REPO / 'mod' / 'earth_freight'
LOGGER = Path(__file__).resolve().parent / 'logger'
PARTS = ['vehicles/merick500', 'art/sound/merick500', 'art/sound/blends/merick500_engine.sfxBlend2D.json',
         'art/sound/blends/merick500_exhaust.sfxBlend2D.json', 'ui/modules/apps/Merick500Rider']
ACTION = ('"mx_log"        :{"order": 0.07, "onDown":"local c = controller.getController(\'merick500Logger\') '
          'if c then c.toggle() end", "title":"Merick 500: ride logger (test build)", '
          '"desc":"Start or stop a ride log in merick500_logs in the user folder"}')


def with_logger(name, text):
    """The released file, changed to carry the logger."""
    if name == 'vehicles/merick500/merick500.jbeam':
        data = json.loads(text)
        data['merick500']['controller'].append(['merick500Logger', {}])
        return json.dumps(data, indent=1)
    if name == 'vehicles/merick500/input_actions_merick500.json':
        return re.sub(r'\}\s*\n\}\s*$', '},\n' + ACTION + '\n}\n', text)
    if name == 'vehicles/merick500/inputmaps/keyboard.json':
        data = json.loads(text)
        data['bindings'].append({'action': 'mx_log', 'control': 'numpad5'})
        return json.dumps(data, indent=2)
    return None


def files():
    for part in PARTS:
        path = MOD / part
        for f in sorted([path] if path.is_file() else path.rglob('*')):
            if f.is_file():
                yield f.relative_to(MOD).as_posix(), f


def build(out):
    with zipfile.ZipFile(out, 'w', zipfile.ZIP_DEFLATED) as z:
        for name, f in files():
            changed = with_logger(name, f.read_text()) if f.suffix in ('.jbeam', '.json') else None
            if changed is None:
                z.write(f, name)
            else:
                z.writestr(name, changed)
        z.write(LOGGER / 'merick500Logger.lua', 'vehicles/merick500/lua/controller/merick500Logger.lua')
        z.write(LOGGER / 'merick500Log.lua', 'lua/ge/extensions/merick500Log.lua')
    return out


if __name__ == '__main__':
    if len(sys.argv) != 2:
        sys.exit(__doc__)
    print(build(Path(sys.argv[1])))
