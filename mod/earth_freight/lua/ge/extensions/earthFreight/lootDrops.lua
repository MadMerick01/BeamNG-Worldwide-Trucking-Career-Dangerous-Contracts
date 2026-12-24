-- Loot drops (MadMerick, 24 Dec). Now and then on a delivery, helpful locals offer the player 2 free parts for their
-- truck: a drop about 5 km ahead, off road, under a blue light beam like CarKov's loot spots, with a pin on the Jobs
-- map and a card under the dash. Stopped at the beam, the player can fit each part there and then, for free. Parts
-- that are not fitted at the drop are gone: they are never stored, and can't be fitted later in the Garage.
-- A detour is normal driving: crashes and repairs cost what they always do, and the Tow button gets a stuck truck out.
-- The pure part is first; the controller's side (attach) below. The game calls are the garage's and pickupWorld's.
local location = require('earthFreight/location')
local M = {}

-- One-line settings. Tune these after testing in game.
-- A drop lands AHEAD_MIN to AHEAD_MAX metres ahead, within CONE degrees either side of the truck's heading, and within
-- TOWARD_DROP degrees of the way to the job's drop-off, so it is never behind the job.
M.AHEAD_MIN, M.AHEAD_MAX, M.CONE, M.TOWARD_DROP = 4500, 5500, 60, 90
-- Once the truck is within SETTLE_METRES the drop moves OFF_ROAD_MIN to OFF_ROAD_MAX metres off the nearest road, on
-- ground no steeper than MAX_SLOPE degrees and not in water, checked every SETTLE_SECONDS, at most TRIES times.
M.SETTLE_METRES, M.OFF_ROAD_MIN, M.OFF_ROAD_MAX, M.MAX_SLOPE = 1500, 40, 150, 15
M.SETTLE_SECONDS, M.TRIES = 1, 8
-- Every ROLL_KM driven on a job with no drop out, a new one comes with CHANCE: about one every 30 km.
M.ROLL_KM, M.CHANCE = 5, 1 / 6
-- No drop when the job's drop-off is under MIN_DROP_OFF_METRES away, nor within KEEP_CLEAR metres of the drop-off.
M.MIN_DROP_OFF_METRES, M.KEEP_CLEAR = 6000, 1000
-- The beam shows within BEAM_METRES. The parts can be fitted stopped (under STOPPED m/s) within FIT_METRES of it.
M.BEAM_METRES, M.FIT_METRES, M.STOPPED = 2000, 15, 1
-- Driving LEAVE_METRES away from the drop after reaching it ends it. A drop left BEHIND_METRES further away than the
-- truck ever came, behind it, goes; so does one not reached within LIFETIME_SECONDS.
M.LEAVE_METRES, M.BEHIND_METRES, M.LIFETIME_SECONDS = 50, 1000, 1200
-- The two parts: a body part, then one that isn't (what makes the truck go, stop and grip).
M.PARTS = { 'body', 'other' }
M.MESSAGE = 'Helpful locals have offered you 2 free parts for your truck. Drive to the marker to fit them.'

-- Parts. Every part slot on the truck can turn up, as in CarKov: its kind is the first of these whose word is in the
-- slot's type or name; else the slot's own description; else 'Body part'.
M.PART_KINDS = {
  { 'turbo', 'Turbo' }, { 'supercharger', 'Supercharger' }, { 'intake', 'Intake' }, { 'exhaust', 'Exhaust' },
  { 'ecu', 'Engine tune' }, { 'engine', 'Engine' }, { 'transmission', 'Gearbox' }, { 'differential', 'Differential' },
  { 'finaldrive', 'Final drive' }, { 'brake', 'Brakes' }, { 'coilover', 'Suspension' }, { 'spring', 'Springs' },
  { 'shock', 'Shocks' }, { 'swaybar', 'Anti-roll bars' }, { 'tire', 'Tyres' }, { 'wheel', 'Wheels' },
  { 'radiator', 'Radiator' }, { 'door', 'Door' }, { 'hood', 'Bonnet' }, { 'bonnet', 'Bonnet' }, { 'bumper', 'Bumper' },
  { 'fender', 'Wing panel' }, { 'tailgate', 'Tailgate' }, { 'trunk', 'Boot lid' }, { 'hatch', 'Hatch' },
  { 'mirror', 'Mirror' }, { 'headlight', 'Headlights' }, { 'taillight', 'Tail lights' }, { 'light', 'Lights' },
  { 'seat', 'Seat' }, { 'windshield', 'Windscreen' }, { 'glass', 'Glass' }, { 'spoiler', 'Spoiler' },
  { 'wing', 'Rear wing' }, { 'grille', 'Grille' }, { 'roof', 'Roof' }, { 'skin', 'Paint job' }, { 'paint', 'Paint job' },
  { 'interior', 'Interior' }, { 'dash', 'Dashboard' },
}
M.MECHANICAL = { Turbo = true, Supercharger = true, Intake = true, Exhaust = true, ['Engine tune'] = true, Engine = true,
  Gearbox = true, Differential = true, ['Final drive'] = true, Brakes = true, Suspension = true, Springs = true,
  Shocks = true, ['Anti-roll bars'] = true, Tyres = true, Wheels = true, Radiator = true }
function M.isBody(kind) return not M.MECHANICAL[kind] end
-- Never these, as in CarKov: what the truck can't drive or hold together without.
M.NEVER = { 'mount', 'steer', 'hitch', 'hub', 'fueltank', 'fuel', 'trailer', 'licenseplate', 'license_plate',
  'subframe', 'crossmember', 'axle', 'driveshaft', 'halfshaft', 'radsupport', 'radiator_support', 'core_support',
  'pedal', 'shifter', 'oilpan', 'oil_pan', 'flywheel', 'clutch', 'torqueconverter',
  -- Nor what changes a delivery: cargo boxes and tanks, what tows a trailer, and what cargo sits on.
  'cargo', 'tank', 'fifthwheel', 'fifth_wheel', 'pintle', 'coupler', 'coupling', 'kingpin', 'gooseneck', 'tow',
  'bed', 'deck', 'flatbed', 'tray', 'payload', 'ballast', 'rack', 'jato', 'rocket' }
-- Nor the frame or body shell: fitting one brings a whole truck's worth of parts with it. A slot is that when its name
-- or type has frame or chassis in it, or ends in _body (a trim or lettering one doesn't count).
function M.isFrame(s)
  s = tostring(s or ''):lower()
  if s:find('frame', 1, true) or s:find('chassis', 1, true) then return true end
  return s:match('_body$') ~= nil and not s:find('trim', 1, true) and not s:find('lettering', 1, true)
end

-- What kind of part goes in a slot, from its types, its name and its description; nil for one that never drops.
function M.kindOf(types, name, description)
  local words = {}
  for _, t in ipairs(types or {}) do words[#words + 1] = tostring(t):lower() end
  words[#words + 1] = tostring(name or ''):lower()
  for _, s in ipairs(words) do
    for _, never in ipairs(M.NEVER) do if s:find(never, 1, true) then return nil end end
    if M.isFrame(s) then return nil end
  end
  for _, k in ipairs(M.PART_KINDS) do
    for _, s in ipairs(words) do if s:find(k[1], 1, true) then return k[2] end end
  end
  if type(description) == 'string' and description ~= '' then
    local d = description:lower()
    for _, never in ipairs(M.NEVER) do if d:find(never, 1, true) then return nil end end
    if M.isFrame(d) then return nil end
    return description
  end
  return 'Body part'
end

-- Picks a slot and a part for it from slots ({ kind, options = { { part, name, value } }, value }), for want 'body' or
-- 'other': an upgrade worth more than what is fitted where the truck has one, else any part of that sort; any slot at
-- all when none is of that sort. skip: { [path] = true } for slots already used. Returns slot, option, or nil.
function M.choose(slots, want, random, skip)
  local fit, any = {}, {}
  for _, s in ipairs(slots or {}) do
    if not (skip and skip[s.path]) and #(s.options or {}) > 0 then
      any[#any + 1] = s
      if (want == 'body') == M.isBody(s.kind) then fit[#fit + 1] = s end
    end
  end
  local pool = #fit > 0 and fit or any
  if #pool == 0 then return nil end
  local order = {}
  for i = 1, #pool do order[i] = pool[i] end
  for i = #order, 2, -1 do local j = math.floor(random() * i) + 1; order[i], order[j] = order[j], order[i] end
  for _, s in ipairs(order) do
    local better = {}
    for _, o in ipairs(s.options) do if (o.value or 0) > (s.value or 0) then better[#better + 1] = o end end
    if #better > 0 then return s, better[math.min(#better, math.floor(random() * #better) + 1)] end
  end
  local s = order[1]
  return s, s.options[math.min(#s.options, math.floor(random() * #s.options) + 1)]
end

-- Signed degrees from bearing a round to bearing b, -180 to 180.
function M.turn(a, b) return ((b - a) % 360 + 540) % 360 - 180 end

-- Where a new drop goes: about AHEAD metres out within CONE of heading, toward the drop-off, at least KEEP_CLEAR from it.
-- nil when no such point turns up in TRIES goes, or the drop-off is too close.
function M.pick(here, heading, dropOff, random)
  if not location.valid(here) or not location.finite(heading) then return nil end
  local toDrop = location.valid(dropOff) and location.bearing(here, dropOff) or nil
  if toDrop and (location.distance(here, dropOff) or 0) < M.MIN_DROP_OFF_METRES then return nil end
  for _ = 1, M.TRIES do
    local bearing = (heading + (random() * 2 - 1) * M.CONE) % 360
    local metres = M.AHEAD_MIN + (M.AHEAD_MAX - M.AHEAD_MIN) * random()
    local point = location.destination(here, bearing, metres)
    if point and location.valid(point) and (not toDrop or math.abs(M.turn(toDrop, bearing)) <= M.TOWARD_DROP)
        and (not toDrop or (location.distance(point, dropOff) or 0) >= M.KEEP_CLEAR) then
      return { latitude = point.latitude, longitude = point.longitude }
    end
  end
  return nil
end

-- Where a drop at world x, y goes beside road ({ x, y, dx, dy, metres }, the nearest road): where it is when that is
-- already OFF_ROAD_MIN to OFF_ROAD_MAX metres off it, else that far off the road on the same side (either side when
-- it sits on the road). Returns x, y.
function M.offRoad(road, x, y, random)
  local metres = road.metres or 0
  if metres >= M.OFF_ROAD_MIN and metres <= M.OFF_ROAD_MAX then return x, y end
  local nx, ny = -(road.dy or 0), road.dx or 1
  local side = (x - road.x) * nx + (y - road.y) * ny
  if math.abs(side) < 1 then side = random() < 0.5 and -1 or 1 end
  side = side < 0 and -1 or 1
  local away = M.OFF_ROAD_MIN + 10 + (M.OFF_ROAD_MAX - M.OFF_ROAD_MIN - 40) * random()
  return road.x + nx * side * away, road.y + ny * side * away
end

-- Whether ground heights around a spot (centre, then the points spacing metres away) make it gentle enough to drive to.
function M.gentle(centre, around, spacing)
  if not location.finite(centre) then return false end
  local most = math.tan(math.rad(M.MAX_SLOPE)) * spacing
  for _, h in ipairs(around or {}) do
    if not location.finite(h) or math.abs(h - centre) > most then return false end
  end
  return true
end

function M.attach(c)
  local function dropOff(self)
    local load = self.load
    if not load then return nil end
    if load.drop then return load.drop end
    return self.jobDropSpot and self:jobDropSpot(true) or nil
  end

  -- Whether drops come now: on an ordinary delivery (fuel and power runs count), driving the truck, not on a Dangerous
  -- Contract, a beacon's package, a VIP run, a trial, a heli hire or an unpaid relocation.
  function c:lootAllowed()
    local load = self.load
    if not load or load.contract or load.beacon or self.vipRun or self.hire or self.trial or self.stranded then
      return false
    end
    return true
  end

  local function clear(self, why, note)
    if self.lootDrop then self.diag:event('loot_drop_' .. why, '') end
    self.lootDrop = nil
    if note then self.lootFeedback = note end
  end

  -- The world point of a drop, from the truck's world place: { x, y, z } relative to where it is.
  local function toWorld(me, here, point)
    local d, b = location.distance(here, point), location.bearing(here, point)
    if not d or not b then return nil end
    return me.x + math.sin(math.rad(b)) * d, me.y + math.cos(math.rad(b)) * d
  end

  -- Moves the drop off the nearest road onto gentle dry ground. True once placed, false when this go found no spot.
  local function settle(self, drop, here)
    local w = self.pickupWorld
    local me = w and w:where()
    if not me then return false end
    local x, y = toWorld(me, here, drop.point)
    if not x then return false end
    local road = w:road(x, y, me.z)
    if not road or not location.finite(road.metres) then return false end
    local nx, ny = M.offRoad(road, x, y, self.random)
    local again = w:road(nx, ny, me.z)
    if again and location.finite(again.metres) and again.metres < M.OFF_ROAD_MIN then return false end
    if w.ground then
      local h = w:ground(nx, ny, me.z)
      local around = {}
      for _, o in ipairs({ { 6, 0 }, { -6, 0 }, { 0, 6 }, { 0, -6 } }) do around[#around + 1] = w:ground(nx + o[1], ny + o[2], me.z) end
      if not M.gentle(h, around, 6) then return false end
      if w.wet and w:wet(nx, ny, h) then return false end
    end
    local dx, dy = nx - me.x, ny - me.y
    local spot = location.destination(here, (math.deg(math.atan2(dx, dy)) + 360) % 360, math.sqrt(dx * dx + dy * dy))
    if not (spot and location.valid(spot)) then return false end
    drop.point, drop.settled = { latitude = spot.latitude, longitude = spot.longitude }, true
    self.diag:event('loot_drop_settled', string.format('%.5f,%.5f', spot.latitude, spot.longitude))
    return true
  end

  -- The two parts at a drop, rolled once the player gets there.
  local function rollParts(self)
    if not (self.garage and self.garage.lootSlots) then return nil end
    local slots = self.garage:lootSlots()
    if not slots or #slots == 0 then return nil end
    local parts, skip = {}, {}
    for _, want in ipairs(M.PARTS) do
      local slot, option = M.choose(slots, want, self.random, skip)
      if slot then
        skip[slot.path] = true
        parts[#parts + 1] = { path = slot.path, part = option.part, name = option.name, kind = slot.kind,
          replaces = slot.replaces, value = option.value, wasValue = slot.value }
      end
    end
    return #parts > 0 and parts or nil
  end

  -- Every tick: new drops while driving a job, moving a drop off road as the truck nears, and ending old ones.
  function c:watchLoot(sample)
    -- A Fit whose respawn never came back: let the next one try.
    if self.lootFitting and self.clock - self.lootFitting.at > 20 then self.lootFitting = nil end
    local drop = self.lootDrop
    if not self:lootAllowed() then
      if drop then clear(self, 'ended') end
      self.lootLoad = nil
      return
    end
    local load = self.load
    if self.lootLoad ~= load then
      self.lootLoad, self.lootNextKm = load, (load.drivenKm or 0) + M.ROLL_KM
    end
    local here = sample and sample.valid and location.valid(sample) and sample or nil
    if not here then return end
    if not drop then
      if self.onFoot or (load.drivenKm or 0) < self.lootNextKm then return end
      self.lootNextKm = self.lootNextKm + M.ROLL_KM
      if self.random() >= M.CHANCE then return end
      local point = M.pick(here, sample.heading, dropOff(self), self.random)
      if not point then return end
      self.lootDrop = { point = point, at = self.clock, closest = location.distance(here, point) }
      self.lootFeedback = nil
      self.diag:event('loot_drop', string.format('%.5f,%.5f', point.latitude, point.longitude))
      self:toast('info', 'Loot drop', M.MESSAGE)
      return
    end
    local away = location.distance(here, drop.point)
    if not away then return end
    if drop.arrived then
      if away > M.LEAVE_METRES then clear(self, 'left', 'You drove away from the loot drop, so its parts are gone.') end
      return
    end
    drop.closest = math.min(drop.closest or away, away)
    if self.clock - drop.at > M.LIFETIME_SECONDS then
      return clear(self, 'expired', 'The locals gave up waiting at the loot drop.')
    end
    local heading = sample.heading
    local behind = location.finite(heading) and math.abs(M.turn(heading, location.bearing(here, drop.point) or heading)) > 90
    if away > drop.closest + M.BEHIND_METRES and behind then
      return clear(self, 'passed', 'You left the loot drop behind.')
    end
    if not drop.settled and away <= M.SETTLE_METRES and not self.onFoot then
      if drop.nextTry and self.clock < drop.nextTry then return end
      drop.nextTry, drop.tries = self.clock + M.SETTLE_SECONDS, (drop.tries or 0) + 1
      if not settle(self, drop, here) and drop.tries >= M.TRIES then
        return clear(self, 'unplaced', "The locals couldn't find anywhere to leave your parts, so this loot drop is off.")
      end
      return
    end
    if drop.settled and away <= M.FIT_METRES and not self.onFoot and (sample.speed or 0) < M.STOPPED then
      drop.parts = rollParts(self)
      if not drop.parts then return clear(self, 'no_parts', 'The locals had no parts that fit your truck.') end
      drop.arrived, drop.closed = true, nil
      self.diag:event('loot_drop_reached', tostring(#drop.parts) .. ' parts')
    end
  end

  -- Every frame: the blue beam over a drop within BEAM_METRES.
  function c:drawLootBeam()
    local drop, here = self.lootDrop, self.lastSample
    if not drop or not self.adapter.drawBeam or not (here and location.valid(here)) then return end
    if (location.distance(here, drop.point) or math.huge) <= M.BEAM_METRES then self.adapter:drawBeam(drop.point, 'blue') end
  end

  -- ✕ on the card: the drop is gone for good.
  function c:closeLoot()
    if not self.lootDrop then return false end
    clear(self, 'closed', nil)
    self.lootFeedback = nil
    return true
  end

  -- GPS to the road nearest the drop (the GPS can't route off road; the needle does the last stretch).
  function c:lootGps()
    local drop = self.lootDrop
    if not drop or not self.adapter.setDestination then return false end
    local ok = self.adapter:setDestination(drop.point, 'Loot drop')
    self.lootFeedback = ok and 'The GPS is set to the loot drop. Follow the needle for the last part, off road.'
      or string.format('Could not set the GPS. Paste %.5f, %.5f into the BeamNG.Earth map instead.', drop.point.latitude, drop.point.longitude)
    return ok == true
  end

  -- Why a part can't be fitted now, or nil.
  function c:lootFitProblem(part)
    local drop = self.lootDrop
    if not drop or not drop.arrived then return 'Stop at the loot drop first.' end
    if not part then return 'That part is gone.' end
    if part.fitted then return 'Already fitted.' end
    if self.lootFitting then return 'Fitting the other part. Wait a moment.' end
    if self.pendingParts or self.pendingCar then return 'Pay or undo your parts bill on the Garage tab first.' end
    if self.onFoot then return 'Get back in your truck first.' end
    if not (self.garage and self.garage.fitPart) or self.respawned or self.partsCheckDue then return 'Wait a moment.' end
    return nil
  end

  -- Fit: puts part n on the truck for free. The truck respawns where it stands; the parts check takes the new parts
  -- in as paid for, with no bill (workshop.lua's checkParts sees lootFitting).
  function c:lootFit(n)
    local drop = self.lootDrop
    local part = drop and drop.parts and drop.parts[n]
    local problem = self:lootFitProblem(part)
    if problem then self.lootFeedback = problem; return false end
    self:beforeRespawn()
    local before = self.ownedParts and self.ownedParts.config
    local ok, why = self.garage:fitPart(part.path, part.part)
    if not ok then
      self:respawnFailed()
      self.lootFeedback = 'Could not fit the ' .. tostring(part.name) .. '. Try again.'
      self.diag:event('loot_fit_failed', tostring(why), 'W')
      return false
    end
    self.lootFitting = { name = part.name, at = self.clock, before = before }
    part.fitted = true
    if self.trailerOut and self.garage.hitch then self.garage:hitch(self.trailerOut.id) end
    self.lootFeedback = 'Fitted the ' .. tostring(part.name) .. ' for free.'
    self.diag:event('loot_fit', tostring(part.part))
    return true
  end

  -- From the parts check, after a Fit: the truck with its new part, taken in as paid for. When the part takes the rig
  -- above the player's licence, the old setup goes back (also with no bill).
  function c:lootFitted(snapshot)
    local fitting = self.lootFitting
    self.lootFitting = nil
    self:adoptParts(snapshot)
    self:autoSaveSoon('your free part')
    self:photoSoon()
    if fitting.revert then return true end
    local class = self.rigClass and self:rigClass()
    local problem = class and self.licenceProblem and self:licenceProblem(class)
    if problem and fitting.before and self.garage.repair then
      self:beforeRespawn()
      local ok = self.garage:repair(fitting.before)
      if ok then
        self.lootFitting = { revert = true, at = self.clock }
        if self.trailerOut and self.garage.hitch then self.garage:hitch(self.trailerOut.id) end
        self.lootFeedback = 'The ' .. tostring(fitting.name) .. ' would take your rig above your licence, so the locals took it back.'
      else
        self:respawnFailed()
      end
    end
    return true
  end

  -- The card under the dash, and the Jobs map's pin.
  function c:lootView()
    local drop, here = self.lootDrop, self.lastSample
    if not drop then return self.lootFeedback and { note = self.lootFeedback, gone = true } or nil end
    local v = { at = location.copy(drop.point), message = M.MESSAGE, arrived = drop.arrived or nil, note = self.lootFeedback,
      secondsLeft = not drop.arrived and math.max(0, math.floor(M.LIFETIME_SECONDS - (self.clock - drop.at) + 0.5)) or nil,
      fitMetres = M.FIT_METRES, gpsAllowed = self.adapter.setDestination ~= nil or nil }
    if here and location.valid(here) then
      local metres, bearing = location.distance(here, drop.point), location.bearing(here, drop.point)
      v.distanceMetres = metres and math.floor(metres + 0.5)
      if bearing then
        v.direction = location.compassPoint(bearing)
        local heading = self.onFoot and here.cameraHeading or here.heading
        if location.finite(heading) then v.arrow = (bearing - heading) % 360 end
      end
    end
    if drop.parts then
      v.parts = {}
      for i, p in ipairs(drop.parts) do
        v.parts[i] = { n = i, name = p.name, kind = p.kind, replaces = p.replaces, value = p.value and math.floor(p.value + 0.5),
          fitted = p.fitted or nil, problem = not p.fitted and self:lootFitProblem(p) or nil }
      end
    end
    return v
  end

  -- A note left after a drop ended goes once the player has seen it.
  function c:dismissLootNote()
    if self.lootDrop then return false end
    self.lootFeedback = nil
    return true
  end
end

return M
