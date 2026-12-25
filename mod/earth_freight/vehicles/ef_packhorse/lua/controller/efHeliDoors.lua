-- efHeliDoors: the EF-2 Packhorse's two cockpit doors and its rear ramp (MadMerick's helicopter, docs/HELICOPTER.md).
-- Clicking a latch or pressing a key calls toggle(). Each door's place is one electrics value, 0 shut to 1 open, which
-- turns the door's mesh (the props in ef_packhorse.jbeam). The sounds follow that value, not the key press, so they
-- also play on another player's copy, where BeamMP brings the value in.
local M = {}
M.type = 'auxiliary'
M.defaultOrder = 61

-- seconds = how long it takes to open; node = the node its sounds come from.
M.DOORS = {
  l = { value = 'efh_door_l', seconds = 0.9, node = 'dl_out' },
  r = { value = 'efh_door_r', seconds = 0.9, node = 'dr_out' },
  ramp = { value = 'efh_ramp', seconds = 8, node = 'ramp_back', motor = true },
}
M.SOUNDS = '/vehicles/ef_packhorse/sounds/'
M.MOTOR_VOLUME, M.CLICK_VOLUME = 0.7, 0.8
M.MOTOR_HOLD = 0.25       -- seconds the ramp motor keeps going between moves: online they arrive in steps

local moving = {}         -- door name to where it is going, 0 or 1
local seen, quiet = {}, {}  -- each door's last place, and how long it has stood still
local sounds = {}

local function place(door) return tonumber(electrics.values[door.value]) or 0 end

local function nodeId(name)
  for _, n in pairs(v.data.nodes) do if n.name == name then return n.cid end end
end

-- A sound by name at a door, made the first time it is needed and kept.
local function sound(door, name, loop)
  local key = door.value .. name
  if sounds[key] == nil then
    local ok, id = pcall(function()
      return obj:createSFXSource2(M.SOUNDS .. name .. '.ogg', loop and 'AudioDefaultLoop3D' or 'AudioDefault3D', '',
                                  nodeId(door.node), 0)
    end)
    if not ok then log('W', 'efHeliDoors', 'no ' .. name .. ' sound: ' .. tostring(id)) end
    sounds[key] = ok and id or false
    if sounds[key] and loop then obj:setVolumePitchCT(id, 0, 1, 0, 0); obj:playSFX(id) end
  end
  return sounds[key]
end

local function click(door, name)
  local id = sound(door, name)
  if id then obj:setVolume(id, M.CLICK_VOLUME); obj:playSFX(id) end
end

local function hear(name, door, dt)
  local now, last = place(door), seen[name] or 0
  seen[name] = now
  if now ~= last then
    if last <= 0 then click(door, door.motor and 'ramp_latch' or 'door_open') end
    if now <= 0 then click(door, door.motor and 'ramp_latch' or 'door_close')
    elseif now >= 1 and door.motor then click(door, 'ramp_latch') end
    quiet[name] = 0
  else
    quiet[name] = (quiet[name] or math.huge) + dt
  end
  if door.motor and (now ~= last or sounds[door.value .. 'ramp_motor']) then
    local on = quiet[name] < M.MOTOR_HOLD and now > 0 and now < 1
    local id = sound(door, 'ramp_motor', true)
    if id then obj:setVolumePitchCT(id, on and M.MOTOR_VOLUME or 0, 1, 0, 0) end
  end
end

local function init()
  moving, seen, quiet = {}, {}, {}
  for _, door in pairs(M.DOORS) do electrics.values[door.value] = 0 end
end

local function updateGFX(dt)
  if not dt or dt <= 0 then return end
  for name, door in pairs(M.DOORS) do
    local to = moving[name]
    if to then
      local step = dt / door.seconds
      local at = place(door)
      at = to > at and math.min(to, at + step) or math.max(to, at - step)
      electrics.values[door.value] = at
      if at == to then moving[name] = nil end
    end
    hear(name, door, dt)
  end
end

-- Opens a door that is shut or closing, and the other way round. name = l, r or ramp. Not another player's.
local function toggle(name)
  local door = M.DOORS[name]
  if not door or v.mpVehicleType == 'R' then return end
  local to = moving[name] or (place(door) >= 0.5 and 1 or 0)
  moving[name] = 1 - to
end

-- Both cockpit doors with one key: shuts them if either is open.
local function toggleBoth()
  if v.mpVehicleType == 'R' then return end
  local open = false
  for _, name in ipairs({ 'l', 'r' }) do open = open or (moving[name] or place(M.DOORS[name])) > 0 end
  for _, name in ipairs({ 'l', 'r' }) do moving[name] = open and 0 or 1 end
end

M.init = init
M.reset = init
M.updateGFX = updateGFX
M.toggle = toggle
M.toggleBoth = toggleBoth

return M
