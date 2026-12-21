"""Keep the selected dealership variants paired with the actual game previews."""
import json
import re
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
MOD = ROOT / 'mod/earth_freight'


class YardCatalogueTest(unittest.TestCase):
    def test_stock_matches_export(self):
        catalogue = json.loads((ROOT / 'docs/earth_freight_vehicle_catalogue.json').read_text(encoding='utf-8'))
        lua = (MOD / 'lua/ge/extensions/earthFreight/carYard.lua').read_text(encoding='utf-8')
        stock = re.findall(r"  \{ model = '([^']+)', key = '([^']+)', name = '[^']+', price = (\d+)", lua)
        self.assertEqual(len(stock), 39)
        self.assertEqual(len({(m, k) for m, k, _ in stock}), 39)
        for model, key, price in stock:
            with self.subTest(model=model, key=key):
                base = f'/vehicles/{model}/{key}'
                if key == 'earth_freight_base_6x4':
                    folder = MOD / 'vehicles' / model
                    for extension in ('.pc', '.jpg'):
                        self.assertTrue((folder / (key + extension)).is_file())
                    info = json.loads((folder / f'info_{key}.json').read_text())
                    self.assertEqual(info['Value'], int(price))
                    continue
                configs = catalogue['models'][model]['configs']
                entry = next(c for c in configs if c['key'] == key)
                self.assertTrue(entry['readable'] and entry['parts'])
                self.assertEqual(entry['source'], 'BeamNG - Official')
                self.assertEqual(entry['path'], base + '.pc')
                self.assertEqual(entry['preview'], base + '.jpg')
