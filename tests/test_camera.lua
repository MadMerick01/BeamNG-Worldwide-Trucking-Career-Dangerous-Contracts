local T = dofile((arg[0]:match('^(.*)[/\\]') or '.') .. '/testlib.lua')
local F = require('fixtures')
local Camera = require('earthFreight/camera')
local path = '/settings/earthFreight/drivingCamera.json'
local mode = 'driver'
local cam = {
  name = function() return mode end,
  isFree = function() return mode == 'free' end,
  backToCar = function(name) mode = name or 'orbit'; return true end
}

-- Capture before the stand-in is replaced, even when already at the start.
local c, io, a, g = F.controller({camera=cam})
g.starter = {engine='burnside_engine_i6'}
c:tick(0.1)
T.eq(#g.spawns, 1, 'starter requested')
mode = 'orbit'
a.vehicle.model = 'burnside'
c:vehicleSpawned(1)
F.advance(c, 0.3)
T.eq(mode, 'driver', 'first spawn restores the original view')
T.check(c:manualSave(), 'career saved independently')
mode = 'chase'
c:tick(0.1)
T.eq(mode, 'chase', 'manual change wins immediately')
T.eq(c.cameraChecks, nil, 'no later reset remains')
T.eq(io.files[path].mode, 'chase', 'new mode persisted without another career save')

mode = 'orbit'
local r, _, adapter = F.controller({camera=cam, io=io})
r:tick(0.1)
T.eq(r.mode, 'resume', 'saved career')
r:tick(22)
adapter.vehicle.model = 'burnside'
r:vehicleSpawned(1)
r:tick(0.1)
T.eq(mode, 'chase', 'slow resume keeps the local preference')

-- Simulate a dealer, a parts preview and an undo with distinct object IDs.
local function tick(seconds, id, name)
  c.clock = c.clock + seconds
  if id then c.lastSample.vehicle = {id=id, model='pickup'} end
  if name then mode = name end
  c:watchCamera()
end
c:partsMenuOpening(false, 'cars')
c:partsMenuOpening(true, 'cars')
tick(720, 2, 'orbit')
T.eq(mode, 'orbit', 'preview remains under the control of the game')
T.check(c:partsMenuClosed(true), 'dealer still tracked after twelve minutes')
tick(0.1)
T.eq(mode, 'chase', 'long purchase restored')
c:partsMenuOpening(true, 'parts')
tick(12, 3, 'partFocus')
tick(12, 4, 'orbit')
c.pendingParts = {}
c:partsMenuClosed(true)
tick(0.1)
T.eq(mode, 'chase', 'parts respawns preserve camera')
tick(90)
c.pendingParts = nil
tick(0.1, 5, 'orbit')
T.eq(mode, 'chase', 'undo after long bill carries mode to fresh ID')
T.check(Camera.cameraAction('nextView', {switch_camera={replacement='nextView'}}), 'renamed camera control')
T.check(Camera.cameraAction('camera_hotkey_2'), 'direct camera hotkey')
T.check(not Camera.cameraAction('steering'), 'ordinary driving does not cancel restoration')
c:cameraInput()
tick(0.1, nil, 'orbit')
tick(12)
T.eq(mode, 'orbit', 'explicit Orbit beats delayed restoration')
T.eq(io.files[path].mode, 'orbit', 'manual orbit remembered')
local writes = io.writes
tick(5)
c.hire = {}
tick(1, 6, 'driver')
tick(12)
T.eq(io.writes, writes, 'steady state and hired views never rewrite preference')

local broken = {clock=0, camera=cam, arrived=true, vehicleProvided=true, lastSample=c.lastSample}
Camera.attach(broken, {exists=function() error('read denied') end, mkdir=function() error('write denied') end})
T.check(pcall(broken.watchCamera, broken), 'unavailable preferences do not interrupt driving')
T.done('Driving camera memory')
