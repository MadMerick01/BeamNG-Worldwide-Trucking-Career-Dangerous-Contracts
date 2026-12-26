-- Shared vehicle-side wind sampler. The environment extension lives in GE.
-- Only finite, world-space vectors in metres/second can cross the VM boundary.
local M = {}
local function valid(x)
  return type(x)=='number' and math.abs(x)<=150
end

-- Sent four times a second, never once per physics step. Only the numeric
-- vehicle ID and a fixed controller name are substituted in this request.
local query = [[
local car = be:getObjectByID(%d)
local env = core_environment or extensions.core_environment
if car and env and env.getGroundWind then
  local ok,x,y,z = pcall(function()
    local a,b,c = env.getGroundWind()
    if type(a)=='number' then return a,b,c end
    if type(a)=='table' then return a.x or a[1],a.y or a[2],a.z or a[3] or 0 end
    return a.x,a.y,a.z
  end)
  if ok and type(x)=='number' and type(y)=='number' and type(z)=='number'
      and math.abs(x)<=150 and math.abs(y)<=150 and math.abs(z)<=150 then
    car:queueLuaCommand(string.format("local c=controller.getController('%s') if c and c.windSample then c.windSample(%%.9g,%%.9g,%%.9g) end",x,y,z))
  end
end
]]

function M.new(name)
  assert(name=='efPlaneFlight' or name=='efHeliFlight')
  local elapsed,age,time=0,2,0
  local x,y,z=0,0,0
  local wind={x=0,y=0,z=0}
  local request
  local function sample(a,b,c)
    if valid(a) and valid(b) and valid(c) then x,y,z,age=a,b,c,0 end
  end
  local function update(dt,assisted)
    elapsed,age,time=elapsed-dt,age+dt,time+dt
    if elapsed<=0 and obj and obj.queueGameEngineLua and obj.getID then
      elapsed=0.25
      request=request or query:format(obj:getID(),name)
      obj:queueGameEngineLua(request)
    end
    if age>1 then x,y,z=0,0,0 end
    -- Small, coherent gusts only in wind, never random per-frame impulses.
    local scale=assisted and 0.5 or 1
    local gust=assisted and 0 or math.min(1.5,0.08*math.sqrt(x*x+y*y))
    local k=1-math.exp(-dt/0.45)
    wind.x=wind.x+k*(scale*x+gust*math.sin(1.17*time)-wind.x)
    wind.y=wind.y+k*(scale*y+gust*math.sin(1.91*time)-wind.y)
    wind.z=wind.z+k*(scale*z+0.4*gust*math.sin(2.61*time)-wind.z)
    return wind
  end
  return sample,update
end
return M
