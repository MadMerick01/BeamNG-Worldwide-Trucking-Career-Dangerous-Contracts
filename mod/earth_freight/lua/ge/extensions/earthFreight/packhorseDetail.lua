-- The Waler's detail by distance. MadMerick's EF-2 Waler is a detailed model, most of it inside. This hides the
-- parts nobody can see from where the camera is: the cockpit and hold from NEAR metres, then the rivets, pipes and
-- brakes from FAR. It does so for every Waler in the game, other players' too, and only on this player's screen.
-- Everything is drawn until this says otherwise, so a missing game call only means full detail. The names are the
-- meshes in vehicles/ef_packhorse/ef_packhorse.jbeam.
local M = {}

M.MODEL = 'ef_packhorse'
M.NEAR, M.FAR = 90, 250          -- metres from the camera
M.SLACK = 0.9                    -- a part comes back this much closer than it went, so it doesn't flicker
M.LOOK_SECONDS = 0.25
M.AGAIN_SECONDS = 2              -- hidden parts are hidden again this often: a respawn or the game can show them
-- What goes at each distance. A name ending in * is every mesh that starts like it.
M.INSIDE = { 'efp_cockpit', 'efp_cabin', 'efp_needle_*' }
M.FINE = { 'efp_cab_fine', 'efp_body_fine', 'efp_tower_fine', 'efp_hook_c', 'efp_gear_*', 'efp_wheels_*' }

-- 0 = everything, 1 = without the inside, 2 = without the fine detail either.
function M.level(metres, now)
  local far, near = M.FAR, M.NEAR
  if (now or 0) >= 2 then far = far * M.SLACK end
  if (now or 0) >= 1 then near = near * M.SLACK end
  if metres >= far then return 2 end
  return metres >= near and 1 or 0
end

-- The full names of the meshes in a list, from the needles' names.
local needles = {}
for _, side in ipairs({ 'r', 'l' }) do
  for _, name in ipairs({ 'speed', 'rpm', 'alt_long', 'alt_short', 'heading', 'climb', 'power', 'turbine', 'oil_p', 'oil_t', 'hyd', 'volts', 'egt', 'lever', 'horizon', 'wings' }) do
    needles[#needles + 1] = name .. '_' .. side
  end
end
for _, name in ipairs({ 'fuel', 'clock_long', 'clock_short' }) do needles[#needles + 1] = name end
function M.meshes(list)
  local out = {}
  for _, name in ipairs(list) do
    local start = name:match('^(.*)%*$')
    if not start then out[#out + 1] = name
    else for _, tail in ipairs(start == 'efp_needle_' and needles or { 'fl', 'fr', 'rl', 'rr' }) do out[#out + 1] = start .. tail end end
  end
  return out
end
local INSIDE, FINE = M.meshes(M.INSIDE), M.meshes(M.FINE)

local function defaults()
  return {
    camera = function()
      if core_camera and core_camera.getPosition then return core_camera.getPosition() end
      return getCameraPosition()
    end,
    vehicles = function() return getAllVehiclesByType() end,
  }
end

function M.new(environment)
  local env = environment or defaults()
  local d, seen, wait = {}, {}, 0

  local function show(vehicle, list, on)
    for _, mesh in ipairs(list) do vehicle:setMeshAlpha(on and 1 or 0, mesh, false) end
  end

  function d:update(dt)
    wait = wait + (dt or 0)
    if wait < M.LOOK_SECONDS then return end
    local passed = wait
    wait = 0
    pcall(function()
      local camera, here = env.camera(), {}
      for _, vehicle in ipairs(env.vehicles() or {}) do
        if vehicle.jbeam == M.MODEL or (vehicle.getJBeamFilename and vehicle:getJBeamFilename() == M.MODEL) then
          local id, at = vehicle:getID(), vehicle:getPosition()
          local metres = math.sqrt((at.x - camera.x) ^ 2 + (at.y - camera.y) ^ 2 + (at.z - camera.z) ^ 2)
          local was = seen[id] or { level = 0, age = 0 }
          local level = M.level(metres, was.level)
          local age = was.age + passed
          if level ~= was.level or (level > 0 and age >= M.AGAIN_SECONDS) then
            show(vehicle, INSIDE, level < 1); show(vehicle, FINE, level < 2)
            age = 0
          end
          here[id] = { level = level, age = age }
        end
      end
      seen = here
    end)
  end

  return d
end

return M
