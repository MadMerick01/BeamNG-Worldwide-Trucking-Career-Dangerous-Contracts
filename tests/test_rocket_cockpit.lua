-- The EF-4 rocket's switches (earthFreightRocket/cockpit.lua): the pre-flight checks in turn, the countdown, and the small
-- jobs in the coast, which never pile up and go away by themselves.
local dir = (arg[0]:match('^(.*)[/\\]') or '.')
local T = dofile(dir .. '/testlib.lua')
package.path = dir .. '/../mod/earth_freight/lua/vehicle/?.lua;' .. package.path
local C = require('earthFreightRocket/cockpit')

local function run(c, seconds, info, dt)
  local all = {}
  dt = dt or 0.1
  for _ = 1, math.floor(seconds / dt + 0.5) do
    for _, ev in ipairs(C.update(c, dt, info or {})) do all[#all + 1] = ev end
  end
  return all
end
local function count(list, what) local n = 0; for _, ev in ipairs(list) do if ev[1] == what then n = n + 1 end end return n end

-- The checks, in turn, only on the pad.
local c = C.new(function() return 1 end)
T.eq(C.nextCheck(c).id, 'batt1', 'BATT 1 first')
T.eq(C.startCount(c), 'checks', 'no countdown before the checks')
local did, item = C.flip(c, 'arm', true); T.eq(did, 'first', 'out of turn'); T.eq(item.id, 'batt1', 'and it names the one to do')
T.eq((C.flip(c, 'batt1', false)), 'idle', 'not in the air')
T.eq((C.flip(c, 'fans', true)), 'idle', 'a coast switch is no check')
T.eq((C.flip(c, 'nonsense', true)), nil, 'an unknown switch')
for _, k in ipairs(C.CHECKS) do
  T.eq((C.flip(c, k.id, true)), 'check', k.id)
  T.check(k.switch and k.ask:find(k.switch, 1, true) and k.sound, k.id .. ' says which switch, and has a sound')
end
T.eq((C.flip(c, 'busa', true)), 'already', 'done stays done')
T.check(C.ready(c) and C.view(c).ready, 'ready')

-- The countdown: a beep each second, the engines at three, lift-off at nought. S holds it before the engines light.
T.eq(C.startCount(c), true, 'W starts it'); T.eq(C.startCount(c), 'counting', 'once')
local ev = run(c, 2.15)
T.eq(count(ev, 'tick'), 2, 'two beeps in two seconds'); T.eq(C.view(c).count, 8, 'eight to go')
T.check(C.hold(c) and not C.view(c).count, 'S holds it'); T.check(not C.hold(c), 'once')
T.eq(C.startCount(c), true, 'and W starts it again')
ev = run(c, 10.05)
T.eq(count(ev, 'tick'), 9, 'nine to one'); T.eq(count(ev, 'ignite'), 1, 'ignition'); T.eq(count(ev, 'liftoff'), 1, 'lift-off')
local at = {}
for i, e in ipairs(ev) do at[e[1] == 'tick' and e[2] or e[1]] = i end
T.check(at[3] < at.ignite and at.ignite < at[2] and at[1] < at.liftoff, 'ignition at three, lift-off after one')
T.check(not C.view(c).count, 'and it is over')
C.startCount(c); run(c, 7.5); T.check(not C.hold(c), 'lit, it can\'t be held'); run(c, 3)

-- The coast: JOB_COUNT jobs, spaced out, one at a time, each going by itself if left.
local info = { coast = true, nextIn = 600 }
ev = run(c, C.JOB_FIRST - 1, info); T.eq(count(ev, 'job'), 0, 'quiet at first')
ev = run(c, 2, info); T.eq(count(ev, 'job'), 1, 'then a job'); T.check(C.view(c).job and C.view(c).job.left <= C.JOB_SECONDS, 'shown with its time')
local job = C.view(c).job
T.check(job.ask:find(job.switch, 1, true), 'it says which switch')
T.eq((C.flip(c, 'batt1', false)), 'already', 'a check switch')
did = C.flip(c, job.id, false); T.eq(did, 'job', 'done'); T.eq(C.view(c).job, nil, 'gone')
ev = run(c, C.JOB_GAP, info); T.eq(count(ev, 'job'), 1, 'the next one later')
local second = C.view(c).job.id; T.check(second ~= job.id, 'a different one')
ev = run(c, C.JOB_SECONDS + 1, info); T.eq(count(ev, 'missed'), 1, 'left alone it goes'); T.eq(C.view(c).job, nil, 'gone')
ev = run(c, C.JOB_GAP, { coast = true, nextIn = C.JOB_MARGIN - 5 }); T.eq(count(ev, 'job'), 0, 'none just before re-entry')
ev = run(c, 2, info); T.eq(count(ev, 'job'), 1, 'the third, as soon as it may')
ev = run(c, 1, { coast = false }); T.eq(count(ev, 'missed'), 1, 'and re-entry clears it')
ev = run(c, 2000, info); T.eq(count(ev, 'job'), 0, 'never more than ' .. C.JOB_COUNT)

-- Down: every switch off again.
ev = run(c, 1, { landed = true }); T.eq(count(ev, 'safed'), 1, 'safed'); T.check(not C.ready(c) and C.nextCheck(c).id == 'batt1', 'checks again for the next flight')
ev = run(c, 1, { landed = true }); T.eq(count(ev, 'safed'), 0, 'once')
T.done('test_rocket_cockpit')
