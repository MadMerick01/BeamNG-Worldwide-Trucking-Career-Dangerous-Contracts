import assert from 'node:assert/strict'
import test from 'node:test'

import { app, help, html, jobsMap, source } from './hud_fixture.mjs'

const map = jobsMap()
const m = map.math
const chamonix = { latitude: 45.9237, longitude: 6.8694 }
const servoz = { latitude: 45.9300, longitude: 6.7600 }     // about 8.5 km west
const oyace = { latitude: 45.8500, longitude: 7.3800 }      // about 40 km east

test('the map fits the farthest job, so a shorter filter zooms in', () => {
  const near = m.view(chamonix, [{ at: servoz }], 600, 250, 0)
  const far = m.view(chamonix, [{ at: servoz }, { at: oyace }], 600, 250, 0)
  assert.ok(near.z > far.z + 1, 'only near jobs: zoomed in further')
  for (const v of [near, far]) {
    const me = v.at(chamonix)
    assert.ok(Math.abs(me.x - 300) < 0.01 && Math.abs(me.y - 125) < 0.01, 'you are in the middle')
  }
  const p = far.at(oyace)
  assert.ok(p.x > 300 && p.x < 600 - 20, 'the far job is on the map, to the east')
  const q = near.at(servoz)
  assert.ok(q.x < 300 && q.x > 20, 'the near job is on the map, to the west')
  assert.ok(m.view(chamonix, [{ at: oyace }], 600, 250, 1).z > far.z, 'the + button zooms in')
  assert.ok(m.view(chamonix, [], 600, 250, 0).z <= 17, 'no jobs: not zoomed in past the tiles')
})

test('the tiles cover the map, nearest the middle first', () => {
  const v = m.view(chamonix, [{ at: oyace }], 600, 250, 0)
  const tiles = m.tilesFor(v)
  assert.ok(tiles.length >= 2 && tiles.length <= 12)
  const c = m.project(chamonix.latitude, chamonix.longitude, v.zi)
  assert.equal(tiles[0].x, Math.floor(c.x / 256), 'the first tile holds the middle')
  assert.equal(tiles[0].y, Math.floor(c.y / 256))
  for (const t of tiles) assert.equal(t.z, v.zi)
})

test('the rings are round distances', () => {
  const v = m.view(chamonix, [{ at: oyace }], 600, 250, 0)
  const ring = m.ringMetres(v)
  const lead = ring / Math.pow(10, Math.floor(Math.log10(ring)))
  assert.ok([1, 2, 5].includes(Math.round(lead)), 'a 1, 2 or 5 of a power of ten: ' + ring)
  assert.ok(ring / v.metresPerPixel <= 125, 'the outer ring fits on the map')
})

test('labels next to each other do not overlap', () => {
  const items = m.placeLabels([{ x: 200, y: 120, labelWidth: 90 }, { x: 205, y: 125, labelWidth: 90 }, { x: 210, y: 118, labelWidth: 90 }], 600, 250)
  const placed = items.filter(i => i.label).map(i => i.label)
  assert.ok(placed.length >= 2)
  for (let i = 0; i < placed.length; i++) {
    for (let j = i + 1; j < placed.length; j++) {
      const a = placed[i], b = placed[j]
      assert.ok(!(a.x < b.x + b.w && b.x < a.x + a.w && a.y < b.y + b.h && b.y < a.y + a.h), 'labels overlap')
    }
  }
})

test('the map is always on both job lists under a distance, square, and never under Contracts', () => {
  assert.ok(!html.includes('toggleJobsMap'), 'no Map button')
  assert.equal((html.match(/<div ng-if="mapMode\(\) && hasJobsMap\(data\)" class="ef-jobsmap" earth-freight-jobs-map><\/div>/g) || []).length, 2, 'the board and the town list')
  assert.equal((html.match(/earth-freight-jobs-map/g) || []).length, 6, "and Nearby's out of town, the way on a job, and the rocket's landing site twice")
  const r = app()
  assert.equal(r.scope.routeMap({ load: {}, nearbyMe: chamonix }), true, 'on a job out of town: a map of the way')
  assert.equal(r.scope.routeMap({ load: {}, town: {}, nearbyMe: chamonix }), false, 'in a town the jobs map shows instead')
  assert.equal(r.scope.routeMap({ nearbyMe: chamonix }), false, "with no job it is Nearby's map")
  assert.equal((html.match(/data-job="\{\{j\.id\}\}"/g) || []).length, 2, 'rows say which job they are, for a pin to find')
  assert.match(map.template, /padding-top:100%/, 'square')
  const a = app()
  assert.equal(a.scope.hasJobsMap({ town: { jobs: [{ id: 1 }] } }), false, 'no place for any job: no map')
  assert.equal(a.scope.hasJobsMap({ town: { jobs: [{ id: 1, at: servoz }] } }), true)
  assert.equal(a.scope.hasJobsMap({ town: { jobs: {} } }), false, 'an empty list sent as {}')
  assert.equal(a.scope.hasJobsMap({ town: { jobs: [], me: chamonix, pickup: { at: servoz } } }), true,
    'before the jobs board opens: the map shows the pickup point and the places around')
  assert.equal(a.scope.hasJobsMap({ town: { jobs: [], pickup: { at: servoz } } }), false, 'not without the player')
})

test('a far job is still on a square map', () => {
  const v = m.view(chamonix, [{ at: servoz }, { at: oyace }], 500, 500, 0)
  const p = v.at(oyace)
  assert.ok(p.x > 250 && p.x < 500 - 20 && p.y > 20 && p.y < 480, 'the 40 km job fits')
})

test('the help page explains the map', () => {
  assert.match(help, /map/)
  assert.match(help, /pin/)
  assert.match(help, /Contracts/)
})

test('jobs to the same place share a pin, and clicking it again picks the next one', () => {
  const a = { id: 'a', at: servoz, units: 3, pay: 2230 }, b = { id: 'b', at: servoz, units: 3, pay: 3860 }
  const c = { id: 'c', at: { ...servoz }, units: 0, pay: 5000 }, d = { id: 'd', at: oyace, units: 2, pay: 22940 }
  const groups = m.groupPins([a, b, c, d])
  assert.equal(groups.length, 2)
  assert.equal(groups[0].jobs.map(j => j.id).join(), 'b,a,c', 'takeable first, best pay first')
  assert.equal(m.nextJob(groups[0], () => false), b, 'the best first')
  assert.equal(m.nextJob(groups[0], id => id === 'b'), a, 'then the next')
  assert.equal(m.nextJob(groups[0], id => id === 'a'), b, 'and round again')
  assert.equal(m.nextJob({ jobs: [c] }, () => false), null, 'a pin of jobs the car cannot take picks nothing')
})

test('the map opens fitted to every job, even after the zoom was changed in an earlier game', () => {
  m.kept.zoom = 3; m.kept.zoomFor = 'gn1|any|0|a'
  const scope = { data: { town: { id: 'gn1', jobs: [] } }, $watch() {}, $on() {}, jobDistance: () => 'any', showKind: () => true, mapFit: () => 0 }
  map.link(scope, [{ querySelector: () => null }])
  assert.equal(m.kept.zoom, 0, 'back to fitting the jobs')
})

test('the road route is drawn only when it goes to the job picked', () => {
  const job = { id: 'a', at: oyace }
  const route = { version: 2, points: [[chamonix.latitude, chamonix.longitude], [45.88, 7.1], [oyace.latitude + 0.01, oyace.longitude]] }
  assert.equal(m.routeFits(route, job, chamonix), true, 'it ends about a km from the job')
  assert.equal(m.routeFits({ points: [[chamonix.latitude, chamonix.longitude], [servoz.latitude, servoz.longitude]] }, job, chamonix), false, 'the GPS goes elsewhere')
  assert.equal(m.routeFits(null, job, chamonix), false)
  assert.equal(m.routeFits({ points: {} }, job, chamonix), false, 'an empty list sent as {}')
})

test('full screen grows Dispatch and the map, and only while the map shows', () => {
  const a = app()
  const town = { id: 'gn1', name: 'Penrith', pickup: { inZone: false }, jobs: [{ id: 'a', at: servoz, units: 2 }] }
  a.state({ state: 'READY', town })
  const s = a.scope
  s.openDesk('town')
  assert.equal(s.mapBig(), false)
  s.toggleMapBig()
  assert.equal(s.mapBig(), true)
  assert.equal(s.deskStyle().width, '98vw', 'Dispatch nearly fills the screen')
  s.toggleMapBig()
  assert.equal(s.mapBig(), false, 'and back')
  assert.equal(Object.keys(s.deskStyle()).length, 0)
  s.toggleMapBig(); s.closeDesk()
  assert.equal(s.mapBig(), false, 'not with Dispatch closed')
  assert.match(html, /aria-label="Dispatch" ng-style="deskStyle\(\)"/)
  assert.match(map.template, /toggleMapBig\(\)/)
})

test('the HUD builds the map itself when the game did not take up the map directive (joined a server mid-game)', () => {
  assert.equal((html.match(/class="ef-jobsmap" earth-freight-jobs-map/g) || []).length, 4, "all four map places are marked for it")
  assert.match(source, /\$injector\.has\('earthFreightJobsMapDirective'\)/, 'only when the directive is missing')
  assert.match(source, /directive\('earthFreightHud', \['\$rootScope', '\$compile', '\$injector'/)
})

test('World Tour points toward distant stops and rings nearby checkpoints at the existing jobs scale', () => {
  const v = m.view(chamonix, [{ at: servoz }], 560, 420, 0)
  assert.equal(m.tourGuide(v, {paused: true}), null)
  const near = m.tourGuide(v, {marker: servoz})
  assert.equal(near.edge, false)
  assert.equal(near.x, v.at(servoz).x)
  const far = m.tourGuide(v, {marker: oyace})
  assert.equal(far.edge, true)
  assert.equal(far.x, 543)
  assert.ok(far.y > 210 && far.y <= 390)
  const zoom = m.view(chamonix, [{ at: servoz }], 560, 420, 3)
  assert.equal(m.tourGuide(zoom, {marker: servoz}).x, 17)
})

test('World Tour fits the globe, wraps the Pacific crossing and keeps the active leg in focus', () => {
  const t = {done: 2, stops: [
    {latitude: 40.71, longitude: -74}, {latitude: 34.05, longitude: -118.24},
    {latitude: -36.85, longitude: 174.76, sea: true}, {latitude: -41.29, longitude: 174.77}
  ]}
  const world = m.tourView(t, 900, 400, false)
  const legs = m.tourLegs(t, world)
  assert.equal(legs.map(l => l.status).join(), 'done,active,ahead')
  assert.ok(legs[1].sea && Math.abs(legs[1].a.x - legs[1].b.x) < 200)
  assert.ok(m.tilesFor(world).length <= 64)
  for (const s of t.stops) {
    const q = world.at(s)
    assert.ok(q.x >= 0 && q.x <= world.w && q.y >= 0 && q.y <= world.h)
  }
  const focus = m.tourView(t, 900, 400, true)
  assert.ok(focus.span > world.span)
  for (const s of t.stops.slice(1, 3)) {
    const q = focus.at(s)
    assert.ok(q.x > 0 && q.x < focus.w && q.y > 0 && q.y < focus.h)
  }
  t.done = 0
  assert.ok(m.tourLegs(t, world).every(l => l.status === 'ahead'))
  t.done = t.stops.length
  assert.ok(m.tourLegs(t, world).every(l => l.status === 'done'))
})

test("the rocket's map turns a click back into the place under it, and draws its reach along great circles", () => {
  for (const p of [{ latitude: -33.8688, longitude: 151.2093 }, { latitude: 51.5, longitude: -0.12 }, { latitude: -36.85, longitude: 174.76 }]) {
    const q = m.project(p.latitude, p.longitude, 5), back = m.unproject(q.x, q.y, 5)
    assert.ok(Math.abs(back.latitude - p.latitude) < 1e-9 && Math.abs(back.longitude - p.longitude) < 1e-9, 'back where it was')
  }
  assert.ok(Math.abs(m.unproject(256 * 32 + 10, 4000, 5).longitude - m.unproject(10, 4000, 5).longitude) < 1e-9, 'round the world it wraps')
  const auckland = { latitude: -36.85, longitude: 174.76 }
  for (const b of [0, 90, 200, 300]) {
    const far = m.destination(auckland, b, 2500000)
    assert.ok(Math.abs(m.metresBetween(auckland, far) - 2500000) < 50, 'the ring is 2,500 km out at ' + b)
  }
})
