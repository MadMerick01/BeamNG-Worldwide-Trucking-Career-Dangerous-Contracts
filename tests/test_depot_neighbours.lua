local T = dofile((arg[0]:match('^(.*)[/\\]') or '.') .. '/testlib.lua')
local L = require('earthFreight/depotLayout')
local G = require('earthFreight/location')
local I = require('earthFreight/infrastructure')
local MP = require('earthFreight/multiplayer')
local N = require('earthFreight/depotNeighbours')

-- A saved yard, as a save (and so the server) has it.
local d = L.design('classic', 3)
local _, toes = L.grade(20, function() return 12, 12 end, d)
local home = { latitude = -33.75, longitude = 150.7 }
local saved = { latitude = home.latitude, longitude = home.longitude,
  depot = { heading = 0, version = 3, layout = 'classic', height = 12.2, bays = 20, toes = toes } }

-- What the server sends is checked like a save.
local clean = MP.cleanDepot(saved)
T.check(clean and clean.depot.layout == 'classic' and clean.latitude == home.latitude, 'a depot from the server is taken in')
T.eq(MP.cleanDepot({ latitude = 1, longitude = 2, depot = { heading = 0, bays = 20 } }), nil, 'a broken shape is not')
T.eq(MP.cleanDepot({ latitude = 100, longitude = 2, depot = saved.depot }), nil, 'nor one off the map')
local bases = MP.cleanBases({
  { name = 'Sam', latitude = -33.7, longitude = 150.6, radiusKm = 800, id = 2, depot = saved },
  { name = 'Me', latitude = -33.7, longitude = 150.6, radiusKm = 800, id = 1, mine = true, depot = saved },
  { name = 'Far', latitude = 51.5, longitude = 0, radiusKm = 800, id = 3,
    depot = { latitude = 51.5, longitude = 0, depot = saved.depot } } })
T.check(bases[1].depot ~= nil, 'the bases carry their depots')

-- Only other players' yards in reach, nearest first.
local near = N.near(bases, G.destination(home, 90, 300), 1500)
T.eq(#near, 1, 'one other yard in reach'); T.eq(near[1].id, 2, 'Sam\'s, not mine or the far one')
T.eq(#N.near(bases, G.destination(home, 90, 3000), 1500), 0, 'none further out')
T.eq(N.signature(bases[1].depot), N.signature(MP.cleanDepot(saved)), 'the same yard looks the same in a fresh message')
local moved = MP.cleanDepot(saved); moved.depot.heading = 90
T.check(N.signature(moved) ~= N.signature(bases[1].depot), 'a moved yard does not')

-- A new yard has to keep clear of theirs: the same overlap check as against your own fuel station.
local circle = { latitude = home.latitude, longitude = home.longitude, radiusKm = 800 }
T.check(I.validate(circle, home, 75, 20, d, bases[1].depot) ~= nil, 'overlapping another player\'s depot is refused')
T.eq(I.validate(circle, G.destination(home, 0, 2000), 75, 20, d, bases[1].depot), nil, 'two kilometres away is fine')
-- Gates open for the owner's and their corp's vehicles only, matched to who is on the server by name.
local players = { { id = 4, name = 'Sam' }, { id = 7, name = 'Kim' }, { id = 9, name = 'Stranger' } }
local ids = N.allowedPlayers({ name = 'Sam', members = { { id = 1, name = 'Kim' } } }, players, 12)
T.check(ids[4] and ids[7], 'the owner and their member'); T.eq(ids[9], nil, 'not anyone else'); T.eq(ids[12], nil, 'nor me')
T.check(N.allowedPlayers({ name = 'Sam', corp = true }, players, 12)[12], 'me too when I am in that corp')
T.done('Other players\' depots')
