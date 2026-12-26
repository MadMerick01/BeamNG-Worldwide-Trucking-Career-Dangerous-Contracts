-- Holds the outside camera still behind the EF-4 rocket. The game's orbit camera trails whatever way its vehicle moves, like
-- a ball on a string. Going straight up the string hangs straight down, so the camera has no side to be on and spins about.
-- Here the string always lies flat, behind the rocket's front, and swings round slowly when the rocket turns. The player's own
-- turning and zooming of the camera work as ever. Only this player's screen changes, and only for this rocket.
--
-- It also gives the cockpit a view of the Earth. Falling belly first the cockpit's windows face space, so until the rocket
-- stands up again the cockpit camera looks from outside, above the nose, along the hull to the Earth below. A key turns it off.
local M = {}

M.MODEL = 'ef_rocket'
M.FOLLOW = 0.8                   -- how quickly it swings round behind the front: about this share of the way each second
M.FLAT = 0.6                     -- the front has to lie this flat to go by; lying on its belly the rocket's front points up

-- Points the string. cam = the game's orbit camera, data = what the game hands it each frame.
function M.steady(cam, data)
  local f = data.veh:getDirectionVector()
  local flat = math.sqrt(f.x * f.x + f.y * f.y)
  local x, y = cam.efX, cam.efY
  if not x then
    if flat < 0.01 then x, y = 0, 1 else x, y = f.x / flat, f.y / flat end
  elseif flat >= M.FLAT then
    local is = math.atan2(y, x)
    local off = (math.atan2(f.y, f.x) - is + math.pi) % (2 * math.pi) - math.pi
    is = is + off * (1 - math.exp(-M.FOLLOW * data.dt))
    x, y = math.cos(is), math.sin(is)
  end
  cam.efX, cam.efY = x, y
  -- What the camera looks at, worked out as it does: the reference node, and its offset turned with the rocket.
  local at, lean, long = data.pos, cam.camOffset2, (cam.relaxation or 3) * 1.01
  local ref = cam.refNodes and data.veh:getNodePosition(cam.refNodes.ref)
  local tx, ty, tz = at.x + (ref and ref.x or 0) + (lean and lean.x or 0), at.y + (ref and ref.y or 0) + (lean and lean.y or 0),
    at.z + (ref and ref.z or 0) + (lean and lean.z or 0)
  cam.camLastPos2:set(tx - x * long, ty - y * long, tz)
  cam.lockCamera = false         -- or it turns about whenever the rocket drifts the other way
end

M.ON, M.OFF = 0.6, 0.35            -- how far up its front points when the Earth view starts, and when it ends

-- Puts the cockpit's camera outside while the front points up at space.
function M.earth(cam, data, look)
  local f, u = data.veh:getDirectionVector(), data.veh:getDirectionVectorUp()
  cam.efEarth = f.z > (cam.efEarth and M.OFF or M.ON)
  if not cam.efEarth then return end
  local at, ref = data.pos, cam.refNodes and cam.refNodes.ref and data.veh:getNodePosition(cam.refNodes.ref)
  local lx, ly, lz = u.y * f.z - u.z * f.y, u.z * f.x - u.x * f.z, u.x * f.y - u.y * f.x         -- to its left
  local function out(x) return f[x] * 14 + u[x] * 21 + (x == 'x' and lx or x == 'y' and ly or lz) * 5 end
  local x, y, z = out('x'), out('y'), out('z')
  data.res.pos:set(at.x + (ref and ref.x or 0) + x, at.y + (ref and ref.y or 0) + y, at.z + (ref and ref.z or 0) + z)
  -- At a point just above the engines.
  data.res.rot = look(u.x * 2 - x, u.y * 2 - y, u.z * 2 - z)
end

local function defaults()
  return {
    vehicle = function() return getPlayerVehicle(0) end,
    cameras = function(id) return core_camera and core_camera.getCameraDataById and core_camera.getCameraDataById(id) end,
    look = function(x, y, z) return quatFromDir(vec3(x, y, z):normalized(), vec3(0, 0, 1)) end,
  }
end

function M.new(environment)
  local env = environment or defaults()
  local c = { earthView = true }
  -- Has each frame of this camera go through before (ahead of the camera's own work) or after.
  local function wrap(cam, before, after)
    local own = cam.update
    if cam.efWrapped or type(own) ~= 'function' then return end
    cam.efWrapped = true
    cam.update = function(self, data)
      if before then before(self, data) end
      local answer = own(self, data)
      if after then pcall(after, self, data) end
      return answer
    end
  end
  -- Every frame: the game makes a vehicle's cameras anew when it is changed.
  function c:update()
    pcall(function()
      local vehicle = env.vehicle()
      if not vehicle or not (vehicle.jbeam == M.MODEL or vehicle.getJBeamFilename and vehicle:getJBeamFilename() == M.MODEL) then return end
      for name, cam in pairs(env.cameras(vehicle:getID()) or {}) do
        if name == 'orbit' and cam.camLastPos2 then
          wrap(cam, function(self, data)
            -- While it settles after a reset the camera goes its own way.
            if self.cameraResetted == 0 and not self.target then pcall(M.steady, self, data) else self.efX = nil end
          end)
        elseif name == 'driver' or name == 'onboard.driver' or tostring(name):find('^occupant%.') then
          wrap(cam, nil, function(self, data)
            if c.earthView then M.earth(self, data, env.look) else self.efEarth = nil end
          end)
        end
      end
    end)
  end
  return c
end

return M
