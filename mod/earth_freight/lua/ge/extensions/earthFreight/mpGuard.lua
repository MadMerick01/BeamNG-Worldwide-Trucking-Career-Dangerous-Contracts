-- Keeps BeamMP from crashing on a car of the player's that is gone.
--
-- BeamMP keeps a handle on each of the player's own cars, and several times a second its sync (positionGE, nodesGE,
-- MPInputsGE, MPElectricsGE, MPPowertrainGE) calls a function on every one of them, read through
-- MPVehicleGE.getPlayerVehicleObjects. A car taken out of the world without BeamMP dropping its handle (the trailer
-- Recover rig takes off, the walking mode's unicycle put away by Tow car here, a car spawned and removed again before
-- the server answered) then stops the game with "Fatal Lua Error: positionGE.lua:47: Attempted to call a function on
-- an object that no longer exists" (SubaruSeiya on MadMerick's server, 5 Dec, pressing Stuck?). So that list is read
-- through prune(), which drops any handle whose car is gone before BeamMP uses it. Only BeamMP's own list of handles
-- changes; nothing is sent and no car is touched. No game globals here: core.lua gives install() BeamMP's table.
local M = {}

-- Whether the handle still has its car: calling a function on a gone one raises an error, which pcall catches.
function M.alive(vehicle)
  if vehicle == nil then return false end
  local ok, id = pcall(function() return vehicle:getID() end)
  return ok and id ~= nil
end

-- Drops the handles of gone cars from a list of them (BeamMP's, changed in place). Returns how many it dropped.
function M.prune(objects)
  if type(objects) ~= 'table' then return 0 end
  local dropped = 0
  for key, vehicle in pairs(objects) do
    -- Setting a key already in the table to nil is allowed while going through it with pairs.
    if not M.alive(vehicle) then
      objects[key] = nil
      dropped = dropped + 1
    end
  end
  return dropped
end

-- Puts prune() in front of MPVehicleGE.getPlayerVehicleObjects. mp is BeamMP's MPVehicleGE (nil in single player).
-- Called every frame: BeamMP reloading its extension brings the plain function back, and this puts the guard on again.
-- onDrop(count) is told when handles were dropped. Returns true when the guard is on.
function M.install(mp, onDrop)
  if type(mp) ~= 'table' or type(mp.getPlayerVehicleObjects) ~= 'function' then return false end
  if mp.getPlayerVehicleObjects == rawget(mp, '_earthFreightGuard') then return true end
  local original = mp.getPlayerVehicleObjects
  local guard = function(...)
    local objects = original(...)
    local ok, dropped = pcall(M.prune, objects)
    if ok and dropped > 0 and onDrop then pcall(onDrop, dropped) end
    return objects
  end
  mp.getPlayerVehicleObjects = guard
  rawset(mp, '_earthFreightGuard', guard)
  return true
end

return M
