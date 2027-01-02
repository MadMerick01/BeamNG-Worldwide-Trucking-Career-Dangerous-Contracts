"""The multiplayer server's overview page (site/), published to GitHub Pages."""
import json
import re
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
SITE = ROOT / 'site'


class SiteTest(unittest.TestCase):
    def setUp(self):
        self.html = (SITE / 'index.html').read_text(encoding='utf-8')
        self.stats = json.loads((SITE / 'status.json').read_text(encoding='utf-8'))

    def test_sample_stats_are_marked_and_complete(self):
        s = self.stats
        self.assertEqual(s['version'], 1)
        self.assertIs(s['sample'], True, 'the bundled stats must say they are sample data')
        for key in ('updated', 'server', 'season', 'today', 'players', 'feed', 'leaderboard', 'tour'):
            self.assertIn(key, s)
        for p in s['players']:
            self.assertIn('town', p, 'players are shown by town')
        for t in s['tour']:
            for key in ('name', 'stop', 'tenths', 'km'):
                self.assertIn(key, t)
        self.assertGreater(len(s['feed']), 8, 'enough news to show Show more')
        for key in ('week', 'endsAt', 'prizes', 'tracks', 'lastWeek'):
            self.assertIn(key, s['trials'])
        for t in s['trials']['tracks']:
            for key in ('name', 'type', 'km', 'board'):
                self.assertIn(key, t)

    def test_page_reads_every_field_it_needs(self):
        for field in ('players', 'feed', 'leaderboard', 'tour', 'tenths', 'stop', 'port', 'deliveries', 'earned', 'truckers',
                      'trials', 'endsAt', 'lastWeek', 'paused', 'licence'):
            self.assertIn(field, self.html)
        self.assertIn("statsUrls('MadMerick01/trucking-server-stats'", self.html, 'live stats come from the stats repo')
        self.assertIn("'https://raw.githubusercontent.com/' + repo + '/main/' + file", self.html)
        self.assertIn("file = file || 'status.json'", self.html)
        self.assertIn("'status.json'", self.html, 'with the sample as the fallback')

    def test_past_seasons_show_final_standings_and_records(self):
        self.assertIn('id="past"', self.html)
        self.assertIn('id="past-link" href="#past" hidden', self.html, 'a Past seasons link beside Truckers')
        self.assertGreater(self.html.index('id="past"'), self.html.index('id="join"'), 'the card is at the bottom of the page')
        self.assertIn('<details id="past-fold">', self.html, 'folded up until someone opens it')
        self.assertGreater(self.html.index('id="join"'), self.html.index('id="trials-card"'), 'under the live feed and time trials')
        self.assertNotIn('id="race-title"', self.html, 'the land race is on the map, not in a card of its own')
        side = self.html[self.html.index('id="side-race"'):self.html.index('id="side-tracks"')]
        self.assertIn('id="winners"', side, "the Hall of Fame is in the map's Land race list")
        script = self.html[self.html.rindex('<script>'):]
        for field in ('stats.seasons', 'standings', 'records', 'corps', 'renderPast()'):
            self.assertIn(field, script)
        season = self.stats['seasons'][0]
        for key in ('season', 'ended', 'why', 'truckers', 'standings', 'corps', 'records'):
            self.assertIn(key, season)
        for t in season['standings']:
            self.assertNotIn('key', t, 'names only, never career keys')
            for key in ('place', 'name', 'wealth', 'deliveries', 'km'):
                self.assertIn(key, t)
        for key in ('wealth', 'deliveries', 'km', 'rescues'):
            self.assertIn(key, season['records'])

    def test_server_name_is_shown_without_colour_codes(self):
        script = self.html[self.html.rindex('<script>'):]
        self.assertIn("$('join-name').textContent = plainName(s.server.name)", script)

    def test_player_text_is_never_put_in_as_html(self):
        script = self.html[self.html.rindex('<script>'):]
        self.assertNotIn('innerHTML', script)
        self.assertNotIn('insertAdjacentHTML', script)

    def test_outside_scripts_are_pinned(self):
        for src in re.findall(r'<script src="([^"]+)"', self.html):
            self.assertRegex(src, r'^https://unpkg\.com/[a-z0-9-]+@\d+\.\d+\.\d+/')

    def test_mayday_and_the_radio_are_gone(self):
        script = self.html[self.html.rindex('<script>'):]
        self.assertNotIn('mayday-card', self.html)
        self.assertNotIn('radio-browser.info', self.html)
        self.assertNotIn('stats.mayday', script, 'no Mayday Rescue panel or map circle')
        self.assertIn("e.kind !== 'mayday'", script, 'and no Mayday Rescue news in the feed')

    def test_one_truckers_table_with_tabs(self):
        script = self.html[self.html.rindex('<script>'):]
        tabs = re.findall(r'data-tab="([a-z]+)"', self.html)
        self.assertEqual(tabs, ['wealth', 'tour', 'jobs', 'online'], 'Wealth opens first')
        self.assertIn("var tab = 'wealth'", script)
        for tab in tabs:
            self.assertIn('  ' + tab + ': {', script, 'each tab has its view')
        self.assertIn("history.replaceState(null, '', id === 'wealth'", script, 'a tab shows in the address')
        self.assertIn("addEventListener('hashchange'", script, 'and a link opens it')
        self.assertIn('id="find"', self.html, 'a box to find a trucker')
        self.assertIn("b.hidden = !hasTour()", script, 'World Tour waits for a server that sends it')

    def test_world_tour_matches_the_mod(self):
        script = self.html[self.html.rindex('<script>'):]
        lua = (ROOT / 'mod/earth_freight/lua/ge/extensions/earthFreight')
        route = re.findall(r"\{ '([a-z-]+)', '([^']+)', [-\d.]+, [-\d.]+(, true)? \}", (lua / 'worldTourRoute.lua').read_text(encoding='utf-8'))
        page = re.findall(r"\['([a-z-]+)', '([^']+)'(, true)?\]", script[script.index('var TOUR_STOPS'):script.index('var TOUR_STEPS')])
        self.assertGreater(len(route), 20)
        self.assertEqual(page, route, "the page's checkpoints are the mod's, in order")
        rates = re.search(r'local steps, reward, prize = (\d+), (\d+), (\d+)', (lua / 'worldTour.lua').read_text(encoding='utf-8'))
        self.assertIn('var TOUR_STEPS = %s, TOUR_REWARD = %s, TOUR_PRIZE = %s' % rates.groups(), script, "and the sponsor's rates")

    def test_watch_live_uses_the_relay_and_the_free_embed(self):
        script = self.html[self.html.rindex('<script>'):]
        self.assertIn('id="watch-card"', self.html)
        self.assertIn("stats.live && text(stats.live.url)", script, 'the relay address comes from the server, in the stats')
        self.assertIn("'/watch?id='", script)
        self.assertIn("replace(/^https:/, 'wss:')", script, 'the page is https, so the socket is wss')
        self.assertIn('output=svembed', script, "Google's plain Street View embed, which needs no key")
        self.assertNotIn('maps.googleapis.com', script, 'no Google key on a public page')
        self.assertIn('WATCH_ID.test(text(p.watch))', script, 'only players with a watch id get the button')

    def test_pages_workflow_publishes_the_site(self):
        workflow = (ROOT / '.github' / 'workflows' / 'pages.yml').read_text(encoding='utf-8')
        self.assertIn('path: site', workflow)
        self.assertIn('actions/deploy-pages', workflow)

    def test_the_map_is_drawn_from_its_own_data(self):
        script = self.html[self.html.rindex('<script>'):]
        self.assertNotIn('leaflet', self.html.lower(), 'no Leaflet and no map tiles')
        self.assertNotIn('tile.openstreetmap.org', self.html)
        for name in ('world.json', 'places.json', 'coast.json', 'roads.json'):
            self.assertTrue((SITE / 'map' / name).exists(), name + ' is beside the page')
            self.assertIn("'" + name + "'", script)
        world = json.loads((SITE / 'map' / 'world.json').read_text(encoding='utf-8'))
        self.assertEqual(set(world['objects']), {'land', 'borders', 'lakes', 'states'})
        places = json.loads((SITE / 'map' / 'places.json').read_text(encoding='utf-8'))
        self.assertGreater(len(places), 1000, 'English place names for every level')
        self.assertIn("if (inFolder) MAP_DIR = '../map/'", script, "a guest's folder reads the map one level up")
        self.assertIn('Map data from Natural Earth', self.html)

    def test_the_truckers_table_is_inside_the_map(self):
        where, side = self.html.index('id="mapbox"'), self.html.index('id="side"')
        self.assertLess(where, side)
        self.assertLess(side, self.html.index('id="truckers"'))
        self.assertLess(self.html.index('id="truckers"'), self.html.index('id="map-scale"'), 'the table sits in the side panel')
        for layer in ('players', 'race', 'tour', 'trials', 'live'):
            self.assertIn('data-k="%s"' % layer, self.html, 'each layer can be shown or hidden')
        script = self.html[self.html.rindex('<script>'):]
        self.assertIn('pickTrucker(text(r.name))', script, 'a row finds the trucker on the map')

    def test_the_season_replay_reads_the_servers_history(self):
        script = self.html[self.html.rindex('<script>'):]
        self.assertIn('id="map-replay"', self.html)
        self.assertIn('id="replay-season"', self.html, 'a season picker')
        self.assertIn("statsUrls(STATS_REPO, HISTORY_SAMPLE, 'history.json')", script, 'history.json comes from the stats repo')
        self.assertIn("if (stats.sample !== true) urls = urls.slice(0, 2)", script, 'the sample history only with the sample stats')
        self.assertIn("STATS_REPO = g.stats", script, "a guest's page reads its own server's history")
        self.assertIn("d.corps && typeof d.corps === 'object'", script, 'a day with no corps yet, sent as {}, still counts')
        self.assertIn("$('replay-now').addEventListener('click', replayLive)", script, 'Live goes back to the season now')
        self.assertNotIn('data-lv=', self.html, 'zooming is done with the + and - buttons')
        history = json.loads((SITE / 'history.json').read_text(encoding='utf-8'))
        self.assertIs(history['sample'], True)
        seasons = history['seasons']
        self.assertEqual(seasons[0]['season'], self.stats['season']['number'], 'the season now comes first')
        self.assertGreater(len(seasons), 1, 'and a past season to pick')
        for season in seasons:
            for day in season['days']:
                self.assertIsInstance(day['day'], int)
                for corp in day['corps']:
                    self.assertIn('owner', corp)
                    self.assertIn('land', corp)
                    for circle in corp['circles']:
                        self.assertEqual(len(circle), 4, 'latitude, longitude, km and town')

    def test_tracks_that_say_where_they_are_go_on_the_map(self):
        placed = [t for t in self.stats['trials']['tracks'] if 'latitude' in t and 'longitude' in t]
        self.assertTrue(placed, 'the sample has tracks with a place')
        script = self.html[self.html.rindex('<script>'):]
        self.assertIn('s.trials.tracks : []).filter(validPoint)', script)

    def test_world_tour_places_match_the_mod(self):
        script = self.html[self.html.rindex('<script>'):]
        lua = (ROOT / 'mod/earth_freight/lua/ge/extensions/earthFreight/worldTourRoute.lua').read_text(encoding='utf-8')
        route = {i: (float(a), float(b)) for i, a, b in re.findall(r"\{ '([a-z-]+)', '[^']+', ([-\d.]+), ([-\d.]+)", lua)}
        block = script[script.index('var TOUR_PLACES'):script.index('var TOUR_ROUTE')]
        page = {i.strip("'"): (float(a), float(b)) for i, a, b in re.findall(r"('?[a-z-]+'?): \[([-\d.]+), ([-\d.]+)\]", block)}
        self.assertEqual(page, route, "the map's checkpoints are where the mod puts them")


if __name__ == '__main__':
    unittest.main()

    def test_guest_servers_get_their_own_page_with_madmerick_kept(self):
        script = self.html[self.html.rindex('<script>'):]
        self.assertIn('hammerlane: {', script)
        self.assertIn("statsUrls(g.stats", script, "a guest's page reads its own server's stats")
        self.assertTrue((SITE / 'hammerlane' / 'logo.jpg').exists())
        self.assertTrue((SITE / 'hammerlane' / 'background.jpg').exists(), "HammerLane's page photo is there")
        self.assertIn("classList.add('photo')", script, "a guest's photo goes behind the whole page")
        self.assertIn('ko-fi.com/madmerick', self.html, 'every page keeps the coffee button')
        self.assertIn('!(GUEST && s.sample === true)', script, "the sample never shows MadMerick's name on a guest page")
        workflow = (ROOT / '.github' / 'workflows' / 'pages.yml').read_text(encoding='utf-8')
        self.assertIn('cp site/index.html "$d/index.html"', workflow, "each guest's folder gets the page")
