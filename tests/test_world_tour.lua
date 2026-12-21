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
local origin = geo.copy(c.lastSample)
a.pose = F.copy(F.PLACES.bormio)
c:tick(0.1)
F.advance(c, 4)
T.check(c:payRelocation(), 'pay')
T.check(c:tourView().paused, 'paused')
T.eq(c:tourView().marker, nil, 'hide map guide on detours')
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
for i = 2, #route do
  local row = route[i]
  if row[5] then
    T.eq(c:tourView().marker.latitude, route[i-1][3], 'map points at departure port')
    travel('board')
  else
    local point = F.position(row[3], row[4])
    local before = geo.destination(point, 270, 120)
    local after = geo.destination(point, 90, 120)
    c:tourDrive(before, after, 240)
    a.pose, c.lastSample = point, point
  end
  T.eq(c:tourView().done, i, row[2])
  T.eq(c:view().cashSound, sounds + i - 1, 'one delivery sound at ' .. row[2])
end
T.eq(c:tourView().percent, 100, 'finished')
T.eq(c.profile.progression.balance, cash, 'free travel')
T.eq(c:tourView().marker, nil, 'no guide after finish')
T.done('World Tour')
