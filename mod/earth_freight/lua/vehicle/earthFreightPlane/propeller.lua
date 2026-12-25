-- Actuator disc with prescribed shaft power in watts. No engine dynamics.
local disk = 2*math.pi*1.35^2
return function(u, rho, power, c)
  if c.reverse and c.leftGround and c.rightGround then
    return -6000*power/500000, 0
  end
  if power == 0 then
    local area = c.feather and 0.09 or 0.75
    return -0.5*rho*area*u*math.abs(u), 0
  end
  local speed = math.max(0, u)
  local eta = 0.66 + 0.10*math.min(1, speed/44.44)
  local target = eta*power/(rho*disk)
  local v = math.min(target^(1/3), target/math.max(1e-12,speed^2))
  for i=1,6 do
    local total = speed + v
    v = v - (total^2*v - target)/(total*(speed+3*v))
  end
  return rho*disk*(speed+v)*v, v
end
