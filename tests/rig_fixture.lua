-- The controller still owns the invoice, licence, save and verification checks.
return function(c,objects,links)
  be={getObjectCount=function() return 0 end,getObject=function() end}
  function vec3(x,y,z) return {x=x,y=y,z=z} end
  function castRayStatic(p,d,n) return d.z==0 and n or p.z end
  function c.adapter:rigReady() return true end
  function c.adapter:depotVehicles() return {} end
  function c.garage:pinReset() return true end
  function c.garage:depotVehicleGeometry(id)
    return {x=0,y=-6*id,z=1,cx=0,cy=-6*id,cz=1,halfWidth=1,halfLength=3,halfHeight=1,heading=0,speed=0}
  end
  core_vehicles=core_vehicles or {}
  core_vehicles.attachedCouplers={}
  for id,v in pairs(objects) do
    function v:setClusterPosRelRot() error('unexpected translation') end
    function v:applyClusterVelocityScaleAdd() end
    function v:resetBrokenFlexMesh() end
    if links[id] then table.insert(core_vehicles.attachedCouplers,{id,links[id].trailerId}) end
  end
  function core_vehicles.generateAttachedVehiclesTree() return {} end
  core_vehicle_partmgmt={compileVehicleCollection=function()
    local result={{}}
    for _ in pairs(links) do table.insert(result,{}) end
    return result
  end}
end
