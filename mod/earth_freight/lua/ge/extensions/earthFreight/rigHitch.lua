-- Resolve only adjacent, owned commercial records. Persist names, never CIDs.
local M = {}
local supported = {fifthwheel=true, fifthwheel_v2=true, pintle=true, tow_hitch=true}

function M.clean(link)
  if type(link)~='table' or not supported[link.tag] then return end
  local function name(x) return type(x)=='string' and #x<=100 and x or nil end
  return {tag=link.tag, rear=name(link.rear), front=name(link.front), receiver=name(link.receiver)}
end

-- 0.41 appends every attach event, but removes only one tuple on
-- detach. Its separate adjacency map clears both directions at once.
function M.current(a,b)
  local graph=core_vehicles.vehsCouplings
  return not graph or not graph[a] or not graph[b] or graph[a][b] or graph[b][a] or false
end

function M.edge(a,b)
  if not M.current(a,b) then return end
  local edges=core_vehicles.attachedCouplers
  for i=#edges,1,-1 do
    local e=edges[i]
    if e[1]==a and e[2]==b then return true,e[3],e[4] end
    if e[2]==a and e[1]==b then return true,e[4],e[3] end
  end
end

local function resolve(a,b,live,rear,front,loose)
  local cache=core_vehicles.vehsCouplerCache or {}
  local hint=b.record.rigLink
  local match
  for i,n in pairs(cache[a.id] or {}) do
    local tag=n.couplerTag
    if supported[tag] and (live and i==rear or not live and hint and hint.tag==tag
        and (loose or not hint.rear or hint.rear==n.name)) then
      for j,t in pairs(cache[b.id] or {}) do
        if (live and j==front or not live and (t.tag==tag or hint.front and hint.receiver and hint.receiver==t.tag) and (loose or not hint.front or hint.front==t.name)) then
          if match then return nil,true end
          match={rear=i,front=j,tag=tag, hint=M.clean({tag=tag,rear=n.name,front=t.name,receiver=t.tag})}
        end
      end
    end
  end
  return match
end

function M.resolve(a,b,live,rear,front,legacy)
  local match=resolve(a,b,live,rear,front)
  if match or live then return match end
  -- Configuration changes can rename both nodes. Require one compatible pair.
  if b.record.rigLink then return resolve(a,b,false,nil,nil,true) end
  if not legacy then return end
  local found
  for tag in pairs(supported) do
    local candidate,ambiguous=resolve(a,{id=b.id,record={rigLink={tag=tag}}},false)
    if ambiguous then return end
    if candidate then
      if found then return end
      found=candidate
    end
  end
  return found
end

-- Rotate the deformed receiver offset with the reference cluster, then
-- solve the reference position. The anchor can also be a planned tow pose.
function M.pose(v,front,anchor,dir,up,straight)
  local pin=v:getNodePosition(front)
  local delta=anchor-v:getPosition()-pin
  local forward=v:getDirectionVector()
  local dot=forward:dot(dir)
  local q
  if straight or dot<.999 then
    q=quatFromDir(forward,v:getDirectionVectorUp()):inversed()*quatFromDir(dir,up)
    pin=q*pin
  end
  return {pos=anchor-pin,q=q,gap=delta:length(),dz=delta.z,dot=dot}
end

function M.move(v,pose)
  local ref,p,q=v:getRefNodeId(),pose.pos,pose.q
  assert(v:setClusterPosRelRot(ref,p.x,p.y,p.z,q and q.x or 0,q and q.y or 0,
    q and q.z or 0,q and q.w or 1)~=false)
  v:applyClusterVelocityScaleAdd(ref,0,0,0,0)
end

-- The dryvan click calls toggleCouplers('pintle',true,false,false).
-- Use only its attach branch. Native latching is tag-based, so require
-- one hook and exclude competing eyes within its configured radius.
local function pintle(a,b,link,offset,gap)
  local cache=core_vehicles.vehsCouplerCache
  local hook=cache[a.id][link.rear]
  local radius=hook.couplerRadius or .2
  if gap>radius or offset.x^2+offset.y^2>.35^2 then return false,gap end
  for cid,n in pairs(cache[a.id]) do
    if cid~=link.rear and n.couplerTag=='pintle' then return false,gap end
  end
  local anchor=a.obj:getPosition()+a.obj:getNodePosition(link.rear)
  for id,nodes in pairs(cache) do
    for cid,n in pairs(nodes) do
      if n.tag=='pintle' and (id~=b.id or cid~=link.front) then
        local other=getObjectByID(id)
        if other and (not other.getActive or other:getActive())
          and (anchor-other:getPosition()-other:getNodePosition(cid)):length()<=radius then return false,gap end
      end
    end
  end
  local cmd=string.format([[
    local n=v.data.nodes[%d]
    if n and n.couplerTag=='pintle' and not beamstate.attachedCouplers[n.cid] then
      beamstate.attachCouplers('pintle')
    end]],link.rear)
  return a.obj:queueLuaCommand(cmd)~=false,gap
end

function M.request(a,b,link,repair)
  local u,v=a.obj,b.obj
  local offset=u:getPosition()+u:getNodePosition(link.rear)-v:getPosition()-v:getNodePosition(link.front)
  local gap=offset:length()
  if not repair and link.tag=='pintle' then return pintle(a,b,link,offset,gap) end
  if not (gap<=.12 and (u:getVelocity()-v:getVelocity()):length()<.5) then return false,gap end
  local drawbar=link.tag=='pintle' or link.tag=='tow_hitch'
  local cmd=string.format([[
    local n=v.data.nodes[%d]
    if n and n.couplerTag==%q and not (beamstate and beamstate.attachedCouplers and beamstate.attachedCouplers[n.cid]) then
      obj:attachExternalCoupler(%d,%d,%d,n.couplerStrength or %d,n.couplerRadius or %f,
        n.couplerLockRadius or .025,n.couplerLatchSpeed or .3,%s)
    end]],link.rear,link.tag,link.rear,b.id,link.front,drawbar and 1000000 or 10000000,
    drawbar and .2 or .5,drawbar and 'n.couplerTargets or 0' or '0')
  return u:queueLuaCommand(cmd)~=false,gap
end

return M
