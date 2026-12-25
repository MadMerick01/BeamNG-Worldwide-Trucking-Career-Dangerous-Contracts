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
        lua = lua[:lua.index('M.AIRCRAFT = {')]      # the Aircraft yard's are our own, not the game's
        stock = re.findall(r"  \{ model = '([^']+)', key = '([^']+)', name = '[^']+', price = (\d+)", lua)
        self.assertEqual(len(stock), 90)
        self.assertEqual(len({(m, k) for m, k, _ in stock}), 90)
        for model, key, price in stock:
            with self.subTest(model=model, key=key):
                base = f'/vehicles/{model}/{key}'
                configs = catalogue['models'][model]['configs']
                entry = next(c for c in configs if c['key'] == key)
                self.assertTrue(entry['readable'] and entry['parts'])
                self.assertEqual(entry['source'], 'BeamNG - Official')
                self.assertEqual(entry['path'], base + '.pc')
                self.assertEqual(entry['preview'], base + '.jpg')
                self.assertEqual(entry['price'], int(price), "the game's own price")
