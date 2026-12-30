-- Financial model for one asset. Native scores indicate a signal, not a
-- destruction fraction. Only the vehicle-side probe sees JBeam arrays.
local C=require('earthFreight/policyConfig')
local mods=require('earthFreight/modPrices')
local M={}
local function dollars(x) return math.floor(x+.5) end

local function clean(s)
  if type(s)~='string' or s:find('0[xX]%x+') or s:match('^%s*$') or s=='nil' then return end
  return (s:gsub('%c',' '))
end

local function label(x,depth)
  if depth>3 then return end
  if type(x)=='table' then
    local s=label(x.txt or x.key,depth+1)
    if s and type(x.ctx)=='table' then
      for k,v in pairs(x.ctx) do
        if type(k)=='string' and k:match('^%w+$') then
          local token=k:upper()
          local replacement=label(v,depth+1)
          if replacement then
            s=s:gsub('{{%s*'..k..'%s*|%s*translate%s*}}',function() return replacement end)
            s=s:gsub('{{%s*'..k..'%s*}}',function() return replacement end)
            if k=='brand1' then token='BRAND' end
            s=s:gsub('%f[%w]'..token..'%f[%W]',function() return replacement end)
          end
        end
      end
    end
    return s or label(x.name or x.text or x.label or x.fallback or x.en or x[1],depth+1)
  end
  local s=clean(x)
  if not s then return end
  if translateLanguage then
    local ok,tr=pcall(translateLanguage,s,s,true)
    if ok and clean(tr) and tr~=s then return clean(tr) end
  end
  if s:match('^ui%.') then return s:match('%.name%.(.+)') or s:match('%.brand%.(.+)') end
  return s
end

function M.name(x,id,default)
  local s=label(x,0)
  if s then
    s=clean(s:gsub('{{.-}}',''):gsub('^%s+',''):gsub('%s+$',''))
    if s and (s:find('|') or s:find('[{}]') or s:find('^ui%.')) then s=nil end
  end
  if s and not s:find('[/_]') then return s end
  local key=clean((s or clean(id) or ''):match('([^/]+)$'))
  if not key then return default or 'Vehicle component' end
  local name=key:gsub('^us_semi_',''):gsub('_',' '):gsub('%f[%a]%l',string.upper)
  return clean(name) or default or 'Vehicle component'
end

-- Functional failures still represent physical work when BeamNG maps
-- a tyre to a wheel-data helper instead of the tyre itself.
local function excluded(r,name)
  if r.fault then return false end
  local id=(r.id or ''):lower()
  local text=name:lower()
  return r.helper or id:find('wheel_?data') or id:find('occupant') or text:find('occupant')
    or id:find('_driver$') or id:find('driver_model') or id:find('^driver$') or text=='driver' or text=='driver model'
    or id:find('_paint_design') or id:find('_paint_selection') or id:find('_config_only')
    or id:find('_cosmetic_metadata')
end

function M.evaluate(parts)
  if not parts or not parts.valid or type(parts.rows)~='table' then return end
  local list={}
  for path,r in pairs(parts.rows) do
    local correction=mods.part(r.id,nil)
    local value=correction or r.value
    local estimated=correction==nil and (type(value)~='number' or not (value>0 and value<math.huge))
    local name=M.name(r.name,r.id or path)
    local skip=excluded(r,name)
    if skip then value,estimated=0,false
    elseif estimated then value=700 end
    local qualifies=r.integrity==0 or r.fault or r.geometry
    list[#list+1]={path=path,name=name,kind='Replace',
      estimated=estimated or nil,cost=qualifies and dollars(value*C.componentReplacementRate) or 0,
      value=value,native=r.value,score=r.score,integrity=r.integrity,count=r.count,
      geometry=r.geometry,distorted=r.distorted,internal=r.internal,pendingGeometry=r.pendingGeometry,
      affected=r.affected,broken=r.broken,groups=r.groups,lost=r.lost,fault=r.fault,
      pricing=skip and 'non-billable' or estimated and 'missing or invalid value' or value~=r.value and 'mod correction' or nil}
  end
  table.sort(list,function(a,b) return a.path<b.path end)
  return list
end

function M.lines(a)
  if a.lines then
    for _,line in ipairs(a.lines) do
      if not clean(line.name) or line.name:find('{{',1,true) then line.name=M.name(line.name,line.path) end
    end
    return a.lines
  end
  if not a.cost or a.cost<=0 then return {} end
  return {{name=a.fallback and 'Vehicle damage estimate' or 'Previous assessment',cost=a.cost}}
end

-- Freeze historical amounts. For an unitemised bill conservatively assume
-- the first valid snapshot belongs to the old incident, irrespective of price.
function M.merge(a,list)
  local existing={}
  local changed=false
  local unassigned=not a.lines
  if a.lines and not a.covered then
    for _,line in ipairs(a.lines) do if not line.path then unassigned=true break end end
  end
  if unassigned and a.cost>0 then
    a.lines=M.lines(a)
    a.covered=a.covered or {}
    for _,item in ipairs(list) do
      if item.cost>0 then a.covered[item.path]=item.cost end
    end
    changed=true
  end
  a.lines=M.lines(a)
  for _,line in ipairs(a.lines) do if line.path then existing[line.path]=line end end
  for _,item in ipairs(list) do
    local path=item.path
    -- Each installed path contributes at most its one replacement price.
    local add=item.cost
    if add>0 and not existing[path] and not (a.covered and a.covered[path]) then
      a.lines[#a.lines+1]={path=path,name=item.name,cost=add,kind=item.kind,estimated=item.estimated}
      existing[path]=true
      a.cost,changed=a.cost+add,true
    end
  end
  return changed
end

function M.damaged(report)
  local list=M.evaluate(report)
  if not list then return end
  local result={}
  for _,item in ipairs(list) do if item.cost>0 or item.pendingGeometry and item.value>0 then result[item.path]=true end end
  return result
end

-- A whole-body reset is the only operation. On a partial outcome the
-- remaining paths stay invoiced, even when the engine's raw counter fell.
function M.split(item,remaining)
  if not remaining or not item.lines then return item end
  local paid={asset=item.asset,raw=item.raw,name=item.name,position=item.position,cost=0,lines={}}
  local left={cost=0,lines={}}
  for _,line in ipairs(item.lines) do
    local target=line.path and not remaining[line.path] and paid or left
    target.lines[#target.lines+1]=line
    target.cost=target.cost+line.cost
  end
  if paid.cost>0 then return paid,left.cost>0 and left or nil end
end

function M.valid(lines,total)
  if lines==nil then return true end
  if type(lines)~='table' then return false end
  local seen,sum={},0
  for _,line in ipairs(lines) do
    if type(line)~='table' or type(line.name)~='string' or type(line.cost)~='number'
      or line.cost<=0 or line.cost~=math.floor(line.cost) then return false end
    if line.path then
      if type(line.path)~='string' or seen[line.path] then return false end
      seen[line.path]=true
    end
    sum=sum+line.cost
  end
  return sum==total
end
return M
