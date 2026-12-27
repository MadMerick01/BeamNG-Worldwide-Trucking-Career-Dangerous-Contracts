-- The EF-4 rocket's landing site for its Arc (rocketSite.lua): the town a click on the map picks, how far it may be, what the
-- rocket is told as it flies, and landing there.
local T = dofile((arg[0]:match('^(.*)[/\\]') or '.') .. '/testlib.lua')
local dir = (arg[0]:match('^(.*)[/\\]') or '.')
package.path = dir .. '/../mod/earth_freight/lua/vehicle/?.lua;' .. package.path
local site = require('earthFreight/rocketSite')
local location = require('earthFreight/location')
local flight = require('earthFreightRocket/flight')

T.eq(site.MOST_METRES, flight.ARC_MOST, 'the map and the rocket agree how far it goes')
T.eq(site.ASK_SECONDS, flight.ASK_SECONDS, 'the help page and the rocket agree how long a step waits')
local cockpit = require('earthFreightRocket/cockpit')
T.eq(site.COUNT_SECONDS, cockpit.COUNT, 'and how long the countdown is'); T.eq(site.JOB_SECONDS, cockpit.JOB_SECONDS, 'and how long a coast job waits')

local auckland = { latitude = -36.8485, longitude = 174.7633 }
local sydney = { latitude = -33.8688, longitude = 151.2093 }

-- A click near Sydney picks a town there.
local town, why = site.pick(auckland, location.destination(sydney, 45, 3000))
T.check(town ~= nil, 'a click near Sydney picks a town: ' .. tostring(why))
T.check(town and location.distance(town, sydney) < 20000, 'near Sydney: ' .. tostring(town and town.name))
local far = town and location.distance(auckland, town)
T.check(far and far > 2000000 and far < 2250000, 'about 2,150 km from Auckland: ' .. tostring(far))
-- The middle of the Tasman Sea has no town; Perth is too far; Auckland's own suburb is too near.
local none, seaWhy = site.pick(auckland, { latitude = -38, longitude = 162 })
T.check(none == nil and seaWhy:find('no town within', 1, true), 'the sea picks nothing: ' .. tostring(seaWhy))
local perth, farWhy = site.pick(auckland, { latitude = -31.95, longitude = 115.86 })
T.check(perth == nil and farWhy and farWhy:find('at most', 1, true), 'Perth is out of reach: ' .. tostring(farWhy))
local here, nearWhy = site.pick(auckland, location.destination(auckland, 90, 500))
T.check(here == nil and nearWhy and nearWhy:find('right here', 1, true), 'next door is too near: ' .. tostring(nearWhy))

-- Where the site is from the rocket: Sydney is west and a little north of Auckland.
local east, north, d = site.offset(auckland, sydney)
T.check(east < -1900000 and north > 0 and north < 600000, ('west and a little north: %.0f, %.0f'):format(east, north))
T.near(math.sqrt(east ^ 2 + north ^ 2), d, 1, 'as far as the distance')

-- What the rocket is told.
T.eq(site.command(-1234.56, 789, true, 300.25, 'Bondi'),
  "local c = controller.getController('efRocketFlight') if c and c.setSite then c.setSite(-1234.6, 789.0, true, 300.2, \"Bondi\") end", 'the command')
T.check(site.command(1, 2, false, nil, 'X'):find('false, nil,', 1, true), 'an unknown height is nil')
T.check(site.command(nil):find('setSite(nil)', 1, true), 'and clearing it')

-- The car park nearest the town's middle, within reach.
local mid = { latitude = -33.87, longitude = 151.21 }
local best = site.bestParking(mid, { { lat = -33.88, lon = 151.21 }, { lat = -33.871, lon = 151.211 }, { lat = -34.5, lon = 151.2 } })
T.check(best and math.abs(best.latitude + 33.871) < 1e-9, 'the nearest car park')
T.eq(site.bestParking(mid, { { lat = -34.5, lon = 151.2 } }), nil, 'none near enough')

-- On a pretend controller: picked before the hire, told to the rocket as it flies, and done once landed there.
local sent, flashes, events, parkingAsk = {}, {}, {}, nil
local c = { clock = 0, lastSample = { valid = true, latitude = auckland.latitude, longitude = auckland.longitude, speed = 0 },
  diag = { event = function(_, kind, words) events[#events + 1] = kind .. ' ' .. tostring(words) end },
  garage = { vehicleLua = function(_, command) sent[#sent + 1] = command; return true end },
  adapter = {
    groundReadyAt = function(_, point) return true end,
    heightAboveGround = function() return 1234 end,
    findParking = function(_, point, metres, done) parkingAsk = done; return true end,
  },
  showFlash = function(_, kind, title, words) flashes[#flashes + 1] = title end }
local height = 0
function c:hireHeight() return height end
site.attach(c)
T.check(c:rocketPickSite(sydney.latitude, sydney.longitude), 'picked before the hire')
T.check(c.rocketSite and c.rocketSite.name ~= nil, 'the site is kept')
local view = c:rocketSiteView(c.lastSample)
T.check(view.canPick and view.site and view.site.distanceMetres > 2e6 and view.mostMetres == site.MOST_METRES, 'the tab shows it')
c:watchRocketSite(); T.eq(#sent, 0, 'nothing is told before the hire')
c.hire = { rocket = true, stage = 'flying' }
c:watchRocketSite()
T.check(sent[1] and sent[1]:find('c.setSite(-', 1, true) and sent[1]:find('false, 1234.0', 1, true), 'the rocket is told: ' .. tostring(sent[1]))
c:watchRocketSite(); T.eq(#sent, 1, 'four times a second, not every frame')
-- In the air it can't be changed.
height = 300000; c.clock = 1; c:watchRocketSite()
T.check(not c:rocketPickSite(-27.47, 153.03) and c.rocketSiteFeedback:find('Land first', 1, true), 'not in the air')
T.check(not c:rocketClearSite(), 'nor cleared')
-- Close by: a car park, the ground ready, and down.
c.lastSample.latitude, c.lastSample.longitude = sydney.latitude + 0.3, sydney.longitude
c.clock = 2; c:watchRocketSite()
T.check(parkingAsk ~= nil, 'car parks are asked for near the site')
parkingAsk({ { lat = c.rocketSite.town.latitude + 0.001, lon = c.rocketSite.town.longitude } })
T.check(c.rocketSite.parked, 'and it lands on one')
c.lastSample.latitude, c.lastSample.longitude = c.rocketSite.latitude, c.rocketSite.longitude + 0.002
c.clock = 3; c:watchRocketSite()
T.check(sent[#sent]:find(', true, 1234.0', 1, true), 'the ground there is ready: ' .. sent[#sent])
height = 0; c.clock = 4; c:watchRocketSite()
T.check(c.rocketSite == nil and flashes[1] and flashes[1]:find('LANDED AT', 1, true), 'landed there')
T.check(sent[#sent]:find('setSite(nil)', 1, true), 'and the rocket forgets it')
-- Earth moving the world while it flies goes to the log.
c:rocketRebased(); c.clock = 8; c:rocketRebased()
T.check(events[#events]:find('rocket_rebased', 1, true) and events[#events]:find('4.0 s after', 1, true), 'rebases are logged: ' .. events[#events])
T.done('test_rocket_site')
