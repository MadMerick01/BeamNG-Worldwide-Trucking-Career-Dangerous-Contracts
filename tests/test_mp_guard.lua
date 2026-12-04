local T = dofile((arg[0]:match('^(.*)[/\\]') or '.') .. '/testlib.lua')
local guard = require('earthFreight/mpGuard')

-- A car handle as BeamMP keeps it: once its car is gone, calling a function on it raises the game's error.
local function car(id)
  local h = { id = id, gone = false }
  function h:getID()
    if self.gone then error('Attempted to call a function on an object that no longer exists') end
    return self.id
  end
  function h:queueLuaCommand() if self.gone then error('Attempted to call a function on an object that no longer exists') end end
  return h
end

-- BeamMP's MPVehicleGE and one of its sync ticks (positionGE's), reading the list through the table's field.
local function beammp()
  local truck, trailer = car(11), car(12)
  local objects = { ['0-0'] = truck, ['0-1'] = trailer }
  local mp = {}
  function mp.getPlayerVehicleObjects() return objects end
  local function tick()
    for _, v in pairs(mp.getPlayerVehicleObjects(0)) do if v then v:queueLuaCommand('positionVE.getVehicleRotation()') end end
  end
  return mp, objects, truck, trailer, tick
end

do
  T.check(guard.alive(car(1)), 'a car in the world is alive')
  local gone = car(2); gone.gone = true
  T.check(not guard.alive(gone), 'a gone one is not')
  T.check(not guard.alive(nil), 'nor is nothing')
  T.eq(guard.prune(nil), 0, 'no list: nothing to drop')
end

do
  local mp, objects, truck, trailer, tick = beammp()
  trailer.gone = true
  T.check(not pcall(tick), 'without the guard, a gone trailer stops the sync with the error from the report')
  local dropped = 0
  T.check(guard.install(mp, function(n) dropped = dropped + n end), 'the guard goes on')
  T.check(pcall(tick), 'with it, the sync goes on')
  T.eq(objects['0-1'], nil, 'the gone trailer is dropped from the list')
  T.eq(objects['0-0'], truck, 'the truck stays')
  T.eq(dropped, 1, 'and the drop is told once')
  local wrapped = mp.getPlayerVehicleObjects
  T.check(guard.install(mp), 'putting it on again is fine')
  T.eq(mp.getPlayerVehicleObjects, wrapped, 'and does not wrap it twice')
  truck.gone = true
  T.check(pcall(tick), 'the truck gone too: still no crash')
  T.eq(next(objects), nil, 'the list is empty')
end

do
  T.check(not guard.install(nil), 'single player: nothing to guard')
  T.check(not guard.install({}), 'nor a BeamMP without the list')
  -- BeamMP reloading its extension brings the plain function back: the next frame guards it again.
  local mp, objects, _, trailer, tick = beammp()
  guard.install(mp)
  mp.getPlayerVehicleObjects = function() return objects end
  trailer.gone = true
  guard.install(mp)
  T.check(pcall(tick), 'guarded again after a reload')
end

T.done("mp guard")
