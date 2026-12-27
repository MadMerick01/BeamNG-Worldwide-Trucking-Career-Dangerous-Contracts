-- earthFreightRocket/cockpit: the switches the pilots of MadMerick's EF-4 test rocket get to work (docs/ROCKET.md). Before
-- a flight, the pre-flight checks on the overhead panel, one after another, and then a countdown to lift-off. In the long
-- coast over the top, now and then a small job: a light comes on and one switch puts it right. Nothing here moves the rocket
-- or scores anything (MadMerick, 27 Dec: "no scoring for now", "not too busy"): a missed job sorts itself out. Pure Lua, no
-- game calls: efRocketFlight.lua plays the sounds and says the words.
local M = {}

-- The pre-flight checks, in order. switch: its words on the overhead panel (rocket_gauges.py's OVER_ROWS). sound: what it
-- plays (SOUNDS in efRocketFlight.lua), each a step in waking the rocket up before its engines light.
M.CHECKS = {
  { id = 'batt1', switch = 'BATT 1', name = 'Batteries', ask = 'Switch on BATT 1 to wake the rocket up.',
    done = 'batteries on. The cockpit hums into life.', sound = 'power' },
  { id = 'busa', switch = 'BUS A', name = 'Flight computers', ask = 'Switch on BUS A to start the flight computers.',
    done = 'flight computers starting up.', sound = 'computer' },
  { id = 'cabin', switch = 'CABIN', name = 'Cabin air', ask = 'Switch on CABIN to pressurise the cabin.',
    done = 'cabin pressurised. Listen to the air coming in.', sound = 'cabin' },
  -- The landing site (MadMerick, 28 Dec: "choose the destination as part of the launch"): the HUD shows the map, and its
  -- Confirm flips this one. hud: there is no switch for it on the overhead panel.
  { id = 'dest', switch = 'MAP', name = 'Destination', ask = 'Pick where to land on the MAP, or leave it to land back here, then press Confirm.',
    done = 'destination set.', sound = 'computer', hud = true },
  { id = 'arm', switch = 'ARM', name = 'Engines armed', ask = 'Switch on ARM to arm the engines and spin up the fuel pumps.',
    done = 'engines armed, fuel pumps spinning up.', sound = 'pumps' },
}
M.COUNT = 10                     -- seconds of countdown from W to lift-off
M.IGNITE_AT = 3                  -- the engines light this many seconds before lift-off

-- The small jobs in the coast. light: what the HUD's warning says. Each flight picks JOB_COUNT of them, the first JOB_FIRST
-- seconds into the coast and then every JOB_GAP, never with less than JOB_MARGIN seconds left before re-entry. One not done
-- within JOB_SECONDS goes away by itself.
M.JOBS = {
  { id = 'fans', switch = 'FANS', light = 'Cabin warm', ask = 'The cabin is getting warm. Switch on FANS to cool it.',
    done = 'fans on. The cabin cools down.', sound = 'fans' },
  { id = 'comms', switch = 'COMMS', light = 'Mission control calling', ask = 'Mission control is calling. Switch on COMMS to answer.',
    done = 'Mission control: "EF-4, we see you on our screens. Everything looks good up there. Enjoy the view."', sound = 'radio' },
  { id = 'vent', switch = 'VENT', light = 'Tank pressure high', ask = 'Pressure is building in the fuel tanks. Switch on VENT to let some out.',
    done = 'venting. The tank pressure is back to normal.', sound = 'cabin' },
  { id = 'o2', switch = 'O2', light = 'Air stale', ask = 'The cabin air is getting stale. Switch on O2 for fresh oxygen.',
    done = 'fresh oxygen flowing.', sound = 'cabin' },
  { id = 'heat', switch = 'HEAT', light = 'Windows fogging', ask = 'The windows are fogging up. Switch on HEAT to clear them.',
    done = 'heaters on. The windows clear.', sound = 'fans' },
  { id = 'rcsb', switch = 'RCS B', light = 'Slow roll', ask = 'The rocket has a slow roll. Switch on RCS B to steady it with small puffs.',
    done = 'small thrusters puffing. The roll stops.', sound = 'puffs' },
}
M.JOB_FIRST, M.JOB_GAP, M.JOB_COUNT, M.JOB_SECONDS, M.JOB_MARGIN = 40, 140, 3, 60, 70

local BY_ID = {}
for _, k in ipairs(M.CHECKS) do BY_ID[k.id] = k end
for _, j in ipairs(M.JOBS) do BY_ID[j.id] = j end
M.byId = BY_ID

-- A new cockpit, everything off. pick(n): a whole number from 1 to n, math.random by default.
function M.new(pick)
  return { on = {}, count = nil, coastFor = nil, given = 0, used = {}, job = nil, wasLanded = false, pick = pick or math.random }
end

function M.nextCheck(c)
  for _, k in ipairs(M.CHECKS) do if not c.on[k.id] then return k end end
  return nil
end
function M.ready(c) return M.nextCheck(c) == nil end

-- A switch flipped, by its id. preflight: the rocket stands with its engines off, so the checks can be done. Returns what it
-- did and the switch's entry: 'check' (done), 'first' (with the check that comes first instead), 'job' (done), 'already'
-- (on already) or 'idle' (nothing for it to do now). nil for a switch it doesn't know.
function M.flip(c, id, preflight)
  local item = BY_ID[id]
  if not item then return nil end
  if c.job and c.job.id == id then
    c.job = nil
    return 'job', item
  end
  if c.on[id] then return 'already', item end
  local first = M.nextCheck(c)
  if not preflight or not first or c.count then return 'idle', item end
  if not item.name then return 'idle', item end          -- a coast job's switch: not one of the checks
  if first.id ~= id then return 'first', first end
  c.on[id] = true
  return 'check', item
end

-- W: starts the countdown. Returns true, or 'checks' when a check is still to do, or 'counting' when it runs already.
function M.startCount(c)
  if c.count then return 'counting' end
  if not M.ready(c) then return 'checks' end
  c.count, c.lit = M.COUNT, false
  return true
end

-- S: holds the countdown. True when it was running and has stopped. After the engines have lit it can't be held.
function M.hold(c)
  if not c.count or c.lit then return false end
  c.count = nil
  return true
end

-- One frame. info: coast (it coasts over the top with nothing asked), nextIn (seconds to re-entry, or nil), landed (down
-- after a flight). Returns a list of what happened, each { what, ... }: { 'tick', seconds left }, { 'ignite' }, { 'liftoff' },
-- { 'job', job }, { 'missed', job }, { 'safed' } (down: every switch off again for the next flight).
function M.update(c, dt, info)
  local out = {}
  if c.count then
    local before = c.count
    c.count = before - dt
    for n = math.ceil(before) - 1, math.max(0, math.ceil(c.count)), -1 do
      if n > 0 then out[#out + 1] = { 'tick', n } end
      if n == M.IGNITE_AT and not c.lit then c.lit = true; out[#out + 1] = { 'ignite' } end
    end
    if c.count <= 0 then c.count, c.lit = nil, nil; out[#out + 1] = { 'liftoff' } end
  end
  if info.coast then
    c.coastFor = (c.coastFor or 0) + dt
    if c.job then
      c.job.left = c.job.left - dt
      if c.job.left <= 0 then out[#out + 1] = { 'missed', c.job }; c.job = nil end
    elseif c.given < M.JOB_COUNT and c.coastFor >= M.JOB_FIRST + c.given * M.JOB_GAP and (info.nextIn or math.huge) > M.JOB_MARGIN then
      local free = {}
      for _, j in ipairs(M.JOBS) do if not c.used[j.id] then free[#free + 1] = j end end
      local j = free[math.max(1, math.min(#free, c.pick(#free)))]
      if j then
        c.used[j.id], c.given = true, c.given + 1
        c.job = { id = j.id, switch = j.switch, light = j.light, ask = j.ask, done = j.done, sound = j.sound, left = M.JOB_SECONDS }
        out[#out + 1] = { 'job', c.job }
      end
    end
  elseif c.job then
    out[#out + 1] = { 'missed', c.job }      -- re-entry is coming: the job is done for you
    c.job = nil
  end
  if info.landed and not c.wasLanded then
    c.on, c.coastFor, c.given, c.used, c.job, c.count = {}, nil, 0, {}, nil, nil
    out[#out + 1] = { 'safed' }
  end
  c.wasLanded = info.landed and true or false
  return out
end

-- What the HUD shows: the checks with which are done and which is next, the countdown's whole seconds, and the job now.
function M.view(c)
  local nxt, list = M.nextCheck(c), {}
  for _, k in ipairs(M.CHECKS) do list[#list + 1] = { id = k.id, switch = k.switch, name = k.name, done = c.on[k.id] or nil, now = nxt == k or nil } end
  local job = c.job and { id = c.job.id, switch = c.job.switch, light = c.job.light, ask = c.job.ask, left = math.max(0, math.ceil(c.job.left)) } or nil
  return { checks = list, ready = nxt == nil, count = c.count and math.max(0, math.ceil(c.count)) or nil, job = job }
end

return M
