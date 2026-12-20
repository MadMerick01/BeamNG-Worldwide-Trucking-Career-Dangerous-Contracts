"""The API lookup tool reads the gzipped 0.41 dump and the older 0.39 one."""
import unittest

from tools import api_lookup


class ApiLookupTest(unittest.TestCase):
    def test_latest_dump_lists_earth_api_and_the_calls_the_mod_makes(self):
        found = api_lookup.tables(api_lookup.dump_file(api_lookup.LATEST, 'json'))
        earth = found['extensions.beamngEarth_api']
        for name in ('version', 'has', 'pose', 'toGeo', 'toGame', 'gpsSetRoute', 'places', 'speedLimit', 'towns'):
            self.assertIn(name, earth)
        self.assertIn('getServerVehicleID', found['extensions.MPVehicleGE'])

    def test_older_dump_still_reads(self):
        found = api_lookup.tables(api_lookup.dump_file('0.39', 'json'))
        self.assertIn('spawnNewVehicle', found['_G.extensions.core_vehicles'])

    def test_flat_text_dump_has_fields_too(self):
        lines = list(api_lookup.paths(api_lookup.dump_file(api_lookup.LATEST, 'txt')))
        self.assertIn('extensions.beamngEarth_api.SPEED_ROAD_M : number', lines)


if __name__ == '__main__':
    unittest.main()
