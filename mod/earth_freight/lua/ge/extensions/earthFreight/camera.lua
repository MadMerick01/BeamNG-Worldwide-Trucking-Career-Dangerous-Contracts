-- The camera. The game's parts menu, a respawn and BeamNG.Earth's teleports can leave the player on
-- the free camera, or on the car's default camera, instead of the one they were driving with. While
-- they drive, the camera they use is remembered for each car (driver, chase, orbit...); after one of
-- those it is put back. A player who chose the free camera themselves (Shift+C) is left on it.
local M = {}

-- One-line settings. Tune these after testing in game.
-- After the parts menu closes, a respawn or an Insert, the camera is checked at these times
-- (seconds), as the game can turn the free camera back on a moment later.
M.CHECKS = { 0, 0.5, 1.5, 3 }
-- After a teleport lands, or the player is put in another car, for longer: Earth can keep the free
-- camera on while the terrain loads.
M.LONG_CHECKS = { 0, 0.5, 1.5, 3, 6, 10 }
-- The free camera on this long, with nothing of the game's or the mod's going on, is the player's
-- own choice.
M.FREE_CHOICE_SECONDS = 2
-- A teleport that lands this soon after the free camera came on turned it on itself (Earth's map
-- does), so it is not the player's choice.
M.TELEPORT_FREE_SECONDS = 30
-- A car put on another camera than the player's (as a respawn does) is only put back this long
-- after it started; later on, only the free camera is, so a player changing camera keeps their choice.
M.NAME_SECONDS = 2
-- Buy parts noted, but the car's own camera still on this long after: the menu never opened.
M.MENU_GONE_SECONDS = 5
-- A HUD rebuilt this soon after Buy parts was pressed is the menu opening, not closing.
M.PARTS_MENU_MIN_SECONDS = 1
-- After a menu closes, the camera the player had when they opened it is put back by name for this long, even over
-- another of the car's own cameras (the parts menu's close can leave the orbit camera on).
M.MENU_NAME_SECONDS = 4
-- After the menu closes a spawn may still be arriving. An open menu or pending bill
-- owns its snapshot for its whole lifetime. Only the trailing spawn grace is timed.
M.CARRY_SECONDS = 8
local preferenceFile = '/settings/earthFreight/drivingCamera.json'
local driving = {driver=true, orbit=true, relative=true, chase=true, hood=true, onboard=true, external=true}
-- Cameras the game's own menus use, never remembered as the player's: the free camera and the parts menu's close-up.
M.MENU_CAMERAS = { free = true, partFocus = true }

-- Which of the game's menus a UI screen name is: 'parts' for the parts menu (the old menu.vehicleconfig.* screens
-- and the new pause menu's pause.vehicle.configurationcombined), 'cars' for the vehicle menu (Buy new truck or
-- trailer, Ctrl+E), or nil.
function M.menuRoute(name)
  if type(name) ~= 'string' then return nil end
  local lower = name:lower()
  if lower:find('vehicleconfig', 1, true) or lower:find('vehicle.configuration', 1, true) then return 'parts' end
  -- menu.vehicles (older games), menu.vehiclesnew (the vehicle menu outside the new pause menu).
  if lower:find('vehicleselector', 1, true) or lower:find('menu.vehicles', 1, true) == 1 then
    return 'cars'
  end
  return nil
end

-- Whether a UI screen name is driving, not one of the game's menus.
function M.playRoute(name)
  if type(name) ~= 'string' or name == '' then return false end
  if M.menuRoute(name) then return false end
  local lower = name:lower()
  return lower ~= 'menu' and lower ~= 'pause' and lower:find('menu.', 1, true) ~= 1 and lower:find('pause.', 1, true) ~= 1
end

-- Which car the player is in: the same car keeps its id through a respawn, while the helicopter
-- or sightseeing car can take the car's id, so the model is part of it.
function M.carKey(vehicle)
  if type(vehicle) ~= 'table' or vehicle.id == nil then return nil end
  return tostring(vehicle.id) .. '|' .. tostring(vehicle.model or '')
end

-- Prefer explicit camera actions when the input system forwards them. Resolve
-- renamed bindings from the running game rather than relying on keyboard keys.
function M.cameraAction(action, aliases)
  if type(action) ~= 'string' then return false end
  if action == 'switch_camera' or action == 'toggleFreeCamera' or action:match('^camera_hotkey_%d$') then return true end
  if type(aliases) ~= 'table' then return false end
  local function matches(key)
    local entry = aliases[key]
    return type(entry) == 'table' and entry.replacement == action
  end
  if matches('switch_camera') then return true end
  for i = 0, 9 do if matches('camera_hotkey_' .. i) then return true end end
  return false
end

function M.attach(c, io)
  local function call(name, ...)
    local cam = c.camera
    if not cam or type(cam[name]) ~= 'function' then return nil end
    local ok, value = pcall(cam[name], ...)
    if ok then return value end
    return nil
  end

  function c:cameraFree() return call('isFree') == true end

  -- Keep the PC's driving mode out of career saves and BeamMP uploads.
  local saved
  if c.camera and io then
    local ok, data = pcall(function()
      if io.exists(preferenceFile) then return io.read(preferenceFile) end
    end)
    if ok and type(data) == 'table' and driving[data.mode] then saved = data.mode end
  end

  local function temporary()
    return c.onFoot or c.hire or c.trial or c.builder or (c.depot and c.depot.preview)
  end

  local function remember(name)
    if not driving[name] or temporary() or not c.arrived or not c.vehicleProvided then return end
    if name == saved or not io or c.pendingCar or c.pendingParts or c.secondHand or c.startModel then return end
    if c.cameraWriteAfter and c.clock < c.cameraWriteAfter then return end
    local ok, written = pcall(function()
      if not io.mkdir('/settings/earthFreight') then return false end
      local result = io.write(preferenceFile, {mode=name})
      if result ~= nil then return result end
      local check = io.read(preferenceFile)
      return type(check) == 'table' and check.mode == name
    end)
    if ok and written then saved = name else c.cameraWriteAfter = c.clock + 5 end
  end

  function c:resetCameraMemory()
    self.cameras, self.cameraCar, self.cameraCarry, self.partsCamera = {}, nil, nil, nil
    self.cameraChecks, self.cameraNameUntil, self.cameraMatched, self.cameraSettleAt = nil, nil, nil, nil
    self.cameraChosenFree, self.cameraFreeSince = nil, nil
    self.cameraInputAt = nil
    self.startCamera, self.startModel = saved, nil
  end

  -- Sample before the very first spawn, even when arrival and replacement happen in one tick.
  function c:noteStartCamera()
    if not self.camera or self.vehicleProvided or self.startCamera or temporary() or self:cameraFree() or self.partsCamera then return end
    local name = call('name')
    if driving[name] then self.startCamera = name end
  end

  function c:startingVehicle(model)
    if not self.startCamera or self.cameraChosenFree then return end
    self.startModel = model
  end

  function c:cameraInput()
    if self.partsCamera or temporary() then return end
    self.cameraChecks, self.cameraNameUntil, self.cameraMatched, self.cameraCarry = nil, nil, nil, nil
    self.cameraSettleAt = nil
    self.startCamera, self.startModel = nil, nil
    self.cameraInputAt = self.clock
  end

  c:resetCameraMemory()

  -- Whether this vehicle is the car the player drives (not a trailer, a thief or traffic).
  function c:playerCar(vehicleId)
    if vehicleId == nil then return false end
    local id = tostring(vehicleId)
    if self.ownedParts and tostring(self.ownedParts.id) == id then return true end
    return self.cameraCar ~= nil and self.cameraCar:match('^(.-)|') == id
  end

  -- Starts the camera checks: put back what the player had, at each of these times from now.
  -- teleport: Earth's teleport may have turned the free camera on, even long enough to look chosen.
  -- byName: put the remembered camera back by name at every check, not only in the first moment.
  function c:cameraSettle(times, teleport, byName)
    if not self.camera then return false end
    if teleport and self.cameraFreeSince and self.clock - self.cameraFreeSince < M.TELEPORT_FREE_SECONDS then
      self.cameraChosenFree = false
    end
    self.cameraMatched = nil
    local due = {}
    for i, after in ipairs(times or M.CHECKS) do due[i] = self.clock + after end
    -- Checks already waiting carry on as well.
    for _, at in ipairs(self.cameraChecks or {}) do
      if at > self.clock then due[#due + 1] = at end
    end
    table.sort(due)
    if byName then self.cameraNameUntil = math.max(self.cameraNameUntil or 0, due[#due] or self.clock) end
    -- The first check runs on the next tick, once the car the player is in has been read again.
    self.cameraChecks, self.cameraSettleAt = due, self.clock
    return true
  end

  -- Puts the player back on the camera they last used in this car, if they are not on it.
  function c:restoreCamera()
    if self.cameraChosenFree or temporary() or self.partsCamera then return false end
    local want = self.cameraCar and self.cameras[self.cameraCar] or nil
    local early = (self.cameraSettleAt ~= nil and self.clock - self.cameraSettleAt <= M.NAME_SECONDS)
      or (self.cameraNameUntil ~= nil and self.clock <= self.cameraNameUntil)
    if self:cameraFree() or (early and want and call('name') ~= want) then
      local back = call('backToCar', want) == true
      if back then self.cameraFreeSince = nil end
      return back
    end
    return false
  end

  -- Called every tick: remembers the camera the player drives with, and runs the checks.
  function c:watchCamera()
    if not self.camera then return end
    local sample = self.lastSample
    local key = sample and sample.valid and M.carKey(sample.vehicle) or nil
    local p, carry = self.partsCamera, self.cameraCarry
    -- A button press without a matching UI transition can be a failed menu open.
    if p and not p.seen and self.clock - p.at >= M.MENU_GONE_SECONDS and not self:cameraFree()
      and call('name') ~= 'partFocus' then
      self.partsCamera, self.cameraCarry, p, carry = nil, nil, nil, nil
    end
    local busy = p or self.pendingCar or self.pendingParts or self.secondHand
    if carry and not busy then
      carry.untilAt = carry.untilAt or self.clock + M.CARRY_SECONDS
      if self.clock > carry.untilAt then self.cameraCarry, carry = nil, nil end
    elseif carry then
      carry.untilAt = nil
    end
    if self.onFoot or (self.depot and self.depot.preview) then return end
    if key and self.trailerOut and (self.trailerOut.id == sample.vehicle.id or
      (self.train and self:trainVehicle(sample.vehicle.id))) then return end
    local changed = key and key ~= self.cameraCar
    -- Earth can take a long time to replace the stand-in. Wait for the target
    -- model, including a replacement that reuses both the model and ID.
    local startup = key and self.startModel and sample.vehicle.model == self.startModel and not temporary()
    local transfer = changed and carry ~= nil and not temporary()
    if startup then
      self.cameras[key] = self.startCamera
      self.startCamera, self.startModel = nil, nil
    elseif transfer then
      self.cameras[key] = carry.name
    end
    if key then self.cameraCar = key end
    if (changed or startup) and self.cameras[key] and not p then
      self:cameraSettle(M.LONG_CHECKS, true, startup or transfer)
    end
    if p or not key then return end
    -- Once the wanted mode has been seen, a new driving view takes precedence
    -- over retries. Orbit and free can also be delayed resets from BeamNG.
    local want = self.cameras[key]
    if self.cameraChecks and want and not self:cameraFree() and not temporary() then
      local current = call('name')
      if current == want then
        self.cameraMatched = want
        remember(want)
      elseif self.cameraMatched and driving[current] and current ~= 'orbit' then
        self:cameraInput()
      end
    end
    local checks = self.cameraChecks
    if checks then
      local ran = false
      while checks[1] and self.clock >= checks[1] do
        table.remove(checks, 1)
        if not ran then
          self:restoreCamera()
          if want and call('name') == want then self.cameraMatched = want; remember(want) end
          ran = true
        end
      end
      if not checks[1] then self.cameraChecks = nil end
      return
    end
    if self:cameraFree() then
      if self.cameraInputAt and self.clock - self.cameraInputAt < 0.5 then self.cameraChosenFree = true end
      self.cameraFreeSince = self.cameraFreeSince or self.clock
      if self.clock - self.cameraFreeSince >= M.FREE_CHOICE_SECONDS then self.cameraChosenFree = true end
      return
    end
    self.cameraFreeSince, self.cameraChosenFree = nil, false
    local name = call('name')
    if type(name) == 'string' and name ~= '' and not M.MENU_CAMERAS[name] then
      if self.cameraCarry and self.cameras[key] ~= name then self.cameraCarry = nil end
      self.cameras[key] = name
      remember(name)
    end
  end

  -- Starts carrying the player's camera over to a car they are about to buy (see watchCamera).
  function c:carryCamera()
    local name = self.cameraCar and self.cameras[self.cameraCar] or nil
    if self.cameraChosenFree or temporary() then self.cameraCarry = nil; return false end
    if not name then return false end
    self.startModel, self.startCamera = nil, nil
    self.cameraCarry = { name = name, untilAt = self.clock + M.CARRY_SECONDS }
    return true
  end

  -- The parts menu is opening, from Buy parts on the HUD or from the game (fromGame), as Ctrl+W does. Buy parts
  -- asks before the menu turns the free camera on, so a player on it already is seen to be.
  -- The vehicle menu (Buy new truck or trailer, Ctrl+E) is handled the same way (kind 'cars'), and the car picked there
  -- gets the camera too.
  function c:partsMenuOpening(fromGame, kind)
    local open = self.partsCamera
    if open then
      if fromGame then open.seen = true end
      if kind == 'cars' and not open.cars then open.cars = true end
      return true
    end
    if not fromGame and self:cameraFree() then self.cameraChosenFree = true end
    -- The menu's own free camera is not the player's.
    if not self.cameraChosenFree then self.cameraFreeSince = nil end
    if not fromGame and self.cameraCar and not self.cameraChecks and not temporary() then
      local name = call('name')
      if driving[name] then self.cameras[self.cameraCar] = name end
    end
    self.partsCamera = { at = self.clock, seen = fromGame == true, cars = kind == 'cars' }
    self.cameraChecks, self.cameraNameUntil = nil, nil
    self:carryCamera()
    return true
  end

  -- The parts menu closed: the game said so (fromGame), or the HUD was built again. The car's own
  -- camera back, unless the player was on the free camera before.
  function c:partsMenuClosed(fromGame)
    local p = self.partsCamera
    if not p then return false end
    if not fromGame and self.clock - p.at < M.PARTS_MENU_MIN_SECONDS then return false end
    -- The HUD is built again while the game's menu is still up, such as when the vehicle menu swaps the car: a menu
    -- the game said opened has closed only when the game says so.
    if not fromGame and p.seen then return false end
    self.partsCamera = nil
    if self.cameraChosenFree then return false end
    -- A car picked in the vehicle menu can still be arriving: it takes the camera for a moment more.
    if self.cameraCarry then self.cameraCarry.untilAt = self.clock + M.CARRY_SECONDS end
    self:cameraSettle(M.CHECKS, false, true)
    self.cameraNameUntil = math.max(self.cameraNameUntil or 0, self.clock + M.MENU_NAME_SECONDS)
    return true
  end
end

return M
