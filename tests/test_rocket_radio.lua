-- Mission control on the EF-4 rocket's radio (earthFreightRocket/radio.lua): one call at a time, none asked for twice while it
-- waits, stale ones dropped, and the calls the flight makes by itself come once a flight. Every call has its file.
local dir = (arg[0]:match('^(.*)[/\\]') or '.')
local T = dofile(dir .. '/testlib.lua')
package.path = dir .. '/../mod/earth_freight/lua/vehicle/?.lua;' .. package.path
local R = require('earthFreightRocket/radio')

local n = 0
for id, line in pairs(R.LINES) do
  n = n + 1
  local f = io.open(dir .. '/../mod/earth_freight/vehicles/ef_rocket/sounds/radio/' .. id .. '.ogg', 'rb')
  T.check(f, id .. ' has its sound file'); if f then f:close() end
  T.check(type(line[1]) == 'string' and line[2] > 1 and line[2] < 6, id .. ' has its words and length')
end
T.eq(n, 37, "thirty-seven calls")

local function run(r, seconds, dt)
  local heard = {}
  dt = dt or 0.1
  for _ = 1, math.floor(seconds / dt + 0.5) do
    local id = R.update(r, dt)
    if id then heard[#heard + 1] = id end
  end
  return heard
end

-- One at a time, in order, each after the last has finished.
local r = R.new()
R.call(r, 'boost'); R.call(r, 'cutoff'); R.call(r, 'boost'); R.call(r, 'nonsense')
local heard = run(r, 0.1)
T.eq(#heard, 1, 'the first starts at once'); T.eq(heard[1], 'boost', 'boost first')
heard = run(r, R.LINES.boost[2] - 0.5)
T.eq(#heard, 0, 'nothing over it')
heard = run(r, 1)
T.eq(heard[1], 'cutoff', 'then the next'); T.eq(#r.queue, 0, 'and one waiting is not asked for twice')

-- A call left waiting too long is dropped.
r = R.new()
R.call(r, 'hired'); run(r, 0.1)
for _, id in ipairs({ 'boost', 'cutoff', 'belly' }) do R.call(r, id) end
heard = run(r, 30)
T.eq(table.concat(heard, ' '), 'boost cutoff', 'stale calls dropped')
-- On the pad only the newest waits: switches clicked quickly don't pile up.
r = R.new()
R.call(r, 'batt1'); run(r, 0.1)
for _, id in ipairs({ 'busa', 'cabin', 'arm' }) do R.call(r, id) end
R.call(r, 'fans')
T.eq(table.concat(run(r, 30), ' '), 'arm fans', 'the newest check, and calls off the pad keep their place')

-- What the flight does by itself, once a flight.
r = R.new()
local function watch(now, height, seconds)
  for _ = 1, math.floor((seconds or 0.1) / 0.1 + 0.5) do R.watch(r, now, height, 0.1) end
  local ids = {}
  for _, q in ipairs(r.queue) do ids[#ids + 1] = q.id end
  r.queue = {}
  return table.concat(ids, ' ')
end
T.eq(watch({ arc = 'climb', climb = 50 }, 300), '', 'nothing low in the climb')
T.eq(watch({ arc = 'climb', climb = 80 }, 900), 'lean', 'it turns onto its course')
T.eq(watch({ arc = 'climb', climb = 80 }, 2000), '', 'once')
T.eq(watch({ arc = 'coast', climb = 900, fixing = true }), 'belly correction', 'belly first as the coast begins, then a small correction')
T.eq(watch({ arc = 'coast', climb = -5, belly = true, fixing = true }), 'top', 'over the top')
T.eq(watch({ arc = 'coast', climb = -500, belly = true }), '', 'each once')
T.eq(watch({ arc = 'fall', glow = 1 }, 60000), 'glow', 'the glow')
T.eq(watch({ arc = 'fall', glow = 0 }, 50000, 2), '', 'a moment without it is not the end of it')
T.eq(watch({ arc = 'fall', glow = 2 }, 45000), '', 'the glow once')
T.eq(watch({ arc = 'fall', glow = 0 }, 30000, R.COOL + 0.5), 'cooled', 'through the heat')
T.eq(watch({ landed = true }, 0), '', 'landed')
T.eq(watch({ arc = 'climb', climb = 80 }, 900), 'lean', 'and the next flight has them all again')

T.done('test_rocket_radio')
