local T = dofile((arg[0]:match('^(.*)[/\\]') or '.') .. '/testlib.lua')
local F = require('fixtures')
local heli = require('earthFreight/heli')
local json = require('json')
local MPC = require('earthFreight/multiplayer')
local dir = (arg[0]:match('^(.*)[/\\]') or '.')
local hover = dofile(dir .. '/../mod/earth_freight/lua/vehicle/extensions/earthFreightHover.lua')

-- ===== The flight maths (the truck's own Lua, earthFreightHover.lua) ==============================================

-- Gears: 10, topping out at 500 km/h in 10th; low gears push harder.
T.eq(#hover.GEAR_KPH, 10, 'ten gears'); T.eq(hover.GEAR_KPH[10], 500, '500 km/h in 10th')
for g = 2, 10 do
  T.check(hover.GEAR_KPH[g] > hover.GEAR_KPH[g - 1], 'gear ' .. g .. ' is faster')
  T.check(hover.gearAccel(g) < hover.gearAccel(g - 1), 'gear ' .. g .. ' pushes less')
end
T.near(hover.gearAccel(1), hover.FIRST_ACCEL, 1e-9, '1st pushes hardest'); T.near(hover.gearAccel(10), hover.TOP_ACCEL, 1e-9, '10th least')
T.eq(hover.topSpeed(0), nil, 'neutral has no top speed'); T.near(hover.topSpeed(-1), 25 / 3.6, 1e-9, 'reverse 25 km/h')

-- The T-Series' range box: Low 1 to 5 are gears 1 to 5, High 1 to 5 are 6 to 10 (5th High is 500 km/h).
T.eq(hover.effectiveGear(5, true, 5), 10, '5th High is 10th'); T.eq(hover.effectiveGear(1, true, 5), 6, '1st High is 6th')
T.eq(hover.effectiveGear(5, false, 5), 5, '5th Low is 5th'); T.eq(hover.effectiveGear(3, false, nil), 3, 'no range box')
T.eq(hover.effectiveGear(0, true, 5), 0, 'neutral stays neutral'); T.eq(hover.effectiveGear(-1, true, 5), -1, 'reverse stays reverse')
T.eq(hover.effectiveGear(12, false, nil), 10, 'never past 10th')

-- The push: full below the gear's top, none past it, none in neutral or with the accelerator up; reverse backs up.
T.near(hover.forward(1, 0, 1), hover.FIRST_ACCEL, 1e-9, 'full push from a standstill')
T.eq(hover.forward(1, 50 / 3.6, 1), 0, 'no push past 1st\'s top speed')
T.eq(hover.forward(0, 0, 1), 0, 'none in neutral'); T.eq(hover.forward(3, 5, 0), 0, 'none with the accelerator up')
T.check(hover.forward(-1, 0, 1) < 0, 'reverse backs it up'); T.eq(hover.forward(-1, -30 / 3.6, 1), 0, 'up to 25 km/h')
T.near(hover.forward(2, 10, 0.5), hover.gearAccel(2) * 0.5, 1e-9, 'half the pedal, half the push')

-- Top speed in 10th, with the air against it: close to 500 km/h, and never past it.
do
  local v, dt = 0, 0.05
  for _ = 1, 20000 do v = v + (hover.forward(10, v, 1) - hover.drag(v, 0, true, 1)) * dt end
  T.check(v * 3.6 > 480 and v * 3.6 <= 500, 'about 500 km/h flat out in 10th (' .. v * 3.6 .. ')')
  -- Coasting slows it; the brake slows it more.
  T.check(hover.drag(30, 0, true, 0) > hover.drag(30, 0, true, 1), 'engine braking with the pedal up')
  T.check(hover.drag(30, 1, true, 0) > hover.drag(30, 0, true, 0) + 4, 'the brake')
end

-- Arcade picks gears from the speed, with a gap so it doesn't hunt.
T.eq(hover.gearFor(0, 5), 1, 'stopped: 1st'); T.eq(hover.gearFor(490 / 3.6, 1), 10, 'flat out: 10th')
T.eq(hover.gearFor(90 / 3.6, 4), 5, 'up past 4th\'s top'); T.eq(hover.gearFor(80 / 3.6, 5), 5, 'holds 5th a little slower')
T.eq(hover.gearFor(20 / 3.6, 5), 1, 'down when slow')
for g = 1, 9 do
  T.check(hover.topSpeed(g) * hover.UPSHIFT > hover.topSpeed(g) * hover.DOWNSHIFT, 'a gap between up and down in ' .. g)
end

-- Height: with nothing held it holds its height; Thrust up climbs and Thrust down drops; the cushion keeps 1 m.
T.near(hover.vertical(nil, 0, 0, 0, 0), hover.G, 1e-9, 'held: lift matches gravity')
T.check(hover.vertical(nil, 0, 0, 0, 2) > hover.G, 'below the held height: lifts')
T.check(hover.vertical(nil, 0, 0, 0, -2) < hover.G, 'above it: settles down')
T.check(hover.vertical(nil, 0, 0, 0, 0) - hover.vertical(nil, 1, 0, 0, 0) > 0, 'damped')
T.check(hover.vertical(nil, 0, 0, 0, 100) <= hover.G + hover.HOLD_MAX, 'never more than HOLD_MAX')
T.check(hover.vertical(nil, 0, 1, 0) > hover.G + 5, 'Thrust up climbs'); T.check(hover.vertical(nil, 0, 0, 1) < hover.G - 5, 'Thrust down drops')
T.check(hover.vertical(0.5, 0, 0, 1) > hover.vertical(nil, 0, 0, 1), 'the cushion pushes back near the ground')
T.near(hover.vertical(5, 0, 0, 0, 0), hover.G, 1e-9, 'no cushion higher up')
-- Simulated: climb with Thrust up, let go, and it stays put.
do
  local z, vz, dt, hold = 1, 0, 0.02, nil
  for i = 1, 500 do
    local up = i <= 250 and 1 or 0
    if up > 0 then hold = nil else hold = hold or z end
    local a = hover.vertical(z, vz, up, 0, hold and hold - z) - hover.G
    vz = vz + a * dt; z = z + vz * dt
  end
  local at = z
  for _ = 1, 1500 do
    local a = hover.vertical(z, vz, 0, 0, 0 + (at - z)) - hover.G
    vz = vz + a * dt; z = z + vz * dt
  end
  T.check(at > 20, 'climbed (' .. at .. ' m)'); T.near(z, at, 3, 'and holds its height')
  -- Resting on the cushion: about 1 m up.
  z, vz = 0.2, 0
  local h = hover.HOVER_METRES
  for _ = 1, 1500 do
    local a = hover.vertical(z, vz, 0, 0, math.max(0, h - z)) - hover.G
    vz = vz + a * dt; z = z + vz * dt
  end
  T.near(z, h, 0.1, 'floats on its cushion at 1 m')
end

-- Leaning: steering right rolls it right, and a lean right pushes right; the push dips the nose, the brake lifts it.
do
  local roll, pitch = hover.lean(1, 0, 0)
  T.near(roll, math.rad(hover.MAX_BANK), 1e-9, 'full lock: full bank'); T.eq(pitch, 0, 'no pitch')
  T.check(hover.lean(-1, 0, 0) < 0, 'left leans left')
  T.check(select(2, hover.lean(0, hover.FIRST_ACCEL, 0)) > 0, 'nose dips speeding up')
  T.check(select(2, hover.lean(0, 0, 1)) < 0, 'nose lifts braking')
  T.check(hover.lateral(math.sin(math.rad(30)), math.cos(math.rad(30))) > 5, 'a 30 degree lean pushes about half a g')
  T.check(hover.lateral(-0.2, 0.98) < 0, 'leaning left pushes left')
  -- Turning: on the spot when stopped, none at speed with no slip; the nose follows the slide.
  T.check(hover.yawRate(1, 0, 0) < 0, 'stopped, steering right turns it right')
  T.eq(hover.yawRate(1, 30, 0), 0, 'at speed, steering alone does not turn it')
  T.check(hover.yawRate(0, 30, 0.2) > 0, 'the nose follows a slide to the left')
end

-- The engine: idles stopped, rises with speed in a gear, never past the redline; the governor cuts the throttle.
do
  local idle, red = 600, 2500
  T.near(hover.targetRpm(idle, red, 1, 0, 0), idle * 1.15, 1e-9, 'just over idle, stopped')
  T.check(hover.targetRpm(idle, red, 1, 0, 1) > hover.targetRpm(idle, red, 1, 0, 0), 'the pedal lifts it a little')
  T.check(hover.targetRpm(idle, red, 1, 0, 1) < red * 0.5, 'but only a little')
  T.near(hover.targetRpm(idle, red, 5, hover.topSpeed(5), 1), red * hover.REDLINE_SHARE, 1e-6, 'at a gear\'s top: just under the redline')
  T.check(hover.targetRpm(idle, red, 5, 200 / 3.6, 1) <= red, 'never past the redline')
  T.check(hover.targetRpm(idle, red, 6, 90 / 3.6, 1) < hover.targetRpm(idle, red, 5, 90 / 3.6, 1), 'a higher gear: lower rpm')
  T.near(hover.targetRpm(idle, red, 0, 0, 1), red * hover.NEUTRAL, 1e-9, 'neutral free revs, part way')
  T.eq(hover.governor(1000, 2000, 1), 1, 'full throttle well under')
  T.eq(hover.governor(2000, 2000, 1), 0, 'none at the rpm wanted')
  T.check(hover.governor(1900, 2000, 1) > 0 and hover.governor(1900, 2000, 1) < 1, 'fading just under')
end

-- The governor in the engine's rev limiter: started, reset (a teleport resets the truck) and started again many times,
-- the engine's own limiter is still called once, never the governor itself (that was a stack overflow in game).
do
  local calls = 0
  local function own(device, av, throttle) calls = calls + 1; return throttle end
  local e = { idleAV = 60, maxAV = 260, applyRevLimiter = own }
  _G.powertrain = { getDevice = function(name) return name == 'mainEngine' and e or nil end }
  for _ = 1, 5 do hover.start(); hover.onReset(); hover.start() end
  T.eq(e.applyRevLimiter, hover.governed, 'the governor is in'); T.eq(e.earthFreightLimiter, own, 'the engine\'s own kept')
  local ok, out = pcall(e.applyRevLimiter, e, 100, 0.8, 0.0005)
  T.check(ok, 'no stack overflow (' .. tostring(out) .. ')'); T.eq(calls, 1, 'the own limiter called once')
  -- An earlier copy of this file left its governor in: the new one takes over, still calling the engine's own once.
  e.applyRevLimiter = function(device, av, t) return hover.governed(device, av, t) end
  hover.start(); calls = 0
  T.check(pcall(e.applyRevLimiter, e, 100, 0.8, 0.0005), 'still fine'); T.eq(calls, 1, 'once')
  hover.stop()
  T.eq(e.applyRevLimiter, own, 'stopped: the engine\'s own limiter is back'); T.eq(e.earthFreightLimiter, nil, 'and nothing left over')
  _G.powertrain = nil
end

-- ===== The controls =================================================================================================
do
  local f = assert(io.open(dir .. '/../mod/earth_freight/lua/ge/extensions/core/input/actions/earthFreight.json'))
  local actions = json.decode(f:read('*a')); f:close()
  for name, key in pairs({ earthFreightThrustUp = 'thrustUp', earthFreightThrustDown = 'thrustDown' }) do
    local a = actions[name]
    T.check(a ~= nil, name .. ' is in Controls'); T.eq(a.ctx, 'vlua', 'runs in the truck')
    T.check(a.onDown:find('earthFreightHover.' .. key .. '(1)', 1, true) ~= nil, name .. ' pressed')
    T.check(a.onUp:find('earthFreightHover.' .. key .. '(0)', 1, true) ~= nil, name .. ' let go')
    T.eq(a.cat, 'gameplay', 'under Gameplay')
  end
end

-- ===== The truck's config ==========================================================================================
do
  local f = assert(io.open(dir .. '/../mod/earth_freight/' .. heli.FLYING_TRUCK.config))
  local pc = json.decode(f:read('*a')); f:close()
  T.eq(pc.model, 'us_semi', 'a T-Series'); T.eq(heli.FLYING_TRUCK.model, 'us_semi', 'spawned as one')
  T.eq(pc.parts.wheel_R_10, '', 'no wheels'); T.eq(pc.parts.us_semi_transmission, 'us_semi_transmission_10M', '10-speed manual')
  local info = assert(io.open(dir .. '/../mod/earth_freight/vehicles/us_semi/info_earth_freight_flying_truck.json')); info:close()
end

-- ===== The Heli tab online ===========================================================================================
local SHIPPED = heli.HIRE
local function game(online, hire)
  heli.HIRE = hire
  local ac = F.aircraft()
  local c, io, a, g = F.controller({ aircraft = ac })
  g.configParts[heli.FLYING_TRUCK.config] = { body = 'us_semi_body' }
  g.configParts[heli.PACKHORSE.config] = { body = 'ef_packhorse' }
  g.configParts[heli.JAHASH.config] = { body = 'ef_jahash' }
  local tick = c.tick
  c.tick = function(self, dt)
    a.vehicle = { id = g.vehicleId, model = g.model }
    return tick(self, dt)
  end
  c:tick(0.1); c:tick(0.6); c:tick(0.6)
  if online then
    c.mp = MPC.new({ send = function() end, encode = function(t) return t end, decode = function(t) return t end, io = F.io() })
    c.mp.state = 'server'
  end
  c.profile.progression.balance = 5000
  c:fuelReading(1, 30, 50)
  return c, a, g, ac
end

-- Without a helicopter of our own on hire: the Bell 407, which needs its mod.
do
  local c = game(false)
  local v = c:view().heli
  T.check(not v.truck and not v.packhorse, 'not one of ours'); T.eq(v.craft, 'helicopter', 'a helicopter')
  T.check(not v.installed, 'the Bell 407 needs its mod')
  T.check(not c:rhinoThrust('up', true), 'no thrust sounds without the Rhino')
end

-- MadMerick's Waler, online and in single player: no mod needed, $1,000. It starts itself, so nothing is sent to it.
T.eq(SHIPPED, heli.PACKHORSE, 'the Waler is what is on hire')
for _, online in ipairs({ true, false }) do
  for _, file in ipairs({ heli.PACKHORSE.config, 'vehicles/ef_packhorse/ef_packhorse.jbeam', 'vehicles/ef_packhorse/ef_packhorse.dae' }) do
    local f = io.open(dir .. '/../mod/earth_freight/' .. file); T.check(f ~= nil, file .. ' ships'); if f then f:close() end
  end
  local c, _, g = game(online, heli.PACKHORSE)
  local v = c:view().heli
  T.check(v.packhorse and not v.truck, 'the Waler, not the Rhino'); T.eq(v.craft, 'Waler', 'named so')
  T.check(v.installed and v.hireAllowed, 'nothing to install, on offer')
  c:hireHeli(); T.check(c:hireHeli(), 'hired'); T.eq(c.profile.progression.balance, 5000 - heli.HIRE_FEE, 'the test fee paid')
  T.eq(g.spawns[#g.spawns].config, heli.PACKHORSE.config, 'the Waler spawned')
  c:vehicleSpawned(); c:tick(0.1)
  T.eq(c.hire.stage, 'flying', 'flying'); T.eq(c:view().flash.title, 'WALER HIRED', 'told so')
  F.advance(c, heli.START_SECONDS + 0.5)
  for _, l in ipairs(g.vehicleLuas) do T.check(l.command ~= heli.START_COMMAND, 'no hover started in it') end
  T.eq(c:view().heli.hired.hum, nil, 'no Rhino hum'); T.check(not c:rhinoThrust('up', true), 'no thrust sounds')
  T.eq(c.pendingCar, nil, 'no car bill'); T.eq(c.ownedParts.model, 'pickup', 'the pickup is still the player\'s car')
  T.check(c:awayText():find("Mad Merick's Prototype Yard", 1, true) ~= nil, 'career buttons say so')
  c.profile.progression.balance = 4000   -- the test took all 5,000: money for the insurance
  c:tick(0.1); g.damage = heli.CRASH_DAMAGE + 1; c:tick(0.1)
  T.eq(c:view().flash.title, 'WALER CRASHED', 'crashed'); T.eq(c.profile.progression.balance, 3000, '$1,000 insurance')
end

-- MadMerick's Jahash, beside the Waler: its own button and confirmation, the same price and rules.
for _, online in ipairs({ true, false }) do
  local file = io.open(dir .. '/../mod/earth_freight/' .. heli.JAHASH.config); T.check(file ~= nil, 'the Jahash ships'); if file then file:close() end
  local c, _, g, ac = game(online, heli.PACKHORSE)
  local p = c:view().heli.plane
  T.check(p.hireAllowed and not p.armed, 'on offer')
  T.check(not c:hireHeli('plane'), 'the first press asks')
  local v = c:view().heli
  T.check(v.plane.armed and not v.armed, 'only its own button asks to confirm'); T.check(v.feedback:find('Jahash', 1, true) and v.feedback:find('straight, clear road', 1, true), 'and says what it needs')
  T.check(not c:hireHeli(), 'pressing the other button only asks about the Waler'); v = c:view().heli
  T.check(v.armed and not v.plane.armed, 'one at a time'); T.eq(c.profile.progression.balance, 5000, 'nothing paid')
  c:hireHeli('plane'); c:watchHire(); T.check(c:view().heli.plane.armed, 'it waits for the second press')
  T.check(c:hireHeli('plane'), 'hired'); T.eq(c.profile.progression.balance, 5000 - heli.HIRE_FEE, 'the test fee paid')
  T.eq(g.spawns[#g.spawns].config, heli.JAHASH.config, 'the Jahash spawned')
  c:vehicleSpawned(); c:tick(0.1)
  T.eq(c:view().flash.title, 'JAHASH HIRED', 'told so'); v = c:view().heli
  T.eq(v.craft, 'Jahash', 'named so'); T.check(v.hired.plane, 'the HUD knows which'); T.eq(v.plane, nil, 'no hiring while hired')
  T.check(c:awayText():find('hired Jahash. Press Back to my car on the Mad Merick\'s Prototype Yard', 1, true) ~= nil, 'career buttons say so')
  T.eq(c.pendingCar, nil, 'no car bill'); T.eq(c.ownedParts.model, 'pickup', 'the pickup is still the player\'s car')
  if online then
    c.profile.progression.balance = 4000   -- the test took all 5,000: money for the insurance
    c:tick(0.1); g.damage = heli.CRASH_DAMAGE + 1; c:tick(0.1)
    T.eq(c:view().flash.title, 'JAHASH CRASHED', 'crashed'); T.eq(c.profile.progression.balance, 3000, '$1,000 insurance')
  else
    ac.height = function() return 0.9 end
    c:backToCar(); T.check(c:backToCar(), 'back to the car'); c:vehicleSpawned(); c:tick(0.1)
    T.eq(c.hire, nil, 'the hire is over'); T.eq(g.model, 'pickup', 'in the pickup')
  end
end
-- It never turns up: the money comes back.
do
  local c, _, g = game(false, heli.PACKHORSE)
  c:hireHeli('plane'); c:hireHeli('plane'); g.model = 'pickup'
  F.advance(c, heli.SPAWN_SECONDS + 1)
  T.eq(c.hire, nil, 'called off'); T.eq(c.profile.progression.balance, 5000, 'refunded'); T.check(c.heliFeedback:find('The Jahash did not turn up', 1, true) ~= nil, 'and says so')
end

-- The EF-4 rocket, beside them: its own button, the same price and rules. It stands nine metres up the way the game measures.
do
  local file = io.open(dir .. '/../mod/earth_freight/' .. heli.ROCKET.config); T.check(file ~= nil, 'the rocket ships'); if file then file:close() end
  local c, _, g, ac = game(true, heli.PACKHORSE)
  g.configParts[heli.ROCKET.config] = { body = 'ef_rocket' }
  T.check(c:view().heli.rocket.hireAllowed, 'on offer'); T.check(not c:hireHeli('rocket'), 'the first press asks')
  local v = c:view().heli
  T.check(v.rocket.armed and not v.plane.armed and not v.armed, 'only its own button'); T.check(v.feedback:find('open ground', 1, true), 'and says what it needs')
  T.check(c:hireHeli('rocket'), 'hired'); T.eq(c.profile.progression.balance, 5000 - heli.HIRE_FEE, 'the test fee paid'); T.eq(g.spawns[#g.spawns].config, heli.ROCKET.config, 'the rocket spawned')
  c:vehicleSpawned(); c:tick(0.1)
  T.eq(c:view().flash.title, 'ROCKET HIRED', 'told so'); v = c:view().heli
  T.eq(v.craft, 'Rocket', 'named so'); T.check(v.hired.rocket and not v.hired.plane, 'the HUD knows which')
  T.check(c:awayText():find("hired Rocket. Press Back to my car on the Mad Merick's Prototype Yard", 1, true) ~= nil, 'career buttons say so')
  ac.height = function() return nil end
  c:tick(1); local up = c.hire.airborne; c:tick(1); T.check(c.hire.airborne > up, 'far too high to feel the ground still counts as flying')
  g.damage = 90000; c:tick(1); T.check(c.hire and not c.hire.crashed, 'no crash in a rocket'); g.damage = 0
  ac.height = function() return 40 end; T.near(c:view().heli.hired.height, 31, 1e-9, 'its feet are lower')
  c:backToCar(); T.check(not c:backToCar() and c.heliFeedback:find('Land first', 1, true), 'not from the air')
  ac.height = function() return 9.1 end
  c.backArmed = false; c:backToCar(); T.check(c:backToCar(), 'standing on its legs is landed'); c:vehicleSpawned(); c:tick(0.1)
  T.eq(c.hire, nil, 'the hire is over'); T.eq(g.model, 'pickup', 'in the pickup')
end

-- The Merick 500 dirt bike (MadMerick, 29 Dec), in the Prototype Yard: its own button, the same price and rules, no beacons.
do
  local file = io.open(dir .. '/../mod/earth_freight/' .. heli.MERICK500.config); T.check(file ~= nil, 'the Merick 500 ships'); if file then file:close() end
  local c, _, g, ac = game(true, heli.PACKHORSE)
  g.configParts[heli.MERICK500.config] = { body = 'merick500' }
  T.check(c:view().heli.bike.hireAllowed, 'on offer'); T.check(not c:hireHeli('bike'), 'the first press asks')
  local v = c:view().heli
  T.check(v.bike.armed and not v.plane.armed and not v.armed, 'only its own button'); T.check(v.feedback:find('Merick 500', 1, true), 'and names it')
  T.check(c:hireHeli('bike'), 'hired'); T.eq(c.profile.progression.balance, 5000 - heli.HIRE_FEE, 'the test fee paid'); T.eq(g.spawns[#g.spawns].config, heli.MERICK500.config, 'the Merick 500 spawned')
  c:vehicleSpawned(); c:tick(0.1)
  T.eq(c:view().flash.title, 'MERICK 500 HIRED', 'told so'); v = c:view().heli
  T.eq(v.craft, 'Merick 500', 'named so'); T.check(v.hired.bike and not v.hired.plane and not v.hired.rocket, 'the HUD knows which')
  T.check(c:awayText():find("hired Merick 500. Press Back to my car on the Mad Merick's Prototype Yard", 1, true) ~= nil, 'career buttons say so')
  ac.height = function() return 200 end; c:tick(5); T.eq(c.hire.airborne, 0, 'a bike never finds a beacon')
  ac.height = function() return 0.5 end
  c:backToCar(); T.check(c:backToCar(), 'back to the car'); c:vehicleSpawned(); c:tick(0.1)
  T.eq(c.hire, nil, 'the hire is over'); T.eq(g.model, 'pickup', 'in the pickup')
end

-- Back to my car from high up, straight above it (MadMerick, 26 Dec): Earth takes the craft down first, so the car never turns up in the sky.
for _, craft in ipairs({ { 'rocket', heli.ROCKET, 'ef_rocket' }, { 'heli', heli.PACKHORSE, 'ef_packhorse' }, { 'plane', heli.JAHASH, 'ef_jahash' } }) do
  local which, stands = craft[1], craft[1] == 'rocket' and heli.STANDS or 0
  local function flying()
    local c, a, g, ac = game(true, heli.PACKHORSE)
    g.configParts[craft[2].config] = { body = craft[3] }
    c:hireHeli(which); T.check(c:hireHeli(which), which .. ' hired'); c:vehicleSpawned(); c:tick(0.1)
    ac.height = function() return stands + 1 end; c:tick(1)
    return c, a, g, ac
  end
  local c, a, g, ac = flying()
  local spawns, asked = #g.spawns, #a.teleports
  ac.height = function() return nil end; c:tick(1)          -- far too high to feel the ground
  c:backToCar(); T.check(c:backToCar(), which .. ': back from the sky'); T.eq(#a.teleports, asked + 1, 'Earth takes it down')
  F.advance(c, 6); T.eq(#g.spawns, spawns, 'no car while it is still up there')
  ac.height = function() return stands + 1 end
  F.advance(c, heli.SETTLE_SECONDS + 1); T.eq(#g.spawns, spawns + 1, 'the car once it is down')
  c:vehicleSpawned(); c:tick(0.1); T.eq(c.hire, nil, 'and the hire is over'); T.eq(g.model, 'pickup', 'in the pickup')

  -- With no way to take it down, it is not swapped in the sky either.
  c, a, g, ac = flying(); spawns, a.teleportRefused = #g.spawns, true
  ac.height = function() return stands + 900 end; c:backToCar()
  T.check(not c:backToCar() and c.heliFeedback:find('Land by your car', 1, true), which .. ': told to land'); T.eq(#g.spawns, spawns, 'no car in the sky')
end

-- The Hover Rhino, if it is put back on hire: no mod needed, $1,000; it is started in the truck, and again every couple of seconds.
do
  local c, a, g = game(true, heli.FLYING_TRUCK)
  local v = c:view().heli
  T.check(v.truck, 'the flying truck'); T.eq(v.craft, 'Hover Rhino', 'named so'); T.check(v.installed, 'nothing to install')
  T.check(v.hireAllowed, 'on offer'); T.eq(v.fee, 5000, 'for $5,000 a test')
  T.check(not c:hireHeli(), 'the first press asks')
  T.check(c:view().heli.feedback:find('Hover Rhino', 1, true) ~= nil, 'and says Hover Rhino')
  T.check(c:hireHeli(), 'hired'); T.eq(c.profile.progression.balance, 5000 - heli.HIRE_FEE, 'the test fee paid')
  T.eq(g.spawns[#g.spawns].config, heli.FLYING_TRUCK.config, 'the flying truck spawned'); T.eq(g.model, 'us_semi', 'in place of the car')
  c:vehicleSpawned(); c:tick(0.1)
  T.eq(c.hire.stage, 'flying', 'flying'); T.check(c.hire.truck, 'a truck hire')
  T.eq(c:view().flash.title, 'HOVER RHINO HIRED', 'told so')
  T.check(c:view().flash.text:find('Thrust up', 1, true) ~= nil, 'with the controls to bind')
  local n = #g.vehicleLuas
  T.check(n >= 1 and g.vehicleLuas[n].command == heli.START_COMMAND, 'its hover started in the truck')
  T.eq(g.vehicleLuas[n].model, 'us_semi', 'in the truck')
  F.advance(c, heli.START_SECONDS + 0.5)
  T.check(#g.vehicleLuas > n, 'started again in case a reset dropped it')
  T.eq(c.pendingCar, nil, 'no car bill for the truck'); T.eq(c.ownedParts.model, 'pickup', 'the pickup is still the player\'s car')
  T.check(c:awayText():find('Hover Rhino', 1, true) ~= nil, 'career buttons say so')
  -- The sounds: the hum loops on the HUD while it flies, and each thrust press or let-go goes straight to the HUD.
  T.check(c:view().heli.hired.hum, 'the hum is on')
  local sent = {}
  c.trigger = function(name, data) sent[#sent + 1] = { name = name, data = data } end
  T.check(c:rhinoThrust('up', true), 'Thrust up pressed')
  T.eq(sent[#sent].name, 'EarthFreightRhinoThrust', 'told to the HUD'); T.eq(sent[#sent].data.which, 'up', 'up')
  T.eq(sent[#sent].data.held, true, 'held')
  T.check(c:rhinoThrust('down', false), 'Thrust down let go'); T.eq(sent[#sent].data.held, false, 'let go')
  T.check(not c:rhinoThrust('sideways', true), 'nothing else'); T.eq(#sent, 2, 'nothing sent for it')
  -- A crash: the same insurance as the helicopter's.
  c.profile.progression.balance = 4000   -- the test took all 5,000: money for the insurance
  c:tick(0.1); g.damage = heli.CRASH_DAMAGE + 1; c:tick(0.1)
  T.eq(c:view().flash.title, 'HOVER RHINO CRASHED', 'crashed'); T.eq(c.profile.progression.balance, 3000, '$1,000 insurance')
end

-- The player's own Waler loads and unloads only on the ground; other vehicles are not asked.
do
  local c = game(online, heli.PACKHORSE)
  local height = 40
  c.aircraft = { height = function() return height end, where = function() return nil end }
  T.eq(c:flyingProblem(), nil, 'a pickup is never flying')
  c.ownedParts.model = heli.PACKHORSE.model
  T.check((c:flyingProblem() or ''):find('Land first', 1, true) ~= nil, 'a hover is not landed')
  height = 0.7; T.eq(c:flyingProblem(), nil, 'on its wheels it is')
  height = nil; T.eq(c:flyingProblem(), nil, 'and an unreadable height stops nobody')
end

T.done('test_flying_truck')
