-- No world movement commands. Only the local camera pose and owner-scoped input masks.
local M={}
local owner='earthFreightDepotPlacement'
local maps={'VehicleCommon','VehicleSpecific','Walking','Unicycle','Camera','FreeCamera'}
-- Vehicle Lua owns the last movement vector. Masking input alone cannot
-- cancel a latched vector. Keep the previous freeze state on each object.
local lock=[[
  if controller and controller.setFreeze and controller.wwDepotLock==nil then
    controller.wwDepotLock=controller.isFrozen==true
    controller.setFreeze(1)
  end
]]
local unlock=[[
  if controller and controller.wwDepotLock~=nil then
    local main=controller.mainController
    if main and main.walkLeftRightRaw then main.walkLeftRightRaw(0); main.walkUpDownRaw(0) end
    controller.setFreeze(controller.wwDepotLock and 1 or 0)
    controller.wwDepotLock=nil
  end
]]
local function hold(s,vehicle)
  if not vehicle then return end
  local origin=vehicle:getPosition()
  s.held[#s.held+1]={object=vehicle,origin=origin}
  vehicle:queueLuaCommand(lock)
end

function M.close(p)
  local s=p and p.camera
  if not s then return end
  p.camera=nil
  for _,item in ipairs(s.held) do pcall(function() item.object:queueLuaCommand(unlock) end) end
  if s.free then pcall(commands.setGameCamera,0) end
  pcall(function()
    if s.car and gameplay_walk.isWalking() and be:getObjectByID(s.car:getId())==s.car
        and (getPlayerVehicle(0):getPosition()-s.car:getPosition()):length()<12 then
      gameplay_walk.getInVehicle(s.car,0)
    end
  end)
  if s.mode then pcall(core_camera.setByName,0,s.mode,false) end
  pcall(core_input_actionFilter.clearActionMapPlayerMasks,owner)
end

function M.open(p,now,parkedId)
  local ok=pcall(function()
    local filter=core_input_actionFilter
    assert(filter and filter.clearActionMapPlayerMasks and filter.setActionMapPlayerMask)
    assert(commands and commands.isFreeCamera and not commands.isFreeCamera(0))
    local s={held={},mode=core_camera.getActiveCamName(0),yaw=p.heading,zoom=440,x=0,y=0,untilAt=now+8}
    p.camera=s
    -- The player stays in the truck, frozen, and only the camera flies. Getting out spawned a walker,
    -- which online is a new BeamMP vehicle that can be swapped or removed under the camera and close it.
    s.walking=gameplay_walk.isWalking()
    s.fromCar=not s.walking
    s.walker=assert(getPlayerVehicle(0)):getId()
    hold(s,getPlayerVehicle(0))
    hold(s,s.car or parkedId and be:getObjectByID(parkedId))
    for _,name in ipairs(maps) do assert(filter.setActionMapPlayerMask(owner,name,-2)) end
    s.free=true
    commands.setFreeCamera(0)
    assert(commands.isFreeCamera(0))
    p.fixed=true
  end)
  if not ok then M.close(p) end
  return ok
end

function M.adjust(p,action,now)
  local s=p.camera
  if not s then return false end
  if action=='heartbeat' then s.untilAt=now+8
  elseif action=='angle' then s.angled=not s.angled
  elseif action=='orbitLeft' then s.yaw=s.yaw-15
  elseif action=='orbitRight' then s.yaw=s.yaw+15
  elseif action=='zoomIn' then s.zoom=math.max(70,s.zoom-40)
  elseif action=='zoomOut' then s.zoom=math.min(700,s.zoom+40)
  elseif action=='centre' then s.x,s.y,s.zoom=0,0,440
  elseif action=='panN' then s.y=math.min(900,s.y+25)
  elseif action=='panS' then s.y=math.max(-900,s.y-25)
  elseif action=='panE' then s.x=math.min(900,s.x+25)
  elseif action=='panW' then s.x=math.max(-900,s.x-25)
  else return false end
  return true
end

function M.update(p,adapter,now)
  local s=p.camera
  if not s then return true end
  local ok,why=pcall(function()
    assert(now<s.untilAt,'the HUD stopped answering')
    assert(commands.isFreeCamera(0),'the free camera was switched off')
    assert(gameplay_walk.isWalking()==s.walking,'got in or out of the vehicle')
    assert(getPlayerVehicle(0):getId()==s.walker,'the player vehicle changed')
    local x,y,z=adapter:depotFrame(p.point)
    for _,item in ipairs(s.held) do
      local pos=item.object:getPosition()
      local start=item.origin
      if pos.x and start.x then
        assert((pos.x-start.x)^2+(pos.y-start.y)^2<4,'vehicle moved during placement')
      end
    end
    if guihooks and guihooks.trigger and now>=(s.hintAt or 0) then
      guihooks.trigger('Message',{category='walkingmode',player=0,clear=true})
      s.hintAt=now+1
    end
    if not z then return end
    local a=math.rad(s.yaw)
    local pitch=math.rad(s.angled and 55 or 89.9)
    local dir=vec3(math.sin(a)*math.cos(pitch),math.cos(a)*math.cos(pitch),-math.sin(pitch))
    local q=quatFromDir(dir,vec3(0,0,1))
    core_camera.setPosRot(0,x+s.x-dir.x*s.zoom,y+s.y-dir.y*s.zoom,
      (adapter:depotGround(x,y) or z)-dir.z*s.zoom,q.x,q.y,q.z,q.w)
  end)
  if not ok then
    -- assert adds the file and line; the player sees only the reason.
    p.cameraStop=(tostring(why):gsub('^[^\n]-:%d+: ',''))
    if log then log('W','wwDepot','placement camera closed: '..tostring(why)) end
  end
  return ok
end
return M
