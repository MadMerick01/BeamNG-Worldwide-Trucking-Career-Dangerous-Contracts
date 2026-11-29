-- The game side of a Time Trials run (trialRuns.lua's world): where the race car is, setting it down on the start
-- line, holding it still for the countdown, the GPS, and drawing the gates with BeamNG's own race markers. Written for
-- Earth Freight from its own spec; base-game calls only, every one guarded.
--
-- Gates are kept in latitude and longitude. BeamNG.Earth's world is a flat east-north-up frame (+x east, +y north)
-- around its anchor, which it moves as you drive. So a gate's place in the game is worked out fresh every frame from
-- where the car is now: the car's game position plus the gate's metres east and north of the car. Nothing is kept in
-- game positions, so an origin shift can't leave a gate behind.
--
-- The markers are BeamNG's scenario/race_marker loader's: createRaceMarker(true, 'sideColumnMarker') makes one that is
-- ours alone (the game's own races never clear it). Each takes setToCheckpoint({ pos, radius, normal }), setMode(mode)
-- and update(dt, dtSim) every frame, and clearMarkers() at the end. Modes: start and lap (green), default (red), next,
-- final (blue), hidden.
local trialTimer = require('earthFreight/trialTimer')
local M = {}

-- Which of BeamNG's race markers the gates use (scenario/raceMarkers/<name>.lua).
M.MARKER = 'sideColumnMarker'
-- The car is set down this far behind the start line, facing the first gate.
M.BEHIND_START = 2
-- A marker is moved when its gate's place in the game changes by more than this (an origin shift, or the car moving
-- the frame it's worked from).
M.MOVE_METRES = 0.05

local function defaults()
  return {
    vehicle = function() return getPlayerVehicle(0) end,
    point = function(x, y, z) return vec3(x, y, z) end,
    upright = function(dir) return quatFromDir(dir, vec3(0, 0, 1)) end,
    spawn = function() return rawget(_G, 'spawn') or (package.loaded and package.loaded.spawn) end,
    -- The height of the ground under a point, or nil where Earth hasn't loaded any yet.
    groundBelow = function(x, y, z)
      if not be or type(be.getSurfaceHeightBelow) ~= 'function' then return nil end
      local h = be:getSurfaceHeightBelow(vec3(x, y, z + 50))
      if type(h) ~= 'number' or h ~= h or h < -1e5 then return nil end
      return h
    end,
    -- BeamNG's race marker loader.
    markers = function()
      local ok, m = pcall(require, 'scenario/race_marker')
      return ok and type(m) == 'table' and type(m.createRaceMarker) == 'function' and m or nil
    end,
  }
end

local function finite(v) return type(v) == 'number' and v == v and v > -math.huge and v < math.huge end

-- What each marker shows for a run now: { gate, mode } for the next and the one after.
function M.plan(run)
  local track, state = run.track, run.state
  local cps = track.checkpoints
  local function modeOf(index)
    if index > #run.gates then return nil end
    if index == #run.gates then return track.type == 'circuit' and 'lap' or 'final' end
    return 'default'
  end
  if state == 'approach' or state == 'staged' then
    return { { gate = cps[1], mode = 'start' }, { gate = run.gates[1], mode = modeOf(1) } }
  end
  if state == 'running' then
    local after = run.next + 1
    return { { gate = run.gates[run.next], mode = modeOf(run.next) },
      { gate = run.gates[after], mode = run.gates[after] and 'next' or nil } }
  end
  return {}
end

-- adapter: the Earth adapter (its sample() gives the car's latitude and longitude, its setDestination the GPS).
function M.new(adapter, environment)
  local env = environment or defaults()
  local w = { adapter = adapter, frozen = false, shown = {} }

  local function call(object, name, ...)
    if object == nil then return nil end
    local ok, value = pcall(function(...) return object[name](object, ...) end, ...)
    if ok then return value end
    return nil
  end

  -- The race car now, in both frames: { lat, lon, alt, speed, pos = { x, y, z } }, or nil.
  local function here()
    local car = env.vehicle()
    if not car then return nil end
    local pos = call(car, 'getPosition')
    if not pos or not finite(pos.x) or not finite(pos.y) or not finite(pos.z) then return nil end
    local sample = adapter and adapter:sample()
    if type(sample) ~= 'table' or not sample.valid or not finite(sample.latitude) or not finite(sample.longitude) then return nil end
    local vel = call(car, 'getVelocity')
    local speed = vel and finite(vel.x) and math.sqrt(vel.x * vel.x + vel.y * vel.y + vel.z * vel.z) or 0
    -- Height above sea level only when Earth gives it: a game z is not one, and the timer then leaves heights out.
    local alt = finite(sample.altitude) and sample.altitude or nil
    return { lat = sample.latitude, lon = sample.longitude, alt = alt, speed = speed, pos = { x = pos.x, y = pos.y, z = pos.z },
      object = car }
  end

  function w:car()
    local c = here()
    self.last = c
    if not c then return nil end
    return { lat = c.lat, lon = c.lon, alt = c.alt, speed = c.speed }
  end

  -- A gate's place in the game now, from where the car is: { x, y, z }. On the ground under it when Earth has the
  -- ground there (the top one, near the car's height), else level with the car.
  function w:gatePos(gate, c)
    c = c or here()
    if not c or not gate then return nil end
    local east, north = trialTimer.offset({ lat = c.lat, lon = c.lon }, gate.lat, gate.lon)
    local x, y = c.pos.x + east, c.pos.y + north
    local z = c.pos.z
    if finite(gate.alt) and finite(c.alt) then z = c.pos.z + (gate.alt - c.alt) end
    local ground = env.groundBelow(x, y, z)
    if ground and math.abs(ground - z) < 30 then z = ground end
    return { x = x, y = y, z = z }
  end

  -- Whether Earth has loaded the world around the car: there is ground under it.
  function w:ready()
    local c = here()
    return c ~= nil and env.groundBelow(c.pos.x, c.pos.y, c.pos.z) ~= nil
  end

  -- Sets the car down on the start line, a little behind it, facing the way the start gate faces. A reset to the game.
  function w:placeAtStart(track)
    local c = here()
    local start = track and track.checkpoints and track.checkpoints[1]
    if not c or not start then return false end
    local h = math.rad(start.heading or 0)
    local fx, fy = math.sin(h), math.cos(h)
    local at = self:gatePos(start, c)
    if not at then return false end
    local x, y = at.x - fx * M.BEHIND_START, at.y - fy * M.BEHIND_START
    local z = env.groundBelow(x, y, at.z) or at.z
    local s = env.spawn()
    local ok = pcall(function()
      local pos, rot = env.point(x, y, z), env.upright(env.point(fx, fy, 0))
      if type(s) == 'table' and type(s.safeTeleport) == 'function' then
        s.safeTeleport(c.object, pos, rot)
      else
        c.object:setPositionRotation(x, y, z + 0.5, rot.x, rot.y, rot.z, rot.w)
      end
    end)
    if ok and self.frozen then self:refreeze() end
    return ok
  end

  -- Holds the car still (the countdown) or lets it go: only told to the car when it changes.
  function w:freeze(on)
    on = on and true or false
    if on == self.frozen then return end
    self.frozen = on
    local car = env.vehicle()
    if car then call(car, 'queueLuaCommand', 'controller.setFreeze(' .. (on and 1 or 0) .. ')') end
  end
  -- A reset lets the car go: held again when it should be.
  function w:refreeze()
    if not self.frozen then return end
    local car = env.vehicle()
    if car then call(car, 'queueLuaCommand', 'controller.setFreeze(1)') end
  end

  -- The GPS to a checkpoint. nil leaves Earth's GPS as it is (the job's comes back with the player's own car).
  function w:gps(cp, name)
    if not cp or not adapter or not adapter.setDestination then return false end
    return adapter:setDestination({ latitude = cp.lat, longitude = cp.lon }, name) == true
  end

  -- ----- The markers -----
  -- Two of ours, reused: the next gate and the one after (before GO: the start and the first gate).
  local function marker(i)
    w.markers = w.markers or {}
    if w.markers[i] ~= nil then return w.markers[i] or nil end
    local loader = env.markers()
    local ok, m = false, nil
    if loader then ok, m = pcall(loader.createRaceMarker, true, M.MARKER) end
    w.markers[i] = ok and type(m) == 'table' and m or false
    return w.markers[i] or nil
  end

  -- Puts marker i on gate (or hides it) in mode.
  local function show(i, gate, mode, c, dt, dtSim)
    local m = marker(i)
    if not m then return end
    local was = w.shown[i] or {}
    if not gate then
      if was.mode ~= 'hidden' then pcall(m.setMode, m, 'hidden') end
      w.shown[i] = { mode = 'hidden' }
      pcall(m.update, m, dt, dtSim)
      return
    end
    local at = w:gatePos(gate, c)
    if not at then return end
    local moved = was.gate ~= gate or not was.at or w.rebasedSince
      or math.abs(was.at.x - at.x) + math.abs(was.at.y - at.y) + math.abs(was.at.z - at.z) > M.MOVE_METRES
    if moved then
      local h = math.rad(gate.heading or 0)
      pcall(m.setToCheckpoint, m, { pos = env.point(at.x, at.y, at.z), radius = (gate.width or 12) / 2,
        normal = env.point(math.sin(h), math.cos(h), 0) })
    end
    if moved or was.mode ~= mode then pcall(m.setMode, m, mode) end
    w.shown[i] = { gate = gate, at = at, mode = mode }
    pcall(m.update, m, dt, dtSim)
  end

  -- Every frame: the markers where the run's gates are now. dt and dtSim for the markers' own fading.
  function w:draw(run, dt, dtSim)
    local c = self.last or here()
    local plan = run and M.plan(run) or {}
    for i = 1, 2 do
      local p = plan[i]
      show(i, p and p.mode and p.gate or nil, p and p.mode, c, dt or 0, dtSim or 0)
    end
    self.rebasedSince = nil
  end

  -- BeamNG.Earth moved its world: every marker is put back on its gate next frame.
  function w:rebased() self.rebasedSince = true end

  -- The run is over: the markers go, and the car is let go.
  function w:clear()
    for _, m in pairs(self.markers or {}) do
      if m then pcall(m.clearMarkers, m) end
    end
    self.markers, self.shown = nil, {}
    self:freeze(false)
  end

  return w
end

return M
