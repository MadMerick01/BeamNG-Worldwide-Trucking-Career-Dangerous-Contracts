local T = dofile((arg[0]:match('^(.*)[/\\]') or '.') .. '/testlib.lua')
local F = require('fixtures')
local c, io, adapter, garage = F.controller()
local heard, effects = {}, {}
c.trigger = function(name, event)
  if name == 'EarthFreightCabSound' then heard[#heard+1] = event.cue; effects[#effects+1] = event.effect end
end
garage.fitted.box = 'pickup_cargo_load_box_m'
c.now = function() return 50000 end
c:tick(0.1); c:tick(0.6); c:tick(0.6)
local destination
for _, p in ipairs(require('earthFreight/places').list) do
  if p.name == 'St Clair' then destination = p end
end
local id = F.offer(c, destination, 'food')
T.check(c:takeJob(id), 'load taken')
T.check(not c:takeJob(id), 'duplicate rejected')
T.eq(table.concat(heard, ','), 'manifest', 'one confirmed pickup')
local pending = {price=2}
c.refuelPending = pending
c:finishRefuel(pending, 4)
c:finishRefuel(pending, 4)
T.eq(table.concat(heard, ','), 'manifest,receipt', 'fuel charged once')
T.eq(table.concat(effects, ","), "pallet,refuel", "one industrial effect per success")
c.trigger = function() error('missing HUD') end
T.check(pcall(c.cabCue, c, 'tap'), 'audio cannot break career logic')
T.done('Cab audio')
