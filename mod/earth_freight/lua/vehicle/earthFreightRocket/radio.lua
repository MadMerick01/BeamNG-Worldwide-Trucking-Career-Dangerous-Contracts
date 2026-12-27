-- earthFreightRocket/radio: mission control on the radio in MadMerick's EF-4 test rocket (docs/ROCKET.md). A short spoken call
-- for each thing the rocket does, one at a time: a call that comes while another plays waits its turn, and one left waiting
-- too long is dropped, so the radio never talks about something long past. On the pad a pilot quick with the switches is
-- told only the newest: a call there takes the place of one still waiting. Pure Lua, no game calls: efRocketFlight.lua plays
-- the files (vehicles/ef_rocket/sounds/radio/<id>.ogg, made by tools/make_rocket_radio.py) and says when things happen.
local M = {}

-- Each call: its words, as spoken, and how long its file plays (seconds). "Rapide" is the rocket's call sign.
M.LINES = {
  hired = { 'Rapide, this is Mission Control. Good to have you aboard.', 4.3 },
  batt1 = { 'Battery one is on. She\'s waking up.', 3.4 },
  busa = { 'Main power is good. Computers are online.', 3.9 },
  cabin = { 'Cabin pressure is good.', 2.7 },
  dest = { 'Landing site locked in. Good choice, Rapide.', 4.1 },
  arm = { 'Engines armed. You are go for launch.', 3.2 },
  hold = { 'Holding the count. Ready when you are.', 3.4 },
  ignite = { 'Ignition. All seven engines lit.', 3.3 },
  liftoff = { 'Lift-off! We have lift-off.', 2.7 },
  lean = { 'Rapide, you\'re turning onto course.', 2.9 },
  boost = { 'You are go for Boost.', 2.2 },
  cutoff = { 'Engines off. Welcome to space.', 3.3 },
  belly = { 'Turning you to face the Earth. Enjoy the view.', 3.8 },
  top = { 'That\'s the top. It\'s all downhill from here.', 3.4 },
  correction = { 'Small correction burn. All normal.', 3.2 },
  fans = { 'Your cabin\'s warming up. Check your panel.', 3.4 },
  comms = { 'Rapide, radio check. Do you read?', 3.4 },
  fixed = { 'That\'s fixed it. Nice work.', 2.7 },
  reentry = { 'You are go for re-entry.', 2.7 },
  glow = { 'That glow is normal. Your shield is holding.', 3.9 },
  cooled = { 'You\'re through the heat. Looking good.', 3.0 },
  wait = { 'Hold there. Checking your landing site.', 3.2 },
  burn = { 'Landing burn. Engines are lit.', 3.3 },
  hover = { 'Right over the pad. Set her down gently.', 3.6 },
  touchdown = { 'Touchdown! Welcome back, Rapide.', 3.1 },
  missed = { 'We\'ve got that one for you, Rapide.', 3.1 },
  -- The coast jobs that had no call of their own.
  vent = { 'Tank pressure\'s climbing. Let a bit out for us.', 3.7 },
  o2 = { 'Your air\'s going stale. Switch on the oxygen.', 3.9 },
  heat = { 'Your windows are fogging up. Hit the heaters.', 3.7 },
  rcsb = { 'You\'ve got a slow roll. Fire the small thrusters to steady her.', 4.7 },
  -- The countdown, spoken from ten down to four. Ignition comes at three.
  ten = { 'Ten.', 1.4 },
  nine = { 'Nine.', 1.5 },
  eight = { 'Eight.', 1.4 },
  seven = { 'Seven.', 1.5 },
  six = { 'Six.', 1.4 },
  five = { 'Five.', 1.6 },
  four = { 'Four.', 1.4 },
}
M.GAP = 0.3                      -- seconds of quiet between two calls
M.STALE = 8                      -- a call that has waited this long is dropped
M.PAD = { batt1 = true, busa = true, cabin = true, dest = true, arm = true, hold = true }   -- the calls on the pad
M.TURN_FROM = 800                -- metres up where the climb leans onto its course (flight.ARC_TURN_FROM)

function M.new() return { queue = {}, left = 0, seen = {} } end

-- Asks for a call by its id. One already waiting isn't asked for twice. Unknown ids are ignored.
function M.call(r, id)
  if not M.LINES[id] then return end
  for i = #r.queue, 1, -1 do
    local q = r.queue[i]
    if q.id == id then return end
    if M.PAD[id] and M.PAD[q.id] then table.remove(r.queue, i) end
  end
  r.queue[#r.queue + 1] = { id = id, waited = 0 }
end

-- The countdown's number for each second left (cockpit.lua's ticks, from 9), and ten as it starts.
M.COUNT = { [10] = 'ten', [9] = 'nine', [8] = 'eight', [7] = 'seven', [6] = 'six', [5] = 'five', [4] = 'four' }

-- A countdown number: it can't wait its turn, so it goes now and clears whatever was waiting. Returns the id to play now.
function M.now(r, id)
  if not M.LINES[id] then return nil end
  r.queue, r.left = {}, M.LINES[id][2]
  return id
end

-- One frame: returns the id of the call to start playing now, or nil.
function M.update(r, dt)
  r.left = math.max(0, r.left - dt)
  for i = #r.queue, 1, -1 do
    local q = r.queue[i]
    q.waited = q.waited + dt
    if q.waited > M.STALE then table.remove(r.queue, i) end
  end
  if r.left > 0 or #r.queue == 0 then return nil end
  local q = table.remove(r.queue, 1)
  r.left = M.LINES[q.id][2] + M.GAP
  return q.id
end

-- Calls once a flight, for what the flight does by itself: watched every frame. now: the flight's view (flight.update): its
-- height above the ground (m), glow (0, 1 or 2, as the belly glows) and fixing (a course correction burns). The heat is
-- through once the belly has stopped glowing for COOL seconds.
M.COOL = 5
function M.watch(r, now, height, dt)
  local seen = r.seen
  local function once(id) if not seen[id] then seen[id] = true; M.call(r, id) end end
  if now.landed then r.seen = {}; return end
  local arc = now.arc
  if arc == 'climb' and height > M.TURN_FROM then once('lean') end
  if arc == 'coast' then
    once('belly')                -- it turns belly first as the engines cut
    if (now.climb or 0) > 0 then seen.rising = true elseif seen.rising then once('top') end
    if now.fixing and seen.belly then once('correction') end
  end
  if arc == 'fall' or seen.glow then
    if (now.glow or 0) > 0 then once('glow'); seen.coolFor = 0
    elseif seen.glow then
      seen.coolFor = (seen.coolFor or 0) + (dt or 0)
      if seen.coolFor >= M.COOL then once('cooled') end
    end
  end
end

return M
