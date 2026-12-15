local T = dofile((arg[0]:match('^(.*)[/\\]') or '.') .. '/testlib.lua')
require('fixtures')
local units = require('earthFreight/distanceUnits')
local trials = require('earthFreight/trials')

-- Kilometres or miles (distanceUnits.lua), from BeamNG's own Units setting: kilometres until it says miles, and only the words change.
do
  T.eq(units.imperial, false, 'kilometres by default')
  T.eq(units.km(12.34), '12.3 km', 'one decimal in km')
  T.eq(units.metres(2000, '%d'), '2 km', 'whole km')
  T.eq(units.kmh(80), '80 km/h', 'speed in km/h')
  T.check(units.set('mi'), 'miles picked')
  T.eq(units.km(16.09344), '10.0 mi', 'km to miles')
  T.eq(units.metres(1609.344 * 25.6), '25.6 mi', 'metres to miles')
  T.eq(units.km(800, '%d'), '497 mi', 'whole miles')
  T.eq(units.metres(2000, '%d'), '1.2 mi', 'a small whole number of km keeps a decimal in miles')
  T.eq(units.km(1.609344, '%d'), '1 mi', 'without a trailing .0')
  T.eq(units.kmh(80), '50 mph', 'speed in mph')
  T.eq(units.name(), 'mi', 'named mi')
  T.check(units.set('km'), 'back to km')
  T.eq(units.imperial, false, 'back to kilometres')
  units.set('nonsense'); T.eq(units.imperial, false, 'anything else is kilometres')
end

-- A game message follows it: Time Trials' track rules.
do
  local function far(metres) return { lat = metres / 111195, lon = 0, alt = 0, heading = 0, width = 10 } end
  local track = { id = 'x', name = 'Long one', type = 'sprint', checkpoints = { far(0), far(30000), far(61000) } }
  local _, why = trials.checkTrack(track)
  do
    T.check(why:find('60 km', 1, true) ~= nil, 'the limit in km: ' .. tostring(why))
    units.set('mi')
    _, why = trials.checkTrack(track)
    T.check(why:find('37 mi', 1, true) ~= nil, 'the limit in miles: ' .. tostring(why))
    units.set('km')
  end
end

local native=require('earthFreight/measurements')
settings={getValue=function(k) return ({uiUnitLength='imperial',uiUnitWeight='kg',uiUnitVolume='l',uiUnitConsumptionRate='imperial'})[k] end}
T.eq(native.read().distance,'mi','native distance')
T.eq(native.read().weight,'kg','independent weight')
T.eq(native.read().consumption,'MPG','independent consumption')
T.eq(native.volume(17105899,true),'17,105.9 L','inventory display')
T.eq(native.volume(17700000),'17,700 L','diesel quantity')
T.eq(native.volume(200000000),'200,000 L','capacity')
-- The game's own messages and the help follow the weight and volume settings too.
T.eq(native.litres(20, 1),'20.0 L','litres to one decimal'); T.eq(native.litres(34000),'34,000 L','a tanker in litres')
T.eq(native.kilograms(150),'150 kg','kilograms'); T.eq(native.tonnes(8000),'8 t','tonnes')
settings={getValue=function(k) return ({uiUnitLength='imperial',uiUnitWeight='lb',uiUnitVolume='gal'})[k] end}
T.eq(native.litres(34000),'8,982 gal','a tanker in gallons'); T.eq(native.litres(20, 1),'5.3 gal','to one decimal')
T.eq(native.kilograms(150),'331 lb','pounds'); T.eq(native.tonnes(8000),'17,637 lb','a heavy weight in pounds')
settings.getValue=function() error('unavailable') end
T.eq(native.volume(1250),'1.25 L','volume fallback')
T.eq(native.read().distance,nil,'no setting: the game keeps kilometres')
T.done('BeamNG units')
