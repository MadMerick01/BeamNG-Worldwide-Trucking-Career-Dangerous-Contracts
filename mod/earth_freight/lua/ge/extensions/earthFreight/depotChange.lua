-- Surface filtering for aerial redevelopment. The retiring mesh stays live
-- until the replacement, its approaches and any purchased pump are ready.
local layout=require('earthFreight/depotLayout')
local scene=require('earthFreight/depotScene')
local M={}

function M.retiring(runtime,site)
  local mesh,frame=runtime.mesh,runtime.frame
  if not mesh or not frame or runtime.spawned~=site then return end
  local data=site.depot
  local design=layout.savedDesign(data)
  local bounds=layout.rectangles(data.bays,design)
  local slab={bounds[1]}
  local tops={}
  local function add(obj)
    local ok,box=pcall(function() return obj:getWorldBox() end)
    if ok and box and box.minExtents and box.maxExtents then
      tops[#tops+1]={box.minExtents,box.maxExtents}
    end
  end
  for i,o in ipairs(design and design.objects or {}) do
    if o.collision and mesh.extras then add(mesh.extras[i]) end
  end
  for _,obj in ipairs(mesh.station or {}) do add(obj) end
  for _,gate in ipairs(mesh.gates or {}) do
    for _,obj in pairs(gate.panels) do add(obj) end
  end
  return function(wx,wy,hit)
    local x,y=layout.localPoint(frame,wx,wy)
    local z=hit-frame.z
    if not layout.contains(bounds,x,y,0.15) then return false end
    if layout.contains(slab,x,y,0.05) then
      if math.abs(z)<0.045 or scene.yardHit(mesh,x,y,z) then return true end
      -- Native shapes have no procedural triangles. Only discount a matching
      -- top at the registered object, never the entire building footprint.
      for _,pair in ipairs(tops) do
        local lo,hi=pair[1],pair[2]
        if wx>=lo.x and wx<=hi.x and wy>=lo.y and wy<=hi.y and math.abs(hit-hi.z)<0.12 then return true end
      end
    end
    if mesh.drive then
      local h=scene.driveHeight(mesh.drive,x,y)
      return h and math.abs(z-h)<0.045
    end
    return false
  end
end
return M
