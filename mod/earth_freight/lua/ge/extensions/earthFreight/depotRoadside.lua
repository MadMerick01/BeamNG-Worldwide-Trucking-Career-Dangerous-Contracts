-- Use the same spot tag as BeamNG's Blacklist Parking Spots mission node.
-- Earth streams new spot objects. Track only fields we changed, never vehicles.
local layout=require('earthFreight/depotLayout')
local M={}

local function release(fields)
  if fields.tags.banned then fields:removeTag('banned') end
end

function M.clear(mesh)
  for fields in pairs(mesh.reservedCurbs or {}) do pcall(release,fields) end
  mesh.reservedCurbs,mesh.curbCheck=nil,nil
end

local function scan(runtime,parking)
  local mesh,frame=runtime.mesh,runtime.frame
  local data=runtime.spawned.depot
  local prior=mesh.reservedCurbs or {}
  mesh.reservedCurbs=prior
  local keep={}
  for i,r in ipairs(layout.savedDesign(data).ramps) do
    if not r.standard then
      local rf=layout.rampFrame(r)
      local half=r.width/2
      local x,y=layout.world(rf,layout.path(r,0,1))
      local centre=vec3(layout.world(frame,x,y,layout.rampZ(data.toes[i],0,1,r.width)))
      for _,item in ipairs(parking.findParkingSpots(centre,0,half*1.4+8) or {}) do
        local ps=item.ps
        local fields=ps and ps.customFields
        if fields and fields.tags and fields.tags.street and fields.addTag and fields.removeTag
            and (not fields.tags.banned or prior[fields]) then
          local u,v=layout.localPoint(rf,layout.localPoint(frame,ps.pos.x,ps.pos.y))
          local across=u-r.shift
          local edge=math.min(half,math.max(-half,across))
          local height=frame.z+layout.rampZ(data.toes[i],edge,1,r.width)
          -- Allow a parallel car's overhang at either end of the mouth.
          if math.abs(across)<=half+math.min(5,(ps.scl and ps.scl.y or 6)/2)
              and math.abs(v-layout.reach(r,across))<=4 and math.abs(ps.pos.z-height)<2 then
            if not fields.tags.banned then fields:addTag('banned') end
            if fields.tags.banned then prior[fields],keep[fields]=true,true end
          end
        end
      end
    end
  end
  for fields in pairs(prior) do if not keep[fields] then release(fields) end end
  mesh.reservedCurbs=keep
end

function M.update(runtime,now)
  local mesh=runtime.mesh
  if not mesh or not runtime.verified or not runtime.frame or runtime.driveJob
      or not runtime.spawned or not runtime.spawned.depot.access or now<(mesh.curbCheck or 0) then return end
  mesh.curbCheck=now+1
  local parking=rawget(_G,'gameplay_parking')
  if parking and parking.findParkingSpots then
    local ok=pcall(scan,runtime,parking)
    if not ok then M.clear(mesh); mesh.curbCheck=now+10 end
  elseif mesh.reservedCurbs then M.clear(mesh) end
end

return M
