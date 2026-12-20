local dir = arg[0]:match('^(.*)/') or '.'
local T = dofile(dir .. '/testlib.lua')
local exporter = dofile(dir .. '/../tools/vehicle-exporter/lua/ge/extensions/earthFreight/vehicleExporter.lua')
local configs = {
  { model_key = 'pickup', key = 'luxury', Source = 'BeamNG - Official', Value = 38000 },
  { model_key = 'pickup', key = 'base', Source = 'BeamNG', Value = 20000, preview = 'base.jpg' },
  { model_key = 'pickup', key = 'earth_freight_base', Source = 'BeamNG' },
  { model_key = 'pickup', key = 'mine', Source = 'Custom' },
  { model_key = 'pickup', key = 'modded', Source = 'BeamNG' },
  { model_key = 'pickup', key = 'unknown' },
  { model_key = 'pickup', key = '../bad', Source = 'BeamNG' },
}
core_vehicles = {
  getConfigList = function() return { configs = configs } end,
  getModelList = function() return { models = { van = { Name = 'Van', Source = 'BeamNG' } } } end,
  getModel = function(id) if id == 'pickup' then return { model = { Brand = 'Gavril', Name = 'D-Series' } } end end,
}
FS = {
  getGamePath = function() return 'C:/Game' end,
  getFileOriginInfo = function(_, path)
    if path:find('modded') then return { mountPath = 'C:/GameMods/' } end
    if path:find('base.pc', 1, true) then return { mountPath = 'C:/Game/content/' } end
  end,
  findFiles = function(_, path) return { path .. 'parts.jbeam' } end,
  fileExists = function() return true end,
}
local saved, output, message
function log(_, _, text) message = text end
function jsonReadFile(path)
  if path:find('luxury.pc', 1, true) then error('unreadable') end
  if path:find('info_base.json', 1, true) then
    return { Engine = 'I4', Transmission = 'Manual', Drivetrain = 'RWD', Axles = 2, ['Body Style'] = 'Pickup' }
  end
  if path:find('parts.jbeam', 1, true) then
    return { standard = { slotType = 'engine', information = { name = 'Standard', value = '800' } } }
  end
  return { parts = { engine = 'standard', accessory = '' }, licenseName = 'private' }
end
function jsonWriteFile(path, data) output, saved = path, data end
T.check(exporter.export(), message or 'export')
T.eq(output, '/earth_freight_vehicle_catalogue.json', 'output path')
T.eq(saved.stats.models, 2, 'includes model without stock')
T.eq(saved.stats.configs, 3, 'skips non-factory and unsafe keys')
T.eq(saved.stats.unknown, 1, 'marks ambiguous source')
T.eq(saved.stats.unreadableConfigs, 1, 'one missing file does not stop scan')
local m = saved.models.pickup
local c = m.configs[1]
T.eq(c.path, '/vehicles/pickup/base.pc', 'cheapest listed first')
T.eq(c.preview, 'base.jpg', 'matching image')
T.eq(c.axles, 2, 'extra fields from info file')
T.eq(c.transmission, 'Manual', 'transmission')
T.eq(c.parts.engine, 'standard', 'selected engine')
T.eq(c.parts.accessory, '', 'empty slot preserved')
T.eq(c.licenseName, nil, 'no plate')
T.eq(m.availableParts.standard.value, 800, 'price')
T.eq(saved.commonParts.standard.slot, 'engine', 'shared parts')
core_vehicles.getConfigList = function() return configs end
jsonWriteFile = function() return false end
T.eq(exporter.export(), false, 'write failure')
jsonWriteFile = function() saved = false end
configs = {}
T.eq(exporter.export(), false, 'empty catalogue fails')
T.check(saved, 'previous export retained')
T.done('Vehicle catalogue exporter')
