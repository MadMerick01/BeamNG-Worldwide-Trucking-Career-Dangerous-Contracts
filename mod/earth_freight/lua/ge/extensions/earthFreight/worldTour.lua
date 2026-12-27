-- Optional campaign. Only ordinary odometer samples can advance a road leg.
local geo = require('earthFreight/location')
local M = {}
local route, byId, stops, total = {}, {}, {}, 0
local radius = 100
-- The yellow light beam over the next checkpoint or the ship's departure marker shows within this distance; further
-- away the World Tour tab's GPS button finds it.
local BEAM_METRES = 5000
M.BEAM_METRES = BEAM_METRES
local steps, reward, prize = 1000, 2500, 500000
local dollars = require('earthFreight/pricing').dollars
for i, row in ipairs(require('earthFreight/worldTourRoute')) do
  local stop = { id = row[1], name = row[2], latitude = row[3], longitude = row[4], sea = row[5] }
  stop.length = i > 1 and not stop.sea and geo.distance(route[i - 1], stop) or 0
  total = total + stop.length
  stop.cumulative = total
  route[i], byId[stop.id] = stop, i
  stops[i] = { name = stop.name, sea = stop.sea, latitude = stop.latitude, longitude = stop.longitude }
end

local function positive(n)
  return geo.finite(n) and math.max(0, n) or 0
end

-- Save only the current stop, best advance, statistics and any return point.
function M.clean(t)
  local i = type(t) == 'table' and byId[t.stop]
  if not i then return nil end
  local target = route[i + 1]
  local port = target and target.sea and geo.copy(t.port) or nil
  if port and geo.distance(port, route[i]) > 300 then port = nil end
  return { stop = t.stop, prizePaid = i == #route and t.prizePaid == true, paid = math.min(steps, math.floor(positive(t.paid))),
    best = math.min(positive(t.best), target and target.length or 0),
    metres = positive(t.metres), jobs = math.floor(positive(t.jobs)), earnings = positive(t.earnings),
    paused = target and geo.copy(t.paused) or nil, port = port }
end

-- A tour carried into a new season's career (multiplayer.lua): the new career starts somewhere else, so a tour
-- part way along a leg is paused, and Resume on the World Tour tab takes the player back to where they were: the
-- ship's departure marker when waiting to board, else where their old career was (at), else the last checkpoint.
-- Nil for no tour.
function M.carry(t, at)
  local clean = M.clean(t)
  if not clean then return nil end
  local i = byId[clean.stop]
  if route[i + 1] and not clean.paused then
    local back = clean.port or (geo.valid(at) and at) or route[i]
    clean.paused = { latitude = back.latitude, longitude = back.longitude }
  end
  return clean
end

local function state(c)
  return c.profile and c.profile.progression.worldTour
end

-- Closest approach along a short, legitimate driving sample. Project onto
-- the segment so crossing the circle between frames still counts.
local function closest(a, b, target, length)
  local d = geo.distance(b, target)
  if d <= radius or d > radius + length or not a or length <= 0 then return d end
  local angle = math.rad(geo.bearing(b, a) - geo.bearing(b, target))
  local along = math.max(0, math.min(length, d * math.cos(angle)))
  return math.sqrt(math.max(0, d*d + along*along - 2*d*along*math.cos(angle)))
end

-- Only whole tenths qualify. Keep the last payment for the finish circle.
local function progress(t)
  if not t then return 0, 0 end
  local i = byId[t.stop]
  if i == #route then return steps, total end
  local metres = route[i].cumulative + t.best
  return math.min(steps - 1, math.floor(metres * steps / total)), metres
end

-- Save the payment count alongside the career balance. Older tour saves
-- collect any outstanding tenths together on their next driving sample.
local function sponsor(c, t, checkpointCue)
  local earned = progress(t)
  local winner = earned == steps and not t.prizePaid
  local amount = math.max(0, earned - t.paid) * reward
  if not winner and amount == 0 then return end
  t.paid = math.max(t.paid, earned)
  if winner then t.prizePaid = true end
  c:addMoney(amount + (winner and prize or 0))
  c:cashSound(winner and 'finish' or checkpointCue or 'relay')
  if winner then
    c:toast('success', 'World Tour complete · +' .. dollars(prize) .. ' prize',
      dollars(steps * reward) .. ' sponsorship earned · ' .. dollars(steps * reward + prize) .. ' total', 10)
  else
    c:toast('success', 'World Tour sponsor · +' .. dollars(amount),
      string.format('%.1f%% complete · %s earned from sponsorship', earned / 10, dollars(earned * reward)), 5)
  end
  c:autoSaveSoon('World Tour sponsorship')
  return true
end

local function reach(c, i, point)
  local t = state(c) or { paid = 0, metres = 0, jobs = 0, earnings = 0 }
  t.stop, t.best, t.port = route[i].id, 0, nil
  local nextStop = route[i + 1]
  if nextStop and nextStop.sea then t.port = geo.copy(point) end
  c.profile.progression.worldTour = t
  c.tourSnap = nil
  -- A checkpoint and its sponsorship are one audible event.
  local cue = not nextStop and 'finish' or route[i].sea and 'ferry' or 'checkpoint'
  if (nextStop and route[i].sea) or not sponsor(c, t, cue) then c:cashSound(cue) end
  c:showFlash('delivered', nextStop and 'WORLD TOUR • ' .. route[i].name or 'WORLD TOUR COMPLETE',
    nextStop and ((nextStop.sea and 'Free crossing to ' or 'Next checkpoint: ') .. nextStop.name)
      or 'You finished in ' .. route[i].name .. '!  +' .. dollars(prize) .. ' finish prize')
  c:autoSaveSoon('World Tour checkpoint')
end

local function marker(c, target, here)
  if c.onFoot or c.hire or not c.pickupWorld or not geo.valid(here) or geo.distance(here, target) > 800 then return target end
  local cached = c.tourSnap
  if cached and cached.id == target.id and (cached.point or c.clock < cached.retry) then
    return cached.point or target
  end
  local me = c.pickupWorld:where()
  local point = me and require('earthFreight/pickups').snap(c.pickupWorld, me, here, target)
  c.tourSnap = { id = target.id, point = point, retry = c.clock + 1 }
  return point or target
end

-- Where the player drives to next: the ship's departure marker when the next stop is over the sea, else the next
-- checkpoint (on the road when it is close). Nil when paused or finished.
local function aim(c, t, here)
  local i = t and byId[t.stop]
  local target = i and route[i + 1]
  if not target or t.paused then return nil end
  if target.sea then return t.port or route[i], target end
  return marker(c, target, here), target
end

local function action(t, nextStop)
  if not t then return 'start' end
  if t.paused then return 'resume' end
  if nextStop and nextStop.sea then return 'board' end
end

local function problem(c, t, op)
  local issue = c:shippingProblem()
  if issue then return issue end
  if c.stranded or not geo.valid(c.lastSample) then return 'Settle your relocation first.' end
  if c.bulkLoad then return 'Unload your bulk fuel first.' end
  if op == 'board' and geo.distance(c.lastSample, t.port or route[byId[t.stop]]) > radius then
    return 'Return to the departure marker to board.'
  end
end

function M.attach(c)
  function c:tourTravel(op)
    local t = state(self)
    local i = t and byId[t.stop] or 0
    local target = route[i + 1]
    if not target or op ~= action(t, target) or not op or problem(self, t, op) then return false end
    local dest = op == 'resume' and t.paused or target
    local ticket = { id = 'worldTour', name = op == 'resume' and 'Tour return point' or target.name,
      region = 'World Tour', latitude = dest.latitude, longitude = dest.longitude }
    if not self:book(ticket, true, true) then return false end
    self.booking.tour = op
    if self:atBooking(self.lastSample) then self:landAtBooking(''); return true end
    -- Keep a failed booking available for retry or cancellation on Relocate.
    return self:teleportToBooking()
  end

  function c:tourLanding(op)
    local t = state(self)
    if op == 'resume' then
      if not t or not t.paused then return end
      t.paused = nil
      self:cabCue('departure')
      self:showFlash('delivered', 'WORLD TOUR RESUMED', 'Back on your route.')
      self:autoSaveSoon('World Tour return')
    else
      reach(self, t and byId[t.stop] + 1 or 1, self.lastSample)
    end
  end

  function c:pauseTour(from)
    local t = state(self)
    if t and not t.paused and route[byId[t.stop]+1] and geo.valid(from) then
      t.paused = geo.copy(from)
      self:autoSaveSoon('World Tour pause')
    end
  end

  function c:tourDrive(before, here, metres)
    local t = state(self)
    if not t or t.paused or self.booking or self:awayFromJob() then return end
    local i = byId[t.stop] + 1
    local target = route[i]
    if not target then sponsor(self, t); return end
    t.metres = t.metres + metres
    if target.sea then sponsor(self, t); return end
    local point = marker(self, target, here)
    local distance = closest(before, here, point, metres)
    if distance <= radius then reach(self, i, point)
    else
      t.best = math.max(t.best, target.length - distance)
      sponsor(self, t)
    end
  end

  -- GPS to the next checkpoint, or to the ship's departure marker when waiting to board.
  function c:tourGps()
    local t = state(self)
    local here = self.lastSample
    local point, target = aim(self, t, geo.valid(here) and here or nil)
    if not point or not self.adapter.setDestination or self.booking or self.stranded then
      self.tourFeedback = 'The GPS cannot be set right now.'
      return false
    end
    local name = target.sea and ('World Tour: ship to ' .. target.name) or ('World Tour: ' .. target.name)
    local ok, why = self.adapter:setDestination(point, name)
    self.diag:event('gps', ok and ('tour:' .. target.id) or tostring(why), ok and 'I' or 'W')
    self.gpsTown, self.gpsContract, self.gpsDepot, self.gpsRun, self.gpsFeedback = nil, nil, nil, nil, nil; self.gpsJob = nil
    self.gpsMine, self.gpsPowerRun, self.gpsPickup = nil, nil, nil
    self.vipGpsId, self.vipRouteId = nil, nil
    self.tourFeedback = ok and (target.sea and 'The GPS is set to the departure marker for the ship to ' .. target.name .. '.'
      or 'The GPS is set to ' .. target.name .. '.')
      or string.format('Could not set the GPS. Paste %.5f, %.5f into the BeamNG.Earth map instead.', point.latitude, point.longitude)
    return ok == true
  end

  -- Every frame: a yellow light beam stands over where the tour goes next, once the player is within BEAM_METRES.
  function c:drawTourBeam()
    local t = state(self)
    local here = self.lastSample
    if not t or not self.adapter.drawBeam or self.booking or self.stranded or self.hire or self.trial
        or not geo.valid(here) then return end
    local point = aim(self, t, here)
    if point and geo.distance(here, point) <= BEAM_METRES then self.adapter:drawBeam(point, 'yellow') end
  end

  function c:tourDelivery(pay)
    local t = state(self)
    if t and not t.paused and route[byId[t.stop]+1] then
      t.jobs, t.earnings = t.jobs + 1, t.earnings + positive(pay)
    end
  end

  function c:tourView()
    local t = state(self)
    local i = t and byId[t.stop] or 0
    local target = route[i + 1]
    local op = action(t, target)
    local here = self.lastSample
    local earned, metres = progress(t)
    local paid = t and t.paid or 0
    local v = { count = #route, done = i, action = op, next = target and target.name,
      last = route[i] and route[i].name, paused = t and t.paused ~= nil, complete = not target,
      km = t and t.metres / 1000 or 0, jobs = t and t.jobs or 0, earnings = t and t.earnings or 0,
      percent = earned / 10, payment = reward, budget = steps * reward,
      prize = prize, prizePaid = t and t.prizePaid or false, directKm = total / 1000,
      sponsored = paid * reward, remaining = (steps - paid) * reward,
      outstanding = math.max(0, earned - paid) * reward,
      nextPercent = earned < steps and (earned + 1) / 10 or nil,
      nextKm = earned < steps and math.max(0, (earned + 1) * total / steps - metres) / 1000 or nil,
      booking = self.booking and self.booking.tour ~= nil, stops = stops, gpsNote = self.tourFeedback }
    if t and target and target.length > 0 then v.leg = math.min(99.9, 100*t.best/target.length) end
    if op then v.problem = problem(self, t, op) end
    if t and target and not t.paused and geo.valid(here) and not self.stranded then
      local point = aim(self, t, here)
      v.marker = geo.copy(point)
      v.distance = geo.distance(here, point)
      v.atPort = target.sea and v.distance <= radius
      local heading = geo.finite(here.heading) and here.heading or self.heading
      local bearing = geo.bearing(here, point)
      if bearing then v.arrow = (bearing - (heading or 0)) % 360 end
    end
    return v
  end
end

return M
