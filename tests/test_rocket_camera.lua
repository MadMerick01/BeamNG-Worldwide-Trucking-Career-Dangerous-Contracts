-- The outside camera behind the EF-4 rocket: a pretend orbit camera that trails its vehicle's movement as the game's does.
local dir = (arg[0]:match('^(.*)[/\\]') or '.')
package.path = dir .. '/../mod/earth_freight/lua/ge/extensions/?.lua;' .. package.path
local T = dofile(dir .. '/testlib.lua')
local R = require('earthFreight/rocketCamera')

local function V(x, y, z) return { x = x, y = y, z = z, set = function(s, a, b, c) s.x, s.y, s.z = a, b, c end } end
local class = {}; class.__index = class
-- The trailing part of the game's camera: it looks from the last end of a string of fixed length to the vehicle.
function class:update(data)
  local ref = data.veh:getNodePosition(1)
  local t = V(data.pos.x + ref.x, data.pos.y + ref.y, data.pos.z + ref.z)
  local x, y, z = t.x - self.camLastPos2.x, t.y - self.camLastPos2.y, t.z - self.camLastPos2.z
  local long = math.sqrt(x * x + y * y + z * z)
  self.camLastPos2:set(t.x - x / long * self.relaxation, t.y - y / long * self.relaxation, t.z - z / long * self.relaxation)
  self.yaw, self.flat, self.frames = math.atan2(y, x), math.sqrt(x * x + y * y) / long, (self.frames or 0) + 1
  return true
end
local function camera() return setmetatable({ camLastPos2 = V(0, 3, 0), relaxation = 3, refNodes = { ref = 1 }, cameraResetted = 0, lockCamera = true }, class) end

-- Climbs, wobbling by a millimetre or two, and returns the most the view swung between two frames.
local function climb(cam, front)
  local pos, last, worst = V(0, 0, 0), nil, 0
  local veh = { getNodePosition = function() return V(0, 0, 0) end, getDirectionVector = function() return front end }
  for i = 1, 4000 do
    pos:set(math.sin(i * 1.7) * 0.002, math.cos(i * 2.3) * 0.002, i * 7)
    cam:update({ veh = veh, pos = pos, dt = 0.01 })
    if i > 200 then
      if last then worst = math.max(worst, math.abs((cam.yaw - last + math.pi) % (2 * math.pi) - math.pi)) end
      last = cam.yaw
    end
  end
  return worst
end
T.check(climb(camera(), V(0, -1, 0)) > 0.5, 'left alone, it spins')

local model, cam = 'ef_rocket', camera()
local vehicle = { getID = function() return 7 end, getJBeamFilename = function() return model end }
local c = R.new({ vehicle = function() return vehicle end, cameras = function(id) return id == 7 and { orbit = cam } end })
c:update(); c:update()
T.check(climb(cam, V(0, -1, 0)) < 1e-3 and cam.flat > 0.999, 'now it holds still')
T.check(cam.frames == 4000 and cam.lockCamera == false, 'once a frame'); T.near(cam.yaw, -math.pi / 2, 1e-3, 'behind its front')
climb(cam, V(0, 0, 1)); T.near(cam.yaw, -math.pi / 2, 1e-3, 'on its belly it stays where it was')
climb(cam, V(1, 0, 0)); T.near(cam.yaw, 0, 1e-3, 'and follows when the rocket turns')
climb(cam, V(-1, 0, 0)); T.near(math.abs(cam.yaw), math.pi, 1e-2, 'right round too')
-- The cockpit: outside, looking down at the Earth, only while its front points up.
do
  local at, front, up = V(0, 0, 50000), V(0, -1, 0), V(0, 0, 1)
  local seat = { refNodes = { ref = 1 }, update = function(_, data) data.res.pos:set(1, 2, 3); data.res.rot = 'inside'; return true end }
  local k = R.new({ vehicle = function() return vehicle end, cameras = function() return { ['onboard.driver'] = seat } end, look = function(x, y, z) return { x = x, y = y, z = z } end })
  local veh = { getNodePosition = function() return V(0, 0, 0) end, getDirectionVector = function() return front end, getDirectionVectorUp = function() return up end }
  local function see() local res = { pos = V(0, 0, 0) }; T.check(seat:update({ veh = veh, pos = at, dt = 0.01, res = res }), 'it answers'); return res end
  k:update(); k:update(); T.eq(see().rot, 'inside', 'upright, in the seat')
  front, up = V(0, 0, 1), V(0, 1, 0)
  local res = see()
  T.check(res.pos.z > at.z + 10 and res.rot.z < 0 and res.rot.y < 0, 'belly first, above it and looking down')
  front = V(0, -0.86, 0.5); T.check(see().rot ~= 'inside', 'it does not flap'); front = V(0, -0.98, 0.2); T.eq(see().rot, 'inside', 'and back in')
  front, up = V(0, 0, 1), V(0, 1, 0); k.earthView = false; T.eq(see().rot, 'inside', 'turned off')
end
model, cam = 'pickup', camera(); c:update(); T.check(rawget(cam, 'update') == nil, 'other vehicles keep their own')
model, cam = 'ef_rocket', nil; c:update()
T.done('test_rocket_camera')
