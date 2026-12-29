-- Hire EF-5 Kelpie (docs/KELPIE.md): MadMerick's tug barge as a hire, for now so players can practise sailing it and
-- driving onto its ramp (MadMerick, 27 Dec). Unlike the other hires it doesn't take the car's place: the player's truck
-- stays where it is parked, and the Kelpie comes out as a second vehicle in the nearest water deep enough for it,
-- within SEARCH_METRES, its bow towards the truck. Take the Kelpie's wheel and Back in my truck switch between the two;
-- Back to my car puts the player in their truck and takes the Kelpie away. It is a hire like the others (c.hire, with
-- kelpie = true): while it is out, jobs, the garage and saving wait, as they do in the Waler.
-- find() is plain Lua: it is given the truck's place in the game's world (x east, y north, metres) and a probe that says
-- how deep the water is at a point (earthAdapter's waterProbe, from BeamNG.Earth's sea tiles, lakes and rivers).
-- attach(c) adds the hire's methods to a controller made by core.new.
local location = require('earthFreight/location')
local pricing = require('earthFreight/pricing')
local heli = require('earthFreight/heli')
local distanceUnits = require('earthFreight/distanceUnits')
local swell = require('earthFreight/swell')
local M = {}

local dollars = pricing.dollars
-- A short distance in metres: '85 m'. Longer ones follow the player's km | mi switch (distanceUnits).
local function short(metres) return string.format('%.0f m', metres) end

M.BOAT = { model = 'ef_kelpie', key = 'kelpie', config = 'vehicles/ef_kelpie/kelpie.pc', name = 'Kelpie' }
M.SEARCH_METRES = 300            -- how far from the truck the water is looked for
M.STEP_METRES = 5                -- the water is looked at on a grid this fine
M.LENGTH_METRES = 48             -- the water it needs: 41.4 m by 10.4 m, with room round it
M.WIDTH_METRES = 16
M.MIN_DEPTH = 3                  -- its keel is 1.8 m down
M.CENTRE_HEIGHT = 3.8            -- the middle of its box above the water (keel 1.8 m down, wheelhouse roof 9.3 m up)
M.DROP_METRES = 0.3              -- put down this much above where it floats, so it settles in
M.SWITCH_METRES = 1500           -- Back in my truck and Back to my car work within this of the truck
M.RETURN_SECONDS = 10            -- how long the game gets to put the player back in their truck
M.DEEP = 99                      -- deeper than this, or no bottom found, it just says deep

-- The water at a cell of the grid, by its place on the grid.
local function key(i, j) return i * 4096 + j end

local function compass(dx, dy)
  if dx * dx + dy * dy < 1 then return nil end
  return location.compassPoint(math.deg(math.atan2(dx, dy)) % 360)
end

-- The water nearest the truck that the Kelpie fits in, or nil; and the nearest water of any depth, or nil.
-- car = { x, y } in the game's world; probe(x, y) = depth (metres, math.huge with no bottom in reach) and the water's
-- surface height there, or nil on dry land. The spot is { x, y, z = the surface, heading (degrees, the bow pointing at
-- the truck), depth (the shallowest under it), metres (from the truck), direction (a compass point from the truck) }.
function M.find(car, probe)
  if not (car and location.finite(car.x) and location.finite(car.y)) or type(probe) ~= 'function' then return nil end
  local step = M.STEP_METRES
  local n = math.floor(M.SEARCH_METRES / step)
  local depth, surface, cells, nearest = {}, {}, {}, nil
  for i = -n, n do
    for j = -n, n do
      local metres = math.sqrt(i * i + j * j) * step
      if metres <= M.SEARCH_METRES then
        local x, y = car.x + i * step, car.y + j * step
        local d, top = probe(x, y)
        if location.finite(top) and type(d) == 'number' and d > 0 then
          local k = key(i, j)
          depth[k], surface[k] = d, top
          if not nearest or metres < nearest.metres or (metres == nearest.metres and d > nearest.depth) then
            nearest = { x = x, y = y, metres = metres, depth = d, direction = compass(x - car.x, y - car.y) }
          end
          if d >= M.MIN_DEPTH then cells[#cells + 1] = { i = i, j = j, metres = metres } end
        end
      end
    end
  end
  table.sort(cells, function(a, b)
    if a.metres ~= b.metres then return a.metres < b.metres end
    if a.i ~= b.i then return a.i < b.i end
    return a.j < b.j
  end)
  local function at(x, y)
    local i, j = math.floor((x - car.x) / step + 0.5), math.floor((y - car.y) / step + 0.5)
    return depth[key(i, j)]
  end
  local along, across = math.ceil(M.LENGTH_METRES / step), math.ceil(M.WIDTH_METRES / step)
  for _, cell in ipairs(cells) do
    local x, y = car.x + cell.i * step, car.y + cell.j * step
    if cell.metres > 0 then
      local fx, fy = (car.x - x) / cell.metres, (car.y - y) / cell.metres
      local rx, ry = fy, -fx
      local least, fits = math.huge, true
      for a = 0, along do
        local u = -M.LENGTH_METRES / 2 + M.LENGTH_METRES * a / along
        for b = 0, across do
          local v = -M.WIDTH_METRES / 2 + M.WIDTH_METRES * b / across
          local d = at(x + fx * u + rx * v, y + fy * u + ry * v)
          if not d or d < M.MIN_DEPTH then fits = false; break end
          least = math.min(least, d)
        end
        if not fits then break end
      end
      if fits then
        return { x = x, y = y, z = surface[key(cell.i, cell.j)], heading = math.deg(math.atan2(fx, fy)) % 360,
          depth = least, metres = cell.metres, direction = compass(x - car.x, y - car.y) }, nearest
      end
    end
  end
  return nil, nearest
end

-- A depth in words: '6 m', or 'deep' for no bottom in reach.
function M.depthText(d)
  if not location.finite(d) or d > M.DEEP then return 'deep' end
  return short(d)
end

-- Where the spot is from the truck, in words: '85 m north-east'.
local function whereText(spot)
  return short(spot.metres) .. (spot.direction and (' ' .. spot.direction) or '')
end

-- What the player is told when there is no water the Kelpie fits in near them.
function M.noWater(nearest)
  local need = 'The Kelpie needs water at least ' .. short(M.MIN_DEPTH) .. ' deep and about '
    .. short(M.LENGTH_METRES) .. ' by ' .. short(M.WIDTH_METRES)
    .. ', within ' .. short(M.SEARCH_METRES) .. ' of your truck.'
  if not nearest then return 'No water near you. ' .. need .. ' Park by the sea, a lake or a wide river.' end
  return 'The nearest water is ' .. whereText(nearest) .. ', about ' .. M.depthText(nearest.depth) .. ' deep. ' .. need
    .. ' Park nearer deeper water.'
end

function M.attach(c)
  -- Why the Kelpie can't be hired now, or nil when it can.
  function c:kelpieProblem()
    if not self.profile or self.error or self.state ~= 'READY' or not self.arrived or not self.garage then
      return 'The Kelpie is unavailable right now.'
    end
    if not (self.garage.spawnBoat and self.garage.depotVehicleGeometry and self.adapter.waterProbe) then
      return 'This game can\'t bring the Kelpie out.'
    end
    if self.hire then
      return self.hire.trial and self:awayText() or self.hire.sightseeing and 'Return to your job first.'
        or 'You already have a ' .. self:craftName() .. '.'
    end
    local problem = self:testedProblem('kelpie', 'Kelpie') or self:leaveCarProblem('test the Kelpie')
    if problem then return problem end
    if not self:canAfford(heli.HIRE_FEE) then
      return 'Not enough money. A test costs ' .. dollars(heli.HIRE_FEE) .. ': you need '
        .. dollars(heli.HIRE_FEE - self.profile.progression.balance) .. ' more.'
    end
    return nil
  end

  -- Where a vehicle is in the game's world, or nil.
  function c:kelpieWhere(id)
    if not id or not self.garage or not self.garage.depotVehicleGeometry then return nil end
    local ok, g = pcall(self.garage.depotVehicleGeometry, self.garage, id)
    if ok and type(g) == 'table' and location.finite(g.x) and location.finite(g.y) then return g end
  end

  -- The water nearest the player's truck that the Kelpie fits in (M.find), and the nearest water of any depth.
  function c:kelpieWater()
    local car = self.ownedParts and self:kelpieWhere(self.ownedParts.id)
    if not car then return nil end
    local ok, probe = pcall(self.adapter.waterProbe, self.adapter, car.x, car.y, M.SEARCH_METRES + M.LENGTH_METRES)
    if not ok or type(probe) ~= 'function' then return nil end
    return M.find(car, probe)
  end

  -- Hire EF-5 Kelpie: the first press finds the water and asks to confirm; Confirm hire finds it again and puts the
  -- Kelpie there. The truck stays where it is.
  function c:hireKelpie()
    local problem = self:kelpieProblem()
    if problem then
      self.kelpieArmed, self.kelpieFeedback = false, problem
      return false
    end
    local spot, nearest = self:kelpieWater()
    if not spot then
      self.kelpieArmed, self.kelpieFeedback = false, M.noWater(nearest)
      self.diag:event('kelpie_no_water', nearest and string.format('%.0f m, %.1f m deep', nearest.metres, nearest.depth) or 'none')
      return false
    end
    if not self.kelpieArmed then
      self.kelpieArmed = true
      self.kelpieFeedback = 'Press Confirm test: testing the Kelpie is free. Test it for at least '
        .. math.floor(heli.TEST_SECONDS / 60) .. ' minutes, then press Back to my car, and you are paid ' .. dollars(heli.TEST_PAY)
        .. '. Each prototype can be tested once a day.'
        .. ' It comes out in the water ' .. whereText(spot) .. ' of you, ' .. M.depthText(spot.depth) .. ' deep, with its bow'
        .. ' towards you. Your truck stays where it is.'
      return false
    end
    self.kelpieArmed = false
    if self.endMaydayRun then self:endMaydayRun('heli') end
    local owned, boat = self.ownedParts, M.BOAT
    local h = { kelpie = true, stage = 'out', at = self.clock, model = boat.model, name = boat.name, craft = boat.name,
      carModel = owned.model, carId = owned.id, spot = location.copy(self.lastSample), water = spot,
      airborne = 0, rolls = 0, placing = true, test = 'kelpie' }
    self.hire = h
    local ok, id, why = pcall(self.garage.spawnBoat, self.garage, boat.model, boat.config, spot.x, spot.y,
      spot.z + M.CENTRE_HEIGHT + M.DROP_METRES, spot.heading)
    h.placing = nil
    if not ok or not id then
      self.hire = nil
      self.kelpieFeedback = 'Could not bring the Kelpie out. You have not been charged.'
      self.diag:event('kelpie_failed', tostring(ok and why or id), 'E')
      return false
    end
    h.boatId = id
    if heli.HIRE_FEE > 0 then self:spend(heli.HIRE_FEE, 'heli') end
    self:markTested('kelpie')
    self.kelpieFeedback = nil
    self.diag:event('kelpie_hired', string.format('%.0f m %s, %.1f m deep', spot.metres, tostring(spot.direction), spot.depth))
    self:showFlash('delivered', 'KELPIE HIRED', 'It is in the water ' .. whereText(spot) .. ' of you, with its bow towards'
      .. ' you. Press Take the Kelpie\'s wheel on the Hire EF-5 Kelpie tab to sail it, and Back in my truck to drive onto'
      .. ' it. In the Kelpie, W and S drive it, A and D steer, and O opens the bow ramp. Press Back to my car there when'
      .. ' you are done.')
    return true
  end

  -- Whether this vehicle is the hired Kelpie.
  function c:kelpieVehicle(id)
    local h = self.hire
    return h ~= nil and h.kelpie == true and id ~= nil and (id == h.boatId or h.placing == true)
  end

  -- Whether the player is at the Kelpie's wheel now.
  function c:kelpieAboard()
    local h, vehicle = self.hire, self.lastSample and self.lastSample.vehicle
    return h ~= nil and h.kelpie == true and vehicle ~= nil and vehicle.id ~= nil and vehicle.id == h.boatId
  end

  -- How far the Kelpie is from the truck, or nil.
  function c:kelpieApart()
    local h = self.hire
    local boat, car = self:kelpieWhere(h.boatId), self:kelpieWhere(h.carId)
    if not boat or not car then return nil end
    return math.sqrt((boat.x - car.x) ^ 2 + (boat.y - car.y) ^ 2), boat, car
  end

  -- Whether the truck stands on the Kelpie: its middle inside the boat's box, seen from above.
  function c:kelpieCarried()
    local h = self.hire
    local boat, car = self:kelpieWhere(h.boatId), self:kelpieWhere(h.carId)
    if not boat or not car or not location.finite(boat.heading) then return false end
    local bx, by = boat.cx or boat.x, boat.cy or boat.y
    local px, py = (car.cx or car.x) - bx, (car.cy or car.y) - by
    local r = math.rad(boat.heading)
    local along, across = px * math.sin(r) + py * math.cos(r), px * math.cos(r) - py * math.sin(r)
    return math.abs(along) <= (boat.halfLength or M.LENGTH_METRES / 2) and math.abs(across) <= (boat.halfWidth or M.WIDTH_METRES / 2)
  end

  -- Take the Kelpie's wheel, or Back in my truck: puts the player in the other one.
  function c:kelpieSwitch()
    local h = self.hire
    if not h or not h.kelpie or h.stage ~= 'out' then return false end
    if not self:kelpieAboard() then
      local ok = self.garage:enter(h.boatId)
      self.kelpieFeedback = not ok and 'Could not put you at the Kelpie\'s wheel. Try again in a moment.' or nil
      return ok == true
    end
    local apart = self:kelpieApart()
    if apart and apart > M.SWITCH_METRES then
      self.kelpieFeedback = 'Your truck is ' .. distanceUnits.metres(apart) .. ' away. Sail back within '
        .. distanceUnits.metres(M.SWITCH_METRES) .. ' of it first.'
      return false
    end
    local ok = self.garage:enter(h.carId)
    self.kelpieFeedback = not ok and 'Could not put you back in your truck. Try again in a moment.' or nil
    return ok == true
  end

  -- The Kelpie's controls on its hire card, the same as its keys: 'bow' (O), 'hold' (K, the autopilot) and 'walk' (U, step
  -- out on deck). They run in the Kelpie itself (efKelpieDrive.lua), which answers on screen. Walking needs you aboard.
  local CONTROLS = { bow = 'toggle', hold = 'hold', walk = 'stepOut' }
  function c:kelpieControl(which)
    local h = self.hire
    local call = CONTROLS[which]
    if not call or not h or not h.kelpie or h.stage ~= 'out' then return false end
    if which == 'walk' and not self:kelpieAboard() then
      self.kelpieFeedback = 'Take the Kelpie\'s wheel first, then step out on deck.'
      return false
    end
    if not (self.garage and self.garage.vehicleLuaIn) then return false end
    local ok = self.garage:vehicleLuaIn(h.boatId, string.format(
      "local c = controller.getController('efKelpieDrive') if c and c.%s then c.%s() end", call, call))
    self.kelpieFeedback = not ok and 'Could not reach the Kelpie. Try again in a moment.' or nil
    return ok == true
  end

  -- The wave-size slider on the hire tab (MadMerick, 29 Dec: "control wave size from small to huge, so we can test"):
  -- 0 is calm, 1 the swell as made, swell.MOST the biggest. The sea and the Kelpie take it at once.
  function c:kelpieWaves(scale)
    local h = self.hire
    scale = swell.scale(scale)
    if not scale or not h or not h.kelpie or h.stage ~= 'out' then return false end
    h.swellScale, h.swellAt = scale, nil
    self:kelpieSwell()
    return true
  end

  -- Calm for loading (MadMerick, 29 Dec: "when the player opens the bow ramp the waves stop... when the doors close the
  -- swell 0.6m starts again"): the Kelpie says when its bow starts to open and when it is shut again
  -- (efKelpieDrive.lua), and the swell fades out or back in over swell.FADE seconds.
  function c:kelpieBow(id, open)
    local h = self.hire
    if not h or not h.kelpie or h.boatId ~= id then return false end
    h.bowOpen = open and true or false
    return true
  end

  -- Back to my car with the Kelpie out (flights.lua's backToCar): the first press asks to confirm; then the player is put
  -- in their truck, where it stands, and the Kelpie is taken away. Not with the truck on board, as it would fall in.
  function c:kelpieBack(forced)
    local h = self.hire
    if h.stage == 'returning' then
      self.kelpieFeedback = 'Putting you back in your truck...'
      return false
    end
    if not forced and self:kelpieCarried() then
      self.backArmed = false
      self.kelpieFeedback = 'Drive your truck off the Kelpie first: it would fall in the water.'
      return false
    end
    local apart = self:kelpieApart()
    if not forced and self:kelpieAboard() and apart and apart > M.SWITCH_METRES then
      self.backArmed = false
      self.kelpieFeedback = 'Your truck is ' .. distanceUnits.metres(apart) .. ' away. Sail back within '
        .. distanceUnits.metres(M.SWITCH_METRES) .. ' of it first.'
      return false
    end
    if not forced and not self.backArmed then
      self.backArmed = true
      local left = self:testLeft(h)
      self.kelpieFeedback = 'Press Confirm: the Kelpie goes back and your test ends. You can test it again tomorrow.'
        .. (left and left > 0 and ' Test it for ' .. math.ceil(left / 60) .. ' more minutes first to be paid ' .. dollars(heli.TEST_PAY) .. '.' or '')
      return false
    end
    self.backArmed = false
    if not self:kelpieAboard() then return self:kelpieDone() end
    if not self.garage:enter(h.carId) then
      self.kelpieFeedback = 'Could not put you back in your truck. Press Back to my car again.'
      return false
    end
    h.stage, h.returnAt = 'returning', self.clock
    self.kelpieFeedback = nil
    return true
  end

  -- The hire is over: the Kelpie goes, and the player carries on in their truck.
  function c:kelpieDone(gone)
    local h = self.hire
    if h.boatId and not gone then self.garage:removeVehicle(h.boatId) end
    if self.adapter.swellOff then self.adapter:swellOff() end
    self.hire, self.kelpieFeedback = nil, nil
    -- A Kelpie that is gone (sunk or removed) ended its test early: no pay.
    self:showFlash('delivered', 'BACK IN YOUR TRUCK', gone and 'The Kelpie is gone, so your test is over and pays nothing.'
      or 'The Kelpie has gone back. Your truck is just as you left it.' .. self:payTest(h))
    self.diag:event('kelpie_returned', gone and 'gone' or '')
    return true
  end

  -- Called every tick while the Kelpie is out (flights.lua's watchHire).
  function c:watchKelpie()
    local h = self.hire
    local vehicle = self.lastSample and self.lastSample.valid and self.lastSample.vehicle
    if h.stage == 'returning' then
      if vehicle and vehicle.id == h.carId then return self:kelpieDone() end
      if self.clock - h.returnAt >= M.RETURN_SECONDS then
        h.stage = 'out'
        self.kelpieFeedback = 'Could not put you back in your truck. Press Back to my car again.'
      end
      return
    end
    -- Taken away in the game's own menus: the hire is over, once the player is in their truck.
    if self.garage.exists and not self.garage:exists(h.boatId) and vehicle and vehicle.id == h.carId then
      return self:kelpieDone(true)
    end
    self:kelpieSwell()
  end

  -- The swell (swell.lua): the sea rolls while the Kelpie is out, and the Kelpie is told the same waves, every
  -- swell.EVERY seconds as BeamNG.Earth makes new sea tiles. If the game won't take long waves, the water goes back to
  -- how it was and the Kelpie sails on flat water.
  function c:kelpieSwell()
    local h = self.hire
    if h.stage ~= 'out' or h.swellOff or not self.adapter.swellOn then return end
    -- How much of the swell is on: fading to 0 while the bow is open, back to 1 once it shuts; set every tick while it
    -- fades, so the sea goes calm smoothly.
    local level, want = h.swellLevel or 1, h.bowOpen and 0 or 1
    if level ~= want then
      local dt = self.clock - (h.swellTick or self.clock)
      level = want > level and math.min(want, level + dt / swell.FADE) or math.max(want, level - dt / swell.FADE)
      h.swellAt = nil
    end
    h.swellLevel, h.swellTick = level, self.clock
    if h.swellAt and self.clock - h.swellAt < swell.EVERY then return end
    h.swellAt = self.clock
    local waves = swell.shaderWaves(nil, (h.swellScale or swell.DEFAULT) * level, true)
    local count, took, grid = self.adapter:swellOn(waves)
    if not took then
      h.swellOff = true
      self.adapter:swellOff()
      self.diag:event('kelpie_swell_off', string.format('%d water objects, long waves not taken', count or 0), 'W')
      return
    end
    if not h.swellSent then
      self.diag:event('kelpie_swell', string.format('%d water objects, drawn every %s m', count, tostring(grid)))
    end
    h.swellSent = true
    if self.garage.vehicleLuaIn then self.garage:vehicleLuaIn(h.boatId, swell.command(waves, 0)) end
  end

  -- The Hire EF-5 Kelpie tab: before hiring.
  function c:kelpieView()
    local problem = self:kelpieProblem()
    return { name = M.BOAT.name, picture = heli.picture(M.BOAT), problem = problem, hireAllowed = problem == nil, armed = self.kelpieArmed == true,
      feedback = self.kelpieFeedback, searchMetres = M.SEARCH_METRES, minDepth = M.MIN_DEPTH,
      lengthMetres = M.LENGTH_METRES, widthMetres = M.WIDTH_METRES }
  end

  -- And with the Kelpie out.
  function c:kelpieHiredView()
    local h = self.hire
    local apart = self:kelpieApart()
    local aboard = self:kelpieAboard()
    return { kelpie = true, testLeft = self:testLeft(h), stage = h.stage, aboard = aboard, backArmed = self.backArmed,
      backAllowed = h.stage == 'out', switchAllowed = h.stage == 'out',
      apartMetres = apart, carried = (h.stage == 'out' and self:kelpieCarried()) or nil,
      switchMetres = M.SWITCH_METRES, feedback = self.kelpieFeedback,
      waves = h.swellScale or swell.DEFAULT, wavesMost = swell.MOST, wavesOff = h.swellOff or nil,
      wavesCalm = h.bowOpen or nil,
      waveMetres = math.floor(swell.WAVES[1].height * (h.swellScale or swell.DEFAULT) * 2 * 10 + 0.5) / 10 }
  end
end

return M
