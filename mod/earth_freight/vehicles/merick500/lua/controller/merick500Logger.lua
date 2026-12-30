-- merick500Logger: a ride logger for MadMerick's Merick 500, so the bike can be tuned from what it really does in the
-- game. Numpad 5 starts and stops a log. While it runs it samples the bike 50 times a second and writes a CSV file to
-- the BeamNG user folder, in merick500_logs/. tools/merick500/analyse_log.py reads it.
--
-- Each row: time, speed, the bike's lean, pitch and turn rates, the rider's inputs, what the bike's own steering did,
-- each wheel's spin and sideways slip and the surface under it, suspension travel at both ends, how far the back axle
-- and the fork legs flex out of line, how far the rider's chest sways, how hard the bike is pushed up (landings), and
-- whether it is in the air or crashed. Distances are in millimetres, angles in degrees, speeds in m/s.
-- The vehicle side only samples; the game side (lua/ge/extensions/merick500Log.lua) writes the file.
local M = {}
M.type = 'auxiliary'
M.defaultOrder = 70

local RATE = 50                   -- samples a second
local FLUSH = 1                   -- seconds between writes
local MAX_TIME = 20 * 60          -- a log stops by itself after 20 minutes
local LEVERAGE = 2.81             -- rear wheel travel per unit of shock travel (make_jbeam.py prints it)

M.COLUMNS = { 't', 'speed', 'lean', 'pitch', 'leanRate', 'pitchRate', 'yawRate',
  'steerIn', 'throttleIn', 'brakeIn', 'foreIn', 'sideIn', 'barSteer', 'riderFore', 'riderSide', 'riderStand',
  'spinF', 'spinR', 'slideF', 'slideR', 'surfaceF', 'surfaceR', 'travelF', 'travelR',
  'axleFlex', 'forkFlex', 'chestSway', 'upG', 'air', 'crashed' }

local ids = {}
local rest = {}                   -- the shape as built, to measure flex and travel from
local logging, clock, since, sinceFlush, rows, file = false, 0, 0, 0, {}, nil
local last = {}                   -- previous sample, for rates

local function value(name) return tonumber(electrics.values[name]) or 0 end
local function pos(name) local id = ids[name] return id and obj:getNodePosition(id) or nil end
local function mid(a, b) local p, q = pos(a), pos(b) return (p and q) and (p + q) * 0.5 or nil end
local function say(words) if gui and gui.message then gui.message('Merick 500 logger: ' .. words, 4, 'merick500log') end end

-- The bike's own axes: forward, right and up, from its direction vectors.
local function axes()
  local f, u = obj:getDirectionVector():normalized(), obj:getDirectionVectorUp():normalized()
  return f, f:cross(u):normalized(), u
end

-- How far point p sits off the line through a and b, in metres, measured along dir.
local function offLine(p, a, b, dir)
  if not (p and a and b) then return 0 end
  local ab = b - a
  local len2 = ab:dot(ab)
  if len2 < 1e-9 then return 0 end
  local foot = a + ab * ((p - a):dot(ab) / len2)
  return (p - foot):dot(dir)
end

local function shape()
  local f, r = axes()
  local s = {}
  local ct, cbm, ax = mid('ctl', 'ctr'), mid('cbml', 'cbmr'), mid('axl', 'axr')
  local pv, ar, ht, rt = mid('pwl', 'pwr') or mid('pvl', 'pvr'), mid('arl', 'arr'), pos('ht'), pos('rt')
  s.travelF = (ct and ax) and (ct - ax):length() or 0
  s.travelR = (pos('st') and pos('lk')) and (pos('st') - pos('lk')):length() or 0
  s.axleFlex = (pv and ar and ht) and offLine(ar, ht, pv, r) or 0
  s.forkFlex = (ax and ct and cbm) and offLine(ax, ct, cbm, f) or 0
  s.chestSway = (rt and ht and pv) and offLine(rt, ht, pv, r) or 0
  return s
end

local function wheelInfo(name)
  local w
  for _, rot in pairs(wheels and wheels.wheelRotators or {}) do
    if rot.name == name then w = rot end
  end
  if not w then return 0, -1 end
  local spin = tonumber(w.wheelSpeed) or 0
  local surface = tonumber(w.contactMaterialID1) or -1
  return spin, surface
end

local function sideSlip(a, b, f, r, dt)
  local p = mid(a, b)
  if not p then return 0 end
  local world = obj:getPosition() + p
  local key = a .. b
  local before = last[key]
  last[key] = world
  if not before or dt <= 0 then return 0 end
  local v = (world - before) * (1 / dt)
  local along = v:dot(f)
  return math.deg(math.atan2(v:dot(r), math.max(math.abs(along), 0.5)))   -- slip angle, degrees
end

local function flush(final)
  if #rows > 0 or final then
    local chunk = table.concat(rows, '\n')
    rows = {}
    if obj.queueGameEngineLua then
      obj:queueGameEngineLua(string.format('extensions.load("merick500Log"); if merick500Log then merick500Log.append(%q, %q, %s) end',
        file, chunk, final and 'true' or 'false'))
    end
  end
  sinceFlush = 0
end

local function start()
  rest = shape()
  logging, clock, since, sinceFlush, rows, last = true, 0, 0, 0, {}, {}
  file = string.format('/merick500_logs/ride_%s.csv', os.date and os.date('%Y%m%d_%H%M%S') or tostring(math.floor(clock)))
  rows[1] = table.concat(M.COLUMNS, ',')
  say('recording to ' .. file .. '. Numpad 5 stops it.')
end

local function stop(why)
  if not logging then return end
  logging = false
  flush(true)
  say(why or ('saved ' .. file))
end

local function toggle()
  if logging then stop() else start() end
end

local function sample(dt)
  local f, r, u = axes()
  local v = obj:getVelocity()
  local speed = v:dot(f)
  local level = f:cross(vec3(0, 0, 1))
  if level:length() < 0.05 then level = r end
  level = level:normalized()
  local lean = math.deg(math.atan2(u:dot(level), u:dot(vec3(0, 0, 1))))
  local pitch = math.deg(math.asin(math.max(-1, math.min(1, f.z))))
  local yaw = math.deg(math.atan2(f.y, f.x))
  local rate = function(key, x)
    local before = last[key]
    last[key] = x
    if not before or dt <= 0 then return 0 end
    local d = x - before
    if key == 'yaw' then d = (d + 180) % 360 - 180 end
    return d / dt
  end
  local upV = v:dot(vec3(0, 0, 1))
  local upG = 1 + rate('upV', upV) / 9.81
  local spinF, surfF = wheelInfo('F')
  local spinR, surfR = wheelInfo('R')
  local now = shape()
  local mm = function(k) return ((now[k] or 0) - (rest[k] or 0)) * 1000 end
  local row = {
    clock, speed, lean, pitch, rate('lean', lean), rate('pitch', pitch), rate('yaw', yaw),
    value('steering_input'), value('throttle_input'), value('brake_input'), value('mx_fore_input'), value('mx_side_input'),
    value('mx_steer'), value('mx_rfore'), value('mx_rside'), value('mx_rstand'),
    spinF - speed, spinR - speed, sideSlip('axl', 'axr', f, r, dt), sideSlip('arl', 'arr', f, r, dt), surfF, surfR,
    -mm('travelF'), -mm('travelR') * LEVERAGE, mm('axleFlex'), mm('forkFlex'), mm('chestSway'), upG,
    value('mx_air'), value('mx_crashed') }
  for i, x in ipairs(row) do
    row[i] = (x ~= x or x == math.huge or x == -math.huge) and 'nan' or string.format('%.4g', x)
  end
  rows[#rows + 1] = table.concat(row, ',')
end

local function updateGFX(dt)
  if not logging or dt <= 0 or dt > 0.5 then return end
  clock, since, sinceFlush = clock + dt, since + dt, sinceFlush + dt
  if since >= 1 / RATE then
    sample(since)
    since = 0
  end
  if sinceFlush >= FLUSH then flush(false) end
  if clock >= MAX_TIME then stop('stopped after 20 minutes and saved ' .. file) end
end

local function init()
  ids = {}
  for _, n in pairs(v.data.nodes) do
    if n.name then ids[n.name] = n.cid end
  end
  logging = false
end

local function reset()
  last = {}                       -- Ctrl+R jumps the bike: don't count it as speed
end

M.init = init
M.reset = reset
M.updateGFX = updateGFX
M.toggle = toggle
M.start = start
M.stop = stop
M.isLogging = function() return logging end
return M
