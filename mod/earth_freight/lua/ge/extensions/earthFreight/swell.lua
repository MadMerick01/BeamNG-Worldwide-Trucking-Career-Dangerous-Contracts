-- The Kelpie's swell (docs/KELPIE.md): while a Kelpie is hired, the sea rolls with long waves it climbs and drops off
-- (MadMerick, 29 Dec: "id really like the kelpie to be able to go up and over real rolling waves").
-- The game's own water can lift its surface with three sine waves (shaders/common/water/waterV.hlsl): a point x, y (the
-- world's metres) rises by the sum of magnitude * sin(time * speed + x * dir.x + y * dir.y). This turns those on in every
-- WaterBlock and WaterPlane, and efKelpieDrive.lua lifts each of its nodes by the wave height where it is. The water's
-- own settings come back when the hire ends.
-- Rolling (MadMerick, 29 Dec: "do they roll through like real waves?"): the waves move, on the shader's clock, which
-- Lua can't read. The Kelpie uses its own sim time (obj:getSimTime) plus a sync the player sets on the hire card until
-- the boat rises with the crests they see. All three waves repeat every ROLL_PERIOD seconds (each one BEATS times), so
-- the sync only needs to go from 0 to ROLL_PERIOD. Standing (speed 0) needs no clock at all, and is the fallback.
-- A wave with speed s runs the opposite way to its bearing (the shader adds time * s to the phase).
-- Plain Lua apart from apply/restore, which are given the game's scenetree.
local M = {}

-- Each wave: its compass bearing (degrees; rolling, it comes from there), how far from crest to crest (m), how high a
-- crest is above the still water (m), and how many times it passes a point each ROLL_PERIOD (about a real swell's
-- pace: a 70 m swell takes 6.7 s). A long swell, a cross swell, and a shorter sea on top.
M.WAVES = {
  { bearing = 250, length = 70, height = 1.1, beats = 2 },
  { bearing = 200, length = 46, height = 0.5, beats = 2 },
  { bearing = 290, length = 24, height = 0.2, beats = 3 },
}
M.ROLL_PERIOD = 13.4             -- seconds before all three waves are back where they were
M.CLASSES = { 'WaterBlock', 'WaterPlane' }
M.EVERY = 2                      -- seconds between putting the swell back on (BeamNG.Earth makes new sea tiles)
M.MOST = 4                       -- the wave-size slider on the hire tab: 0 (calm) to this many times WAVES' heights
-- The swell as sailed (MadMerick, 29 Dec: "0.6 waves look really good... always have 0.6 rolling waves on"): a quarter
-- of WAVES' heights, 0.6 m crest to trough. Bigger rolling waves drift out of step with the boat: the shader's clock and
-- the Kelpie's sim time don't run at quite the same rate, and at this size it doesn't show.
M.DEFAULT = 0.25
M.FADE = 5                       -- seconds for the sea to go calm when the bow opens, and to come back when it shuts

-- A wave size from the slider, as a number from 0 to MOST, or nil.
function M.scale(x)
  x = tonumber(x)
  if not x or x ~= x then return nil end
  return math.max(0, math.min(M.MOST, x))
end

-- A sync from the hire card's slider, in seconds from 0 to ROLL_PERIOD, or nil.
function M.sync(x)
  x = tonumber(x)
  if not x or x ~= x then return nil end
  return math.max(0, math.min(M.ROLL_PERIOD, x))
end

-- The waves as the shader takes them: dir is the wave number along x and y (radians per metre), mag the height,
-- times scale (1 unless given), speed (radians per second) when rolling, else 0.
function M.shaderWaves(waves, scale, rolling)
  local out = {}
  scale = scale or 1
  for i, w in ipairs(waves or M.WAVES) do
    local k = 2 * math.pi / w.length
    local b = math.rad(w.bearing)
    out[i] = { x = k * math.sin(b), y = k * math.cos(b), mag = w.height * scale,
      speed = rolling and 2 * math.pi * (w.beats or 1) / M.ROLL_PERIOD or 0 }
  end
  return out
end

-- How far the surface is lifted at x, y (m) at time t (s, 0 unless given): the same sum the shader makes.
function M.height(waves, x, y, t)
  local h = 0
  for _, w in ipairs(waves) do h = h + w.mag * math.sin(x * w.x + y * w.y + (w.speed or 0) * (t or 0)) end
  return h
end

-- The Lua the Kelpie runs to feel them (efKelpieDrive.lua's swell), or to drop them with waves nil. sync (s) is added
-- to its own sim time to match the shader's clock.
function M.command(waves, sync)
  local parts = {}
  for _, w in ipairs(waves or {}) do
    parts[#parts + 1] = string.format('{x=%.6f,y=%.6f,mag=%.3f,speed=%.6f}', w.x, w.y, w.mag, w.speed or 0)
  end
  return "local c = controller.getController('efKelpieDrive') if c and c.swell then c.swell("
    .. (waves and ('{' .. table.concat(parts, ',') .. '}') or 'nil') .. string.format(', %.3f', sync or 0) .. ') end'
end

local function fields(obj)
  local f = { overall = obj:getField('overallWaveMagnitude', 0) }
  for i = 0, 2 do
    f[#f + 1] = { dir = obj:getField('waveDir', i), mag = obj:getField('waveMagnitude', i), speed = obj:getField('waveSpeed', i) }
  end
  return f
end

local function set(obj, f)
  obj:setField('overallWaveMagnitude', 0, tostring(f.overall))
  for i = 0, 2 do
    local w = f[i + 1]
    obj:setField('waveDir', i, w.dir)
    obj:setField('waveMagnitude', i, tostring(w.mag))
    obj:setField('waveSpeed', i, tostring(w.speed))
  end
  if obj.postApply then obj:postApply() end
end

local function vec2(text)
  local x, y = tostring(text or ''):match('^%s*(%S+)%s+(%S+)')
  return tonumber(x), tonumber(y)
end

-- Turns the swell on in every water object the scenetree has. saved keeps each one's own settings, by name, the first
-- time it is touched. Returns how many it set, and false when the game would not take the long waves: it made the
-- waves' directions one long (6.3 m from crest to crest), so the swell is taken off again and the Kelpie stays on flat
-- water. Also the coarsest grid the water is drawn on (m between its points): waves much shorter than a few of those
-- can't be seen, so it goes in the log for tuning.
function M.apply(scenetree, saved, waves)
  local count, ok, grid = 0, true, nil
  for _, class in ipairs(M.CLASSES) do
    for _, name in ipairs(scenetree.findClassObjects(class) or {}) do
      local obj = scenetree.findObject(name)
      if obj then
        if not saved[name] then saved[name] = fields(obj) end
        local f = { overall = 1 }
        for i, w in ipairs(waves) do
          f[i] = { dir = string.format('%.6f %.6f', w.x, w.y), mag = w.mag, speed = string.format('%.6f', w.speed or 0) }
        end
        set(obj, f)
        count = count + 1
        local g = tonumber(obj:getField('gridElementSize', 0))
        if g and (not grid or g > grid) then grid = g end
        local x, y = vec2(obj:getField('waveDir', 0))
        if x and y and math.abs(math.sqrt(x * x + y * y) - math.sqrt(waves[1].x ^ 2 + waves[1].y ^ 2)) > 0.01 then ok = false end
      end
    end
  end
  return count, ok, grid
end

-- Puts back each water object's own waves.
function M.restore(scenetree, saved)
  for name, f in pairs(saved) do
    local obj = scenetree.findObject(name)
    if obj then pcall(set, obj, f) end
    saved[name] = nil
  end
end

return M
