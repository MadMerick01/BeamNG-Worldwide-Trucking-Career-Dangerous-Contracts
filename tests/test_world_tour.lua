local T = dofile((arg[0]:match('^(.*)[/\\]') or '.') .. '/testlib.lua')
local F = require('fixtures')
local geo = require('earthFreight/location')
local tour = require('earthFreight/worldTour')
local route = require('earthFreight/worldTourRoute')
local c, io, a = F.controller()
F.advance(c, 4)
local function travel(op)
  T.check(c:tourTravel(op), c:tourView().problem or op)
  a.pose = F.copy(a.teleports[#a.teleports])
  c:tick(0.1)
  F.advance(c, 4)
  T.check(not c.booking, 'landed')
end
T.eq(tour.clean({stop='unknown'}), nil, 'ignore invalid route')
T.eq(c:tourView().done, 0, 'optional')
T.check(not c:tourTravel('board'), 'cannot skip')
local cash = c.profile.progression.balance
T.check(type(cash) == "number", "career balance")
local sounds = c:view().cashSound
travel('start')
T.eq(c:view().cashSound, sounds + 1, 'delivery sound at first checkpoint')
T.eq(c:tourView().marker.latitude, route[2][3], 'map follows the next checkpoint')
T.eq(c.profile.progression.balance, cash, "free start")
T.eq(c:tourView().done, 1, 'start')
T.check(c:tourGps(), 'GPS to the next checkpoint')
T.eq(a.gps[#a.gps].latitude, c:tourView().marker.latitude, 'the GPS goes to the next checkpoint')
local origin = geo.copy(c.lastSample)
a.pose = F.copy(F.PLACES.bormio)
c:tick(0.1)
F.advance(c, 4)
T.check(c:payRelocation(), 'pay')
T.check(c:tourView().paused, 'paused')
T.eq(c:tourView().marker, nil, 'hide map guide on detours')
T.check(not c:tourGps(), 'no tour GPS while paused')
a.beams = {}
c:drawTourBeam()
T.eq(#a.beams, 0, 'no beam while paused')
c:pauseTour(a.pose)
T.check(c:manualSave(), "save detour")
local reload = F.controller({io = io})
T.eq(reload.profile.progression.worldTour.paused.longitude, origin.longitude, "return point survives reload")
local saved = tour.clean(c.profile.progression.worldTour)
T.eq(saved.paused.latitude, origin.latitude, 'first departure preserved')
sounds = c:view().cashSound
travel('resume')
T.eq(c:view().cashSound, sounds, 'no checkpoint sound on resume')
T.check(not c:tourView().paused, 'resumed')
cash = c.profile.progression.balance
local target = c:tourView().marker
local heading = geo.bearing(origin, target)
local step = c:tourView().nextKm * 1000
T.near(step, 21966, 1, 'metres per payment')
local beforePay = geo.destination(origin, heading, step - 1)
local afterPay = geo.destination(origin, heading, step + 1)
c:tourDrive(origin, beforePay, step - 1)
T.eq(c:tourView().percent, 0, 'no rounding up before threshold')
T.eq(c.profile.progression.balance, cash, 'no early payout')
c:tourDrive(beforePay, afterPay, 2)
T.eq(c:tourView().sponsored, 2500, 'first payment')
T.eq(c:tourView().nextPercent, 0.2, 'next target')
T.eq(c:view().cashSound, sounds + 1, 'payment chime')
T.eq(c:view().cashCue, 'relay', 'routine sponsorship')
c:tourDrive(afterPay, beforePay, 2)
c:tourDrive(beforePay, afterPay, 2)
T.eq(c.profile.progression.balance, cash + 2500, 'no repeat payment')
T.check(c:manualSave(), 'save payment')
local resumed = F.controller({io = io})
resumed:tourDrive(beforePay, afterPay, 2)
T.eq(resumed.profile.progression.balance, cash + 2500, 'no duplicate on reload')
T.eq(resumed:tourView().remaining, 2497500, 'sponsorship saved')
local old = resumed.profile.progression.worldTour
old.paid = nil
resumed.profile.progression.worldTour = tour.clean(old)
T.eq(resumed:tourView().outstanding, 2500, 'older tour gets credit')
resumed:tourDrive(beforePay, afterPay, 2)
T.eq(resumed:tourView().outstanding, 0, 'credit collected')
sounds = c:view().cashSound
for i = 2, #route do
  T.check(not c:tourView().prizePaid, 'no prize before final checkpoint')
  local row = route[i]
  T.eq(c:tourView().stops[i].latitude, row[3], "map latitude")
  T.eq(c:tourView().stops[i].longitude, row[4], "map longitude")
  if row[5] then
    T.eq(c:tourView().marker.latitude, route[i-1][3], 'map points at departure port')
    if i == 3 then
      -- Waiting to board: the light beam and the GPS button both find the departure marker.
      -- The test moves the car by jumps, which counts as a relocation; driving there doesn't.
      local stranded = c.stranded
      c.stranded = nil
      local port = c:tourView().marker
      a.beams = {}
      c:drawTourBeam()
      T.eq(#a.beams, 1, 'a light beam over the departure marker')
      T.eq(a.beams[1].latitude, port.latitude, 'the beam stands on the departure marker')
      local away = geo.destination(port, 0, 2000)
      a.pose, c.lastSample = away, away
      a.beams = {}
      c:drawTourBeam()
      T.eq(#a.beams, 1, 'the beam still shows 2 km away')
      T.check(c:tourView().problem, 'cannot board away from the marker')
      T.check(c:tourGps(), 'GPS to the departure marker')
      T.eq(a.gps[#a.gps].latitude, port.latitude, 'the GPS goes to the departure marker')
      T.check(a.gps[#a.gps].name:find('ship to'), 'named for the ship')
      T.check(c:tourView().gpsNote:find('departure marker'), 'says where the GPS goes')
      local far = geo.destination(port, 0, tour.BEAM_METRES + 500)
      a.pose, c.lastSample = far, far
      a.beams = {}
      c:drawTourBeam()
      T.eq(#a.beams, 0, 'no beam far away')
      a.pose, c.lastSample = geo.copy(port), geo.copy(port)
      c.stranded = stranded
    end
    local balance = c.profile.progression.balance
    travel('board')
    T.eq(c.profile.progression.balance, balance, 'no payment at sea')
  else
    local point = F.position(row[3], row[4])
    local before = geo.destination(point, 270, 120)
    local after = geo.destination(point, 90, 120)
    c:tourDrive(before, after, 240)
    a.pose, c.lastSample = point, point
  end
  T.eq(c:tourView().done, i, row[2])
  T.eq(c:view().cashSound, sounds + i - 1, 'one delivery sound at ' .. row[2])
  T.eq(c:view().cashCue, i == #route and 'finish' or row[5] and 'ferry' or 'checkpoint', 'tour cue at ' .. row[2])
end
T.eq(c:tourView().percent, 100, 'finished')
T.eq(c.profile.progression.balance, cash + 3000000, 'full sponsorship plus finish prize')
T.eq(c:tourView().marker, nil, 'no guide after finish')
T.eq(c:tourView().nextPercent, nil, 'no next payment')
T.eq(c:tourView().remaining, 0, 'sponsor paid in full')
T.eq(c:tourView().earnings, 0, 'separate from delivery pay')
T.eq(c:tourView().sponsored, 2500000, 'prize separate from sponsorship')
T.check(c:tourView().prizePaid, 'finish prize collected')
T.check(c:manualSave(), 'save after finish')
local finished = F.controller({io = io})
local balance = finished.profile.progression.balance
finished:tourDrive(origin, beforePay, 1)
T.eq(finished.profile.progression.balance, balance, 'no prize after reload')
finished.profile.progression.worldTour.prizePaid = nil
finished:tourDrive(origin, beforePay, 1)
finished:tourDrive(origin, beforePay, 1)
T.eq(finished.profile.progression.balance, balance + 500000, 'legacy finish paid exactly once')
-- Carried into a new season's career on a server: kept, and paused so Resume goes back.
T.eq(tour.carry(nil), nil, 'no tour to carry')
T.eq(tour.carry({stop='unknown'}), nil, 'an unknown checkpoint is not carried')
local carried = tour.carry({stop='bangkok', paid=300, best=900, metres=12000000, jobs=3, earnings=5000}, {latitude=10, longitude=100})
T.eq(carried.paid, 300, 'paid steps carry over, so they are not paid again')
T.eq(carried.metres, 12000000, 'distance carries over')
T.eq(carried.paused.latitude, 10, 'Resume goes back to where the old career was')
carried = tour.carry({stop='bangkok', paid=300})
T.eq(carried.paused.latitude, 13.7563, 'or to the last checkpoint, Bangkok')
carried = tour.carry({stop='auckland', paid=40, port={latitude=-36.849, longitude=174.764}}, {latitude=10, longitude=100})
T.eq(carried.paused.latitude, -36.849, 'waiting for a ship: Resume goes to the departure marker')
carried = tour.carry({stop='bangkok', paid=300, paused={latitude=5, longitude=6}}, {latitude=10, longitude=100})
T.eq(carried.paused.latitude, 5, 'an already paused tour keeps its return point')
carried = tour.carry({stop='homecoming', paid=1000, prizePaid=true}, {latitude=10, longitude=100})
T.check(carried.prizePaid and carried.paused == nil, 'a finished tour stays finished')
T.done('World Tour')
