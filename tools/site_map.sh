#!/usr/bin/env bash
# Rebuilds the server page's map data in site/map/ from Natural Earth's open data (public domain).
# Needs Node.js (for mapshaper) and Python 3. Run from the repo root: bash tools/site_map.sh
set -euo pipefail
work=$(mktemp -d)
base=https://raw.githubusercontent.com/nvkelso/natural-earth-vector/master/geojson
for f in ne_50m_land ne_50m_admin_0_boundary_lines_land ne_50m_lakes ne_50m_admin_1_states_provinces_lines \
         ne_10m_land ne_10m_admin_0_boundary_lines_land ne_10m_lakes ne_10m_roads ne_10m_populated_places_simple; do
  curl -sfL -o "$work/$f.geojson" "$base/$f.geojson"
done
ms="npx -y mapshaper@0.6"
cd "$work"
# The whole world: land, country borders, lakes and state lines.
$ms -i ne_50m_land.geojson ne_50m_admin_0_boundary_lines_land.geojson ne_50m_lakes.geojson ne_50m_admin_1_states_provinces_lines.geojson \
  combine-files -rename-layers land,borders,lakes,states -filter-fields '' target=* -simplify 40% keep-shapes target=* \
  -o world.json format=topojson quantization=100000
# The finer coast for close views, without Antarctica (the land race leaves it out).
$ms -i ne_10m_land.geojson ne_10m_admin_0_boundary_lines_land.geojson ne_10m_lakes.geojson combine-files -rename-layers land,borders,lakes \
  -explode target=land -filter '$.bounds[1] > -59' target=land -filter-fields '' target=* -simplify 12% keep-shapes target=* \
  -o coast.json format=topojson quantization=400000
# Highways: m is 1 for a major highway.
$ms -i ne_10m_roads.geojson -filter 'type=="Major Highway" || (type=="Secondary Highway" && scalerank<=7)' \
  -each 'm = type=="Major Highway"?1:0' -filter-fields m -simplify 15% -rename-layers roads -o roads.json format=topojson quantization=200000
# Place names in English: [name, latitude, longitude, rank, country], most important first. Capitals rank 2 at most.
python3 - <<'PY'
import json
d = json.load(open('ne_10m_populated_places_simple.geojson'))
out = []
for f in d['features']:
    p = f['properties']
    r = min(p['scalerank'], 2) if p['adm0cap'] else p['scalerank']
    out.append([p['nameascii'] or p['name'], round(p['latitude'], 3), round(p['longitude'], 3), r, p['adm0name']])
out.sort(key=lambda x: x[3])
json.dump(out, open('places.json', 'w'), separators=(',', ':'), ensure_ascii=False)
PY
cd - >/dev/null
cp "$work"/{world,coast,roads,places}.json site/map/
echo "Wrote site/map/"
