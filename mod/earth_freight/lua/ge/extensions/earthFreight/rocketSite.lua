-- The EF-4 rocket's landing site, for its Arc (docs/ROCKET.md). The player clicks a spot on the map in the Hire EF-4 Rocket
-- tab; the site is the nearest town to it, within MOST_METRES of where the rocket stands. While the rocket flies, the rocket's
-- controller (efRocketFlight.lua) is told every SEND_SECONDS where the site is from it, how high it is above the ground and
-- whether the ground at the site has loaded. Near the site the landing spot moves to the town's nearest car park, when Earth
-- knows one. attach(c) adds these methods to a controller made by core.new. Nothing here is saved.
local location = require('earthFreight/location')
local places = require('earthFreight/places')
local distanceUnits = require('earthFreight/distanceUnits')
local M = {}

M.MOST_METRES = 2500000          -- as far as the Arc goes (ARC_MOST in lua/vehicle/earthFreightRocket/flight.lua)
M.ASK_SECONDS = 10               -- a step in the air waits this long for the pilot's W (ASK_SECONDS in flight.lua)
M.COUNT_SECONDS = 10             -- the countdown from W to lift-off (COUNT in earthFreightRocket/cockpit.lua)
M.JOB_SECONDS = 60               -- a job in the coast waits this long for its switch (JOB_SECONDS in cockpit.lua)
M.LEAST_METRES = 5000            -- nearer than this there is nothing to fly an arc for
M.SNAP_METRES = 50000            -- a click this far from every town picks nothing
M.SEND_SECONDS = 0.25
M.READY_METRES = 5000            -- the ground at the site is asked about from this near
M.PARKING_METRES = 40000         -- and the car parks round it from this near
M.PARKING_REACH = 2000           -- a car park this far from the town's middle at most
M.LANDED_METRES = 1500           -- standing this near the site, it got there
M.CLEAR_METRES = 60              -- the colliders round the spot that must be in

-- The command that tells the rocket. nil east clears its site.
function M.command(east, north, ready, above, name)
  if not east then return "local c = controller.getController('efRocketFlight') if c and c.setSite then c.setSite(nil) end" end
  return string.format("local c = controller.getController('efRocketFlight') if c and c.setSite then c.setSite(%.1f, %.1f, %s, %s, %q) end",
    east, north, tostring(ready == true), location.finite(above) and string.format('%.1f', above) or 'nil', name or '')
end

-- The site's place from the rocket: metres east and north along the great circle's first heading.
function M.offset(from, to)
  local d, b = location.distance(from, to), location.bearing(from, to)
  if not d or not b then return nil end
  local r = math.rad(b)
  return d * math.sin(r), d * math.cos(r), d
end

-- The town a click picks, or nil and why. from = where the rocket stands (or the car, before it is hired).
function M.pick(from, point)
  if not location.valid(point) then return nil, 'That is not a place on the map.' end
  places.ensure(point)
  local near = places.nearest(point, 1)[1]
  if not near or near.metres > M.SNAP_METRES then
    return nil, 'There is no town within ' .. distanceUnits.metres(M.SNAP_METRES, '%d') .. ' of there. Pick a spot nearer a town.'
  end
  local town = near.place
  local far = from and location.distance(from, town)
  if far and far > M.MOST_METRES then
    return nil, town.name .. ' is ' .. distanceUnits.metres(far, '%d') .. ' away. The rocket reaches ' .. distanceUnits.metres(M.MOST_METRES, '%d') .. ' at most.'
  end
  if far and far < M.LEAST_METRES then return nil, town.name .. ' is right here. Pick somewhere farther away.' end
  return { latitude = town.latitude, longitude = town.longitude, name = town.name, region = town.region, townId = town.id,
    town = { latitude = town.latitude, longitude = town.longitude } }
end

-- The car park nearest the town's middle within PARKING_REACH, from Earth's list, or nil.
function M.bestParking(town, list)
  local best, bestMetres = nil, M.PARKING_REACH
  for _, p in ipairs(type(list) == 'table' and list or {}) do
    local at = { latitude = tonumber(p.lat or p.latitude), longitude = tonumber(p.lon or p.longitude) }
    local d = location.valid(at) and location.distance(town, at)
    if d and d <= bestMetres then best, bestMetres = at, d end
  end
  return best
end

function M.attach(c)
  -- Where the rocket (or before the hire, the car) stands now.
  local function here(self)
    local s = self.lastSample
    return s and s.valid and location.valid(s) and s or nil
  end
  local function airborne(self)
    local h = self.hire
    if not (h and h.rocket) then return false end
    local height = self:hireHeight()
    return height == nil or height > 5
  end

  -- The click on the map: lat and lon. Before the hire, or on the ground in the hired rocket.
  function c:rocketPickSite(lat, lon)
    local h = self.hire
    if h and not h.rocket then return false end
    if airborne(self) then self.rocketSiteFeedback = 'Land first to pick another landing site.'; return false end
    local site, why = M.pick(here(self), { latitude = tonumber(lat), longitude = tonumber(lon) })
    if not site then self.rocketSiteFeedback = why; return false end
    self.rocketSite, self.rocketSiteFeedback, self.rocketSentAt = site, nil, nil
    self.diag:event('rocket_site', string.format('%s %.5f,%.5f', site.name, site.latitude, site.longitude))
    return true
  end

  function c:rocketClearSite()
    if airborne(self) and self.rocketSite then self.rocketSiteFeedback = 'Land first to clear the landing site.'; return false end
    self.rocketSite, self.rocketSiteFeedback = nil, nil
    self:rocketTell(nil)
    return true
  end

  function c:rocketTell(east, north, ready, above, name)
    if self.garage and self.garage.vehicleLua then self.garage:vehicleLua(M.command(east, north, ready, above, name)) end
  end

  -- Every tick of a hired rocket: tells it about its site, looks for a car park and for the ground there, and sees when it
  -- has landed there.
  function c:watchRocketSite()
    local h, site = self.hire, self.rocketSite
    if not (h and h.rocket and h.stage == 'flying' and site) then
      if site and not (h and h.rocket) and h then self.rocketSite = nil end
      return
    end
    if self.rocketSentAt and self.clock - self.rocketSentAt < M.SEND_SECONDS then return end
    self.rocketSentAt = self.clock
    local from = here(self)
    if not from then return end
    local east, north, d = M.offset(from, site)
    if not east then return end
    if d < M.PARKING_METRES and not site.parkingAsked and self.adapter.findParking then
      site.parkingAsked = true
      self.adapter:findParking(site.town, M.PARKING_REACH, function(list)
        local spot = self.rocketSite == site and not site.parked and M.bestParking(site.town, list)
        if spot then
          site.latitude, site.longitude, site.parked = spot.latitude, spot.longitude, true
          self.diag:event('rocket_site_parking', string.format('%.5f,%.5f', spot.latitude, spot.longitude))
        end
      end)
    end
    local ready = d < M.READY_METRES and self.adapter.groundReadyAt and self.adapter:groundReadyAt(site, M.CLEAR_METRES) or false
    local above = self.adapter.heightAboveGround and self.adapter:heightAboveGround() or nil
    self:rocketTell(east, north, ready, above, site.name)
    if ready ~= site.wasReady then
      site.wasReady = ready
      self.diag:event('rocket_site_ground', ready and 'ready' or 'not ready')
    end
    -- Standing near the site: it got there.
    if d < M.LANDED_METRES and not airborne(self) and site.flown then
      self.rocketSite = nil
      self:rocketTell(nil)
      self:showFlash('delivered', 'LANDED AT ' .. string.upper(site.name), 'Your rocket is down at ' .. site.name .. '. Your car waits where you left it:'
        .. ' press Back to my car on the Hire EF-4 Rocket tab when you are done.')
      self.diag:event('rocket_site_landed', string.format('%.0f m off', d))
      return
    end
    if airborne(self) then site.flown = true end
  end

  -- Earth moved the world under the player (its rebase): with a rocket up, how often, how fast and how smoothly, for the log.
  function c:rocketRebased()
    local h = self.hire
    if not (h and h.rocket and h.stage == 'flying') then return end
    local s = self.lastSample
    local speed = s and tonumber(s.speed) or 0
    local gap = self.rocketRebasedAt and self.clock - self.rocketRebasedAt or nil
    self.rocketRebasedAt = self.clock
    self.diag:event('rocket_rebased', string.format('%.0f m/s, %.0f m up, %s after the last', speed, self:hireHeight() or -1,
      gap and string.format('%.1f s', gap) or 'the first'))
  end

  -- The landing site on the Hire EF-4 Rocket tab, or nil.
  function c:rocketSiteView(current)
    local site = self.rocketSite
    local out = { mostMetres = M.MOST_METRES, feedback = self.rocketSiteFeedback, canPick = not airborne(self),
      me = current and location.valid(current) and { latitude = current.latitude, longitude = current.longitude } or nil }
    if site then
      local d = current and location.distance(current, site)
      out.site = { name = site.name, region = site.region, latitude = site.latitude, longitude = site.longitude, parked = site.parked or nil,
        distanceMetres = d, direction = d and d > 0 and location.compassPoint(location.bearing(current, site)) or nil }
    end
    return out
  end
end

return M
