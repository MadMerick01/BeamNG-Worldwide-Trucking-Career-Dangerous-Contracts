-- Native Custom units are independent. Keep all saved and economic values metric.
local M={}
local function value(name)
  if settings and settings.getValue then
    local ok,v=pcall(settings.getValue,name)
    if ok then return v end
  end
end
function M.read()
  local length=value('uiUnitLength')
  return {distance=length=='imperial' and 'mi' or length=='metric' and 'km' or nil,
    weight=value('uiUnitWeight')=='lb' and 'lb' or 'kg',
    volume=value('uiUnitVolume')=='gal' and 'gal' or 'L',
    consumption=value('uiUnitConsumptionRate')=='imperial' and 'MPG' or 'L/100 km'}
end
function M.volume(ml,inventory)
  local gal=value('uiUnitVolume')=='gal'
  local n=ml/(gal and 3785.411784 or 1000)
  local whole,decimal=string.format(inventory and '%.1f' or '%.3f',n):match('^(%d+)(.*)$')
  local grouped=whole:reverse():gsub('(%d%d%d)','%1,'):reverse():gsub('^,','')
  return grouped..decimal:gsub('0+$',''):gsub('%.$','')..(gal and ' gal' or ' L')
end

-- A number with thousands separated, to digits decimals (none unless given): 34000 -> '34,000', 20 -> '20.0' at 1.
local function grouped(n, digits)
  local whole, decimal = string.format('%.' .. (digits or 0) .. 'f', n):match('^(%d+)(.*)$')
  if not whole then return tostring(n) end
  return whole:reverse():gsub('(%d%d%d)', '%1,'):reverse():gsub('^,', '') .. decimal
end

-- Litres in the player's BeamNG volume unit: '12.5 L' or '3.3 gal', to digits decimals (none unless given).
function M.litres(litres, digits)
  if value('uiUnitVolume') == 'gal' then return grouped(litres / 3.785411784, digits) .. ' gal' end
  return grouped(litres, digits) .. ' L'
end

-- Kilograms in the player's BeamNG weight unit: '150 kg' or '331 lb'.
function M.kilograms(kg)
  if value('uiUnitWeight') == 'lb' then return grouped(kg * 2.20462262) .. ' lb' end
  return grouped(kg, kg % 1 ~= 0 and 1 or 0) .. ' kg'
end

-- A heavy weight: tonnes ('10 t'), or pounds on lb ('22,046 lb').
function M.tonnes(kg)
  if value('uiUnitWeight') == 'lb' then return grouped(kg * 2.20462262) .. ' lb' end
  return grouped(kg / 1000, (kg / 1000) % 1 ~= 0 and 1 or 0) .. ' t'
end
return M
