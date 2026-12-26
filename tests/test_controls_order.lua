-- controlsOrder.lua: every action in the game's Controls list gets a place, and the Waler's own come first in it.
local dir = arg[0]:match('^(.*)[/\\]') or '.'
local T = dofile(dir .. '/testlib.lua')
local json = require('json')
local O = dofile(dir .. '/../mod/earth_freight/lua/ge/extensions/earthFreight/controlsOrder.lua')

local list = { door = { title = 'Toggle Left Door' }, axis = { order = 0.01 }, text = { order = '3' } }
local calls = 0
local input = { getActiveActions = function() calls = calls + 1; return list end }
O.install(input)
local got = input.getActiveActions()
T.eq(got, list, 'the game gets its own table'); T.eq(got.door.order, O.LAST, 'an action without an order goes last')
T.eq(got.text.order, O.LAST, 'so does one that is not a number'); T.eq(got.axis.order, 0.01, 'the others stay')
local once = input.getActiveActions
O.install(input); T.eq(input.getActiveActions, once, 'wrapped once'); once(); T.eq(calls, 2, 'the game\'s own list is asked each time')
list = { new = {} }; T.eq(input.getActiveActions().new.order, O.LAST, 'another vehicle\'s list too')
input = { getActiveActions = function() return { a = {} } end }
O.install(input); T.eq(input.getActiveActions().a.order, O.LAST, 'and after the game loads it afresh')
T.check(pcall(O.install, nil) and pcall(O.install, {}), 'without the game\'s list nothing happens')

local f = io.open(dir .. '/../mod/earth_freight/vehicles/ef_packhorse/input_actions_ef_packhorse.json')
local actions = json.decode((('\n' .. f:read('*a')):gsub('\n//[^\n]*', ''))); f:close()
local seen, count = {}, 0
for name, a in pairs(actions) do
  T.check(type(a.order) == 'number' and a.order < 1, name .. ' comes before the game\'s own'); T.check(not seen[a.order], name .. ' has a place of its own')
  seen[a.order], count = name, count + 1
end
for i, name in ipairs({ 'efh_pitch', 'efh_roll', 'efh_yaw', 'efh_collective', 'efh_throttle' }) do T.eq(seen[i / 100], name, name .. ' is an axis near the top') end
T.eq(count, 19, 'all Waler controls including Realistic mode')
T.done('test_controls_order')
