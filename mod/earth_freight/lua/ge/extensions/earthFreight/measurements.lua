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
return M
