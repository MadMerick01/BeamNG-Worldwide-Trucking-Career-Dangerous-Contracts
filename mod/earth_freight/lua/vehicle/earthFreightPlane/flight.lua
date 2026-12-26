-- Offline body-axis controller. X forward, Y right, Z down, SI.
-- Use one instance per aircraft. The returned wrench is reused every call.
local propeller = require("earthFreightPlane/propeller")
local sin, cos, atan2, rad = math.sin, math.cos, math.atan2, math.rad
local abs, sqrt, min, max = math.abs, math.sqrt, math.min, math.max
local M = {}
local function clamp(x)
  return max(-1, min(x or 0, 1))
end

-- Local lift normal to section velocity. Drag always opposes motion.
local function section(a, incidence, control, stall, slope, zero, attached)
  local angle = a + incidence
  local equilibrium = 1/(1+math.exp((abs(angle)-stall)/rad(1.3)))
  local f = attached or equilibrium
  local cl = slope*(angle + zero + control)
  return f*cl + (1-f)*1.1*sin(2*a),
    f*(0.0095+0.01*cl^2) + (1-f)*(0.03+1.75*sin(a)^2), equilibrium
end

-- Damage, all optional: c.whole[i] = how much of wing strip i's lift is left (1 whole; 1 to 10 from the left root out, 11 to
-- 20 the right), c.lost[i] = a strip that has torn off, c.tail = the same for the tail (0 torn off), c.blades = the propeller's.
function M.new()
  local out, attached = {}, {}
  -- Omit dt for independent steady samples. With dt, integrate separation.
  return function(load, air, c, dt)
    local u,v,w = air.u, air.v or 0, air.w or 0
    local p,q,r = air.p or 0, air.q or 0, air.r or 0
    local rho = air.rho or 1.225
    assert(rho > 0 and (not dt or dt > 0))
    local power = max(0, min(c.power or 0, 500000))
    local thrust, wash = propeller(u, rho, power, c)
    local blades = c.blades or 1
    thrust, wash = thrust*blades, wash*blades
    local speed = sqrt(u*u+v*v+w*w)
    local k = 0.5*rho
    local fx = thrust - k*0.95*speed*u
    local fy = -k*v*(2.5*speed+9*abs(v))
    local fz = -k*0.95*speed*w
    local roll = -0.6*power/209.44 - k*16*v*u
    local pitch = (load.height-1.605)*thrust + k*13*w*u
    local yaw = -k*22*v*u - 0.35*1.35*max(thrust,0)*atan2(w,u)
    local flap = max(0,clamp(c.flap))
    local ground = 1
    if air.agl then
      local h = 16*max(0,air.agl)/14.6
      ground = h*h/(1+h*h)
    end
    local mean = 0
    for i=1,20 do
      local side = i <= 10 and -1 or 1
      local j = (i-1)%10 + 1
      local y = side*(j-0.5)*0.73
      local x = load.aft + 0.06
      local z = load.height - (2.856 + abs(y)*0.018)
      local a = u + q*z - r*y + (j <= 2 and 1.1*wash or 0)
      local b = w + p*y - q*x + side*0.018*v
      local s = sqrt(a*a+b*b)
      local f = j >= 2 and j <= 6 and flap or 0
      local ail = j >= 7 and -side*clamp(c.aileron)*20 or 0
      local control = rad(24.8*(0.90*f-0.25*f*f) + 0.48*ail)
      local stall = rad(17.5-2.5*f-0.3*max(0,ail))
      local angle = atan2(b,a)
      local incidence = rad(1.5-(j-0.5)*0.25)
      local cl,cd,target = section(angle,incidence,control,stall,5.18,rad(3),dt and attached[i])
      if dt then
        local old = attached[i] or target
        attached[i] = target+(old-target)*math.exp(-dt*s/(1.9*(target < old and 3.5 or 7)))
      end
      local whole = c.whole and c.whole[i] or 1
      cl,cd = cl*whole, cd+0.08*(1-whole)
      if c.lost and c.lost[i] then cl,cd,f = 0,0,0 end
      mean = mean + cl/20
      cd = cd + 0.06*f*f + ground*cl^2/(math.pi*7.7*0.8)
      local scale = k*s*0.73*1.9
      local dx = scale*(cl*b-cd*a)
      local dz = scale*(-cl*a-cd*b)
      if c.loads then
        -- Four spar stations per half. Accumulate impulse over body substeps.
        local station = j <= 4 and 1 or j <= 6 and 2 or j <= 8 and 3 or 4
        local index = station + (side == 1 and 4 or 0)
        c.loads[index] = c.loads[index] - dz*dt
      end
      fx,fz = fx+dx,fz+dz
      roll = roll+y*dz
      -- As each strip separates, move its lift aft by up to 10% chord.
      -- A stalled wing can drop independently, without a scripted spin.
      local aftShift = c.simulation and 0.19*(1-(attached[i] or target)) or 0
      pitch = pitch+z*dx-(x-aftShift)*dz
      yaw = yaw-y*dx
    end

    -- Tail and combined fins, including rotational velocity at each centre.
    local x,z = load.aft-6.54, load.height-2.49
    local a,b = u+q*z+0.8*wash, w-q*x
    local downwash = 1.7*mean/(math.pi*7.7)*(0.4+0.6*ground)
    local elevator = clamp(c.elevator)
    local cl,cd = section(atan2(b,a),-rad(1.5)-downwash,
      -rad(elevator*(elevator>0 and 25 or 20)*0.62),rad(17),3.9,0)
    local scale = k*4.15*sqrt(a*a+b*b)
    local tail = c.tail or 1
    cl = cl*tail
    cd = tail > 0 and cd+0.11*cl^2+0.08*(1-tail) or 0
    local dx,dz = scale*(cl*b-cd*a),scale*(-cl*a-cd*b)
    fx,fz,pitch = fx+dx,fz+dz,pitch+z*dx-x*dz

    x,z = load.aft-6.64,load.height-2.9
    a,b = u+1.05*wash, v+r*x-p*z
    cl,cd = section(atan2(b,a),0,rad(15*clamp(c.rudder)),rad(20),3.2,0)
    scale = k*2.7*sqrt(a*a+b*b)
    cl = cl*tail
    cd = tail > 0 and cd+0.19*cl^2+0.08*(1-tail) or 0
    local dy = scale*(-cl*a-cd*b)
    dx = scale*(cl*b-cd*a)
    out.x,out.y,out.z = fx+dx,fy+dy,fz
    out.roll,out.pitch,out.yaw = roll-z*dy,pitch+z*dx,yaw+x*dy
    out.thrust,out.cl = thrust,mean
    return out
  end
end
return M
