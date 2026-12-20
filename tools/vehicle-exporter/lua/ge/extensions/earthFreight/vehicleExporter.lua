-- Developer-only GE Lua extension. Reads the mounted catalogue without changing the player vehicle.
local M = {}
local output = '/earth_freight_vehicle_catalogue.json'

local function read(fn, ...)
  if type(fn) ~= 'function' then return end
  local ok, result = pcall(fn, ...)
  if ok and type(result) == 'table' then return result end
end

local function valid(key)
  return type(key) == 'string' and key ~= '' and key ~= '.' and key ~= '..'
    and not key:find('[/\\%c]')
end

local function number(value)
  local n = tonumber(value)
  if n and n > -math.huge and n < math.huge then return n end
end

local function label(value)
  if type(value) == 'string' and value ~= '' then return value end
end

-- Prefer the game's file origin over a Source label inherited from a model.
-- Never include host paths or the contents of private player configurations.
local function origin(path, source, game)
  local info = read(FS.getFileOriginInfo, FS, path)
  if info and game then
    local pathOnDisk = label(info.mountPath) or label(info.archivePath)
    if pathOnDisk then
      local normal = pathOnDisk:lower():gsub('\\', '/') .. '/'
      if normal:sub(1, #game) == game then return 'factory' end
      if normal:match('^%a:/') or normal:sub(1, 1) == '/' then return 'external' end
    end
  end
  if source and source:lower():match('^beamng') then return 'factory' end
  return 'unknown'
end

-- A directory inventory includes optional parts. It does not imply every part
-- fits every configuration. Shared parts are stored only once.
local function scanParts(dir, game, stats)
  local files = read(FS.findFiles, FS, '/vehicles/' .. dir .. '/', '*.jbeam', -1, true, false)
  local parts = {}
  if not files or #files == 0 then stats.emptyPartScans = stats.emptyPartScans + 1 end
  for _, path in ipairs(files or {}) do
    local kind = origin(path, nil, game)
    if kind ~= 'external' then
      local definitions = read(jsonReadFile, path)
      if not definitions then stats.unreadableJbeam = stats.unreadableJbeam + 1 end
      for key, def in pairs(definitions or {}) do
        if type(key) == 'string' and type(def) == 'table' and (def.slotType or def.information) then
          local meta = type(def.information) == 'table' and def.information or {}
          parts[key] = { name = label(meta.name), value = number(meta.value),
            slot = label(def.slotType), origin = kind }
        end
      end
    end
  end
  return parts
end

local function config(info, model, key, path, kind, stats)
  local file = read(jsonReadFile, path)
  local metaPath = '/vehicles/' .. info.model_key .. '/info_' .. key .. '.json'
  if FS:fileExists(metaPath) then
    local meta = read(jsonReadFile, metaPath)
    if meta then
      for k, v in pairs(info) do meta[k] = v end
      info = meta
    end
  end
  local row = { key = key, path = path, origin = kind, source = label(info.Source),
    name = label(info.Configuration) or label(info.Name) or key,
    configType = label(info['Config Type']), price = number(info.Value), preview = label(info.preview),
    bodyStyle = label(info['Body Style']) or label(model['Body Style']),
    engine = label(info.Engine) or label(info['Engine Type']),
    transmission = label(info.Transmission) or label(info['Transmission Type']),
    drivetrain = label(info.Drivetrain), axles = number(info.Axles or info['Axle Count']),
    parts = {} }
  if not file then stats.unreadableConfigs = stats.unreadableConfigs + 1 end
  row.readable = file ~= nil
  local parts = file and (file.parts or (not file.format and file))
  if type(parts) == 'table' then
    for slot, name in pairs(parts) do
      if type(slot) == 'string' and type(name) == 'string' then row.parts[slot] = name end
    end
  end
  if not next(row.parts) then stats.noExplicitParts = stats.noExplicitParts + 1 end
  return row
end

local function collect(vehicles)
  local list = read(vehicles.getConfigList)
  if not list then return nil, 'Vehicle catalogue unavailable. Load a level and try again.' end
  local ok, root = pcall(function() return FS:getGamePath() end)
  local game = ok and label(root) and root:lower():gsub('\\', '/'):gsub('/+$', '') .. '/'
  local stats = { models = 0, configs = 0, unknown = 0, skipped = 0, unreadableConfigs = 0,
    noExplicitParts = 0, emptyPartScans = 0, unreadableJbeam = 0 }
  local result = { schema = 1, stats = stats, models = {} }
  local function addModel(id, meta)
    if not result.models[id] then
      local detail = read(vehicles.getModel, id)
      local m = detail and detail.model or meta or {}
      result.models[id] = { name = label(m.Name) or id, brand = label(m.Brand),
        type = label(m.Type), ['Body Style'] = label(m['Body Style']), configs = {} }
      stats.models = stats.models + 1
    end
    return result.models[id]
  end
  local models = read(vehicles.getModelList) or {}
  for key, m in pairs(models.models or models) do
    if type(m) == 'table' then
      local id = m.key or m.model_key or key
      if valid(id) and origin('/vehicles/' .. id .. '/info.json', m.Source, game) == 'factory' then
        addModel(id, m)
      end
    end
  end
  for _, info in pairs(list.configs or list) do
    local id = type(info) == 'table' and info.model_key
    local key = id and info.key
    if valid(id) and valid(key) and not key:lower():match('^earth_freight_') and info.Source ~= 'Custom' then
      local path = '/vehicles/' .. id .. '/' .. key .. '.pc'
      local source = label(info.Source)
      local kind = origin(path, source, game)
      if kind == 'factory' or (kind == 'unknown' and not source and FS:fileExists('/vehicles/' .. id .. '/info_' .. key .. '.json')) then
        local model = addModel(id)
        model.configs[#model.configs + 1] = config(info, model, key, path, kind, stats)
        stats.configs = stats.configs + 1
        if kind == 'unknown' then stats.unknown = stats.unknown + 1 end
      else
        stats.skipped = stats.skipped + 1
      end
    else
      stats.skipped = stats.skipped + 1
    end
  end
  if stats.configs == 0 then return nil, 'No factory candidates found. Load a level and try again.' end
  for id, model in pairs(result.models) do
    table.sort(model.configs, function(a, b)
      if a.price == b.price then return a.key < b.key end
      return (a.price or math.huge) < (b.price or math.huge)
    end)
    model.availableParts = scanParts(id, game, stats)
  end
  result.commonParts = scanParts('common', game, stats)
  return result
end

function M.export()
  local vehicles = core_vehicles or (extensions and extensions.core_vehicles)
  local ok, data, reason = pcall(collect, vehicles or {})
  if not ok or not data then
    log('E', 'vehicleExporter', tostring(reason or data))
    return false
  end
  local wrote, status = pcall(jsonWriteFile, output, data, true)
  if not wrote or status == false or not FS:fileExists(output) then
    log('E', 'vehicleExporter', 'Could not write ' .. output)
    return false
  end
  local s = data.stats
  log('I', 'vehicleExporter', string.format('%s saved. %d models, %d configs, %d uncertain origins, %d unreadable configs, %d unreadable JBeam files.',
    output, s.models, s.configs, s.unknown, s.unreadableConfigs, s.unreadableJbeam))
  return true
end

return M
