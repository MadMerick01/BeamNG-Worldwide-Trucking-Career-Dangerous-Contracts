-- The Kelpie's swell (swell.lua): long waves on the sea while a Kelpie is hired, the same ones the Kelpie feels.
local T = dofile((arg[0]:match('^(.*)[/\\]') or '.') .. '/testlib.lua')
local F = require('fixtures')
local swell = require('earthFreight/swell')
local kelpie = require('earthFreight/kelpie')

-- The waves: crest to crest as asked, running the way asked, the shader's sum.
local waves = swell.shaderWaves()
T.eq(#waves, 3, 'three waves, all the shader has')
for i, w in ipairs(swell.WAVES) do
  T.near(2 * math.pi / math.sqrt(waves[i].x ^ 2 + waves[i].y ^ 2), w.length, 1e-9, 'wave ' .. i .. ' is ' .. w.length .. ' m long')
  T.check(w.length >= 20 and w.height <= 1.5, 'wave ' .. i .. ' is a swell the Kelpie can ride')
end
local east = swell.shaderWaves({ { bearing = 90, length = 40, height = 1 } })
T.near(east[1].x, 2 * math.pi / 40, 1e-9, 'running east, along x'); T.near(east[1].y, 0, 1e-9, 'not along y')
T.near(swell.height(east, 10, 5), 1, 1e-9, 'a crest a quarter wave on')
T.near(swell.height(east, 0, 0), 0, 1e-9, 'still water level at the start')
-- What the Kelpie is told: Lua it can run.
local cmd = swell.command(east)
T.check(cmd:find("getController('efKelpieDrive')", 1, true) and cmd:find('c.swell({{x=0.157080,y=0.000000,mag=1.000,speed=0.000000}}, 0.000)', 1, true), cmd)
T.check(swell.command(east, 3.25):find('}}, 3.250)', 1, true) ~= nil, 'with the sync')
-- Rolling: every wave moves, and all are back where they were after ROLL_PERIOD.
local rolling = swell.shaderWaves(nil, 1, true)
for i, w in ipairs(rolling) do T.check(w.speed > 0, 'wave ' .. i .. ' rolls') end
for _, p in ipairs({ { 3, 7 }, { -40, 12 }, { 100, -55 } }) do
  T.near(swell.height(rolling, p[1], p[2], 5), swell.height(rolling, p[1], p[2], 5 + swell.ROLL_PERIOD), 1e-9, 'back where it was a period on')
end
T.check(math.abs(swell.height(rolling, 3, 7, 0) - swell.height(rolling, 3, 7, 2)) > 0.05, 'and in between the sea moves')
T.near(2 * math.pi / rolling[1].speed, 6.7, 0.01, 'the long swell passes every 6.7 s, as a real 70 m swell does')
T.eq(swell.sync('99'), swell.ROLL_PERIOD, 'sync no more than a period'); T.eq(swell.sync('x'), nil, 'not a sync')
T.check(swell.command(nil):find('c.swell(nil, ', 1, true) ~= nil, 'and nil takes the waves off')
T.check(load(cmd) ~= nil, 'it parses')

-- A pretend scenetree: water objects that keep their fields, one of them a game that makes directions one long.
local function tree(normalise)
  local objs = {}
  local function water(name)
    local f = { overallWaveMagnitude = { [0] = '0.1' }, waveDir = { [0] = '0 1', '0.707 0.707', '0.5 0.86' },
      waveMagnitude = { [0] = '0.5', '0.1', '0.1' }, waveSpeed = { [0] = '2', '1', '2' }, gridElementSize = { [0] = '4' } }
    local o = { applied = 0 }
    function o:getField(k, i) return f[k][i] end
    function o:setField(k, i, v)
      if k == 'waveDir' and normalise then
        local x, y = v:match('(%S+) (%S+)'); local l = math.sqrt(x * x + y * y)
        v = string.format('%f %f', x / l, y / l)
      end
      f[k][i] = v
    end
    function o:postApply() self.applied = self.applied + 1 end
    o.f = f
    objs[name] = o
  end
  water('sea_1'); water('lake')
  return { findClassObjects = function(class) return class == 'WaterBlock' and { 'sea_1', 'lake' } or {} end,
    findObject = function(name) return objs[name] end }, objs
end
local st, objs = tree(false)
local saved = {}
local count, took, grid = swell.apply(st, saved, waves)
T.eq(grid, 4, 'how fine the water is drawn, for the log')
T.eq(count, 2, 'every water object'); T.eq(took, true, 'the game took the long waves')
T.eq(tonumber(objs.sea_1.f.waveSpeed[0]), 0, 'standing still unless rolling')
swell.apply(st, saved, rolling)
T.near(tonumber(objs.sea_1.f.waveSpeed[0]), rolling[1].speed, 1e-5, 'rolling, at its speed')
swell.apply(st, saved, waves)
T.eq(objs.sea_1.f.waveMagnitude[0], tostring(swell.WAVES[1].height), 'as high as asked')
T.check(objs.sea_1.applied > 0, 'applied')
swell.apply(st, saved, waves)
swell.restore(st, saved)
T.eq(objs.sea_1.f.waveDir[0], '0 1', 'its own waves back after, not the swell saved on a second pass')
T.eq(objs.lake.f.overallWaveMagnitude[0], '0.1', 'every one'); T.eq(next(saved), nil, 'nothing left saved')
local st2 = tree(true)
local _, took2 = swell.apply(st2, {}, waves)
T.eq(took2, false, 'a game that makes the directions one long is noticed')

-- The hire: the sea rolls while the Kelpie is out and the Kelpie is told; it goes flat when the hire ends.
local function game(takes)
  local c, io, a, g = F.controller({ aircraft = F.aircraft() })
  g.where = { [1] = { x = 0, y = 0, z = 3, heading = 0 } }
  function g:depotVehicleGeometry(id)
    local w = self.where[id]
    if not w then return nil end
    return { x = w.x, y = w.y, z = w.z, cx = w.x, cy = w.y, heading = w.heading, halfLength = w.halfLength or 2.5, halfWidth = w.halfWidth or 1 }
  end
  g.nextBoatId = 900
  function g:spawnBoat(model, config, x, y, z, heading)
    local id = self.nextBoatId
    self.trailers[id] = { model = model, config = config, damage = 0, fitted = {} }
    self.where[id] = { x = x, y = y, z = z, heading = heading, halfLength = 20.7, halfWidth = 5.2 }
    return id
  end
  function a:waterProbe() return function(x) if x > 100 then return 6, 2 end end end
  a.swells, a.offs = 0, 0
  function a:swellOn(w) self.swells = self.swells + 1; self.last = w; return 4, takes end
  function a:swellOff() self.offs = self.offs + 1 end
  local tick = c.tick
  c.tick = function(self, dt) a.vehicle = { id = g.vehicleId, model = g.model }; return tick(self, dt) end
  c:tick(0.1); c:tick(0.6); c:tick(0.6)
  c.profile.progression.balance = 5000
  return c, a, g
end
do
  local c, a, g = game(true)
  T.eq(a.swells, 0, 'flat before the hire')
  c:hireKelpie(); c:hireKelpie()
  local id = c.hire.boatId
  c:tick(0.1)
  T.eq(a.swells, 1, 'the sea rolls once the Kelpie is out')
  local told = g.vehicleLuas[#g.vehicleLuas]
  T.eq(told.id, id, 'the Kelpie is told'); T.check(told.command:find('c.swell({', 1, true) ~= nil, 'the waves')
  T.check(a.last[1].speed > 0, 'rolling')
  T.near(a.last[1].mag, swell.WAVES[1].height * swell.DEFAULT, 1e-9, 'the 0.6 m swell to start with')
  T.eq(c:kelpieHiredView().waveMetres, 0.6, 'the card says 0.6 m')
  -- Calm for loading: the bow opens, the sea fades out over swell.FADE; it shuts, the swell fades back in.
  T.eq(c:kelpieBow(id + 1, true), false, 'only its own Kelpie')
  T.eq(c:kelpieBow(id, true), true, 'the bow opens')
  T.eq(c:kelpieHiredView().wavesCalm, true, 'the card says the sea is calm for loading')
  c:tick(swell.FADE / 2)
  T.near(a.last[1].mag, swell.WAVES[1].height * swell.DEFAULT / 2, 1e-6, 'half way calm, half way through the fade')
  c:tick(swell.FADE / 2)
  T.eq(a.last[1].mag, 0, 'calm once it is open')
  T.check(g.vehicleLuas[#g.vehicleLuas].command:find('mag=0.000', 1, true) ~= nil, 'and the Kelpie feels it calm')
  c:tick(swell.EVERY)
  T.eq(a.last[1].mag, 0, 'and it stays calm while the bow is open')
  c:kelpieBow(id, false)
  c:tick(swell.FADE / 2)
  T.check(a.last[1].mag > 0, 'shut, the swell comes back')
  c:tick(swell.FADE / 2)
  T.near(a.last[1].mag, swell.WAVES[1].height * swell.DEFAULT, 1e-6, 'all of it')
  local before = a.swells
  c:tick(0.5)
  T.eq(a.swells, before, 'not every tick')
  c:tick(swell.EVERY)
  T.eq(a.swells, before + 1, 'put back on now and then, for new sea tiles')
  -- The wave-size slider: the sea and the Kelpie take it at once, from calm to huge.
  T.eq(c:kelpieWaves(2), true, 'bigger waves')
  T.near(a.last[1].mag, swell.WAVES[1].height * 2, 1e-9, 'twice as high on the sea')
  T.check(g.vehicleLuas[#g.vehicleLuas].command:find(string.format('mag=%.3f', swell.WAVES[1].height * 2), 1, true) ~= nil, 'and on the Kelpie')
  T.eq(c:kelpieHiredView().waves, 2, 'the slider shows it')
  T.eq(c:kelpieHiredView().waveMetres, math.floor(swell.WAVES[1].height * 4 * 10 + 0.5) / 10, 'and the crest-to-trough height')
  c:kelpieWaves(99)
  T.near(a.last[1].mag, swell.WAVES[1].height * swell.MOST, 1e-9, 'no bigger than huge')
  c:kelpieWaves(0)
  T.eq(a.last[1].mag, 0, 'calm'); T.eq(c:kelpieWaves('x'), false, 'not a size')
  c:tick(swell.EVERY)
  T.eq(a.last[1].mag, 0, 'and it stays as set')
  c:backToCar(false); c:backToCar(false)
  T.eq(c:kelpieWaves(1), false, 'no hire, no slider')
  T.eq(c:kelpieBow(id, true), false, 'nor the bow')
  T.eq(c.hire, nil, 'the hire over'); T.check(a.offs >= 1, 'the sea flat again')
end
do
  local c, a, g = game(false)
  c:hireKelpie(); c:hireKelpie()
  c:tick(0.1); c:tick(swell.EVERY); c:tick(swell.EVERY)
  T.eq(a.swells, 1, 'a game that won\'t take long waves is asked once')
  T.check(a.offs >= 1, 'and its water put back')
  for _, l in ipairs(g.vehicleLuas) do T.check(not l.command:find('c.swell({', 1, true), 'the Kelpie is not told of waves the sea doesn\'t show') end
end

T.done('kelpie swell')
