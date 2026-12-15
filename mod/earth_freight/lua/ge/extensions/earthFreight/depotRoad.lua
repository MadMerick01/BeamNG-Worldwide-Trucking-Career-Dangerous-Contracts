-- Road graph links supply carriageway edges. A connector extends a ramp straight to a safe shoulder.
local layout = require('earthFreight/depotLayout')
local M = { MIN_ACCESS_RADIUS = 1.5, MIN_GAP = 4, MAX_ANGLE = 30, SHOULDER_FLARE = 4, FLARE_LENGTH = 18, JUNCTION_CLEARANCE = 20,
  SAMPLE_STEP = 3.5, MAX_GRADE = layout.ROAD_GRADE, MAX_GRADE_CHANGE = layout.GRADE_CHANGE, MAX_CROSS_GRADE = layout.MAX_CROSS_GRADE, MAX_LIP = 0.15 }

-- Earth tracks have drivability 0.2. Speed, pavement and lane count
-- do not describe whether a truck can reach this side of the road.
local function flagged(v)
  return v==true or v==1 or v=='yes' or v=='true'
end

local function restricted(link)
  local kind=link.highway or link.type
  local access=link.motor_vehicle or link.motorVehicle or link.vehicle or link.access
  return flagged(link.bridge) or flagged(link.tunnel) or flagged(link.controlledAccess)
    or flagged(link.pedestrianOnly) or flagged(link.isBridge) or flagged(link.isTunnel)
    or flagged(link.noAccess) or kind=='footway' or kind=='pedestrian' or kind=='steps'
    or kind=='cycleway' or access=='no' or access=='private'
    or link.access==false or link.vehicle==false or link.motor_vehicle==false or link.motorVehicle==false
end

local function accessible(e)
  return not e.protected and not e.oneWay and (e.drive or 1)>0
    and math.min(e.ar,e.br)>=M.MIN_ACCESS_RADIUS
end

function M.edges(frame, nodes, radius)
  local edges,degree = {},{}
  for id, n in pairs(nodes) do
    if n.pos then
      local ax, ay = layout.localPoint(frame, n.pos.x, n.pos.y)
      for other, link in pairs(n.links or {}) do
        local b = nodes[other]
        if b and b.pos and (tostring(id) < tostring(other) or not (b.links and b.links[id])) then
          degree[id]=(degree[id] or 0)+1
          degree[other]=(degree[other] or 0)+1
          local bx, by = layout.localPoint(frame, b.pos.x, b.pos.y)
          local padding = 20
          if math.min(ax, bx) <= radius + padding and math.max(ax, bx) >= -radius - padding
              and math.min(ay, by) <= radius + padding and math.max(ay, by) >= -radius - padding then
            local forward = link.inNode == nil or link.inNode == id
            local ar = tonumber(forward and link.inRadius or link.outRadius) or tonumber(n.radius) or 3.5
            local br = tonumber(forward and link.outRadius or link.inRadius) or tonumber(b.radius) or ar
            edges[#edges + 1] = { id = tostring(id) .. ':' .. tostring(other), ax = ax, ay = ay, bx = bx, by = by,
              az = n.pos.z, bz = b.pos.z, ar = ar, br = br, from=id, to=other,
              protected = restricted(link), oneWay = flagged(link.oneWay), drive = link.drivability, speed = link.speedLimit }
          end
        end
      end
    end
  end
  for _,e in ipairs(edges) do
    e.aj=degree[e.from]~=2
    e.bj=degree[e.to]~=2
  end
  return edges
end

-- Only the outer carriageway margin can meet a toe. Check both ends
-- of the flare and the full lane profile against interpolated road Z.
local function joins(r,e,z,toe)
  if not r or not toe or not z or not e.az or not e.bz then return false end
  local f=layout.rampFrame(r)
  local a,b=layout.localPoint(f,e.ax,e.ay)
  local x,y=layout.localPoint(f,e.bx,e.by)
  if math.abs(x-a)<1 or math.abs(y-b)>0.58*math.abs(x-a) then return false end
  local half=r.width/2+layout.SHOULDER
  for i=0,16 do
    local across=half*(i/8-1)
    local t=(across-a)/(x-a)
    if t<0 or t>1 then return false end
    local edge=b+t*(y-b)-(e.ar+t*(e.br-e.ar))*math.sqrt(1+((y-b)/(x-a))^2)
    if edge<r.length-math.min(1.5,r.length*0.1) then return false end
    local h=e.az+t*(e.bz-e.az)
    local u=math.max(-r.width/2,math.min(r.width/2,across))
    for _,along in ipairs({math.min(edge,r.length),r.length}) do
      if math.abs(z+layout.rampZ(toe,u,along/r.length,r.width)-h)>layout.EDGE_TOLERANCE then return false end
    end
  end
  return true
end

-- Express each road shoulder as a line in gate coordinates. Short graph links
-- can contribute together, provided the whole mouth has matching support.
local function shoulder(f,e)
  local ax,ay=layout.localPoint(f,e.ax,e.ay)
  local bx,by=layout.localPoint(f,e.bx,e.by)
  local ar,br=e.ar,e.br
  if bx<ax then ax,ay,bx,by,ar,br=bx,by,ax,ay,br,ar end
  local span=bx-ax
  if span<0.01 then return end
  local slope=(by-ay)/span
  if math.abs(slope)>0.85 or not accessible(e) then return end
  -- Offset both endpoints along the road normal, including changes of width.
  local scale=math.sqrt(1+slope*slope)
  ax,ay=ax+slope*ar/scale,ay-ar/scale
  bx,by=bx+slope*br/scale,by-br/scale
  if bx-ax<0.01 then return end
  local k=(by-ay)/(bx-ax)
  return ay-k*ax,k,ax,bx
end

local function supported(r,edges,slab,toe,fit)
  local f=layout.rampFrame(r)
  local intervals={}
  local half=r.width/2+layout.SHOULDER
  for _,e in ipairs(edges) do
    local y,k,a,b=shoulder(f,e)
    local matching=false
    if e.aj or e.bj then
      for _,p in ipairs({{e.ax,e.ay,e.aj},{e.bx,e.by,e.bj}}) do
        local x,v=layout.localPoint(f,p[1],p[2])
        local u=math.max(-half,math.min(half,x-r.shift))
        if p[3] and (x-r.shift-u)^2+(v-layout.reach(r,u))^2<M.JUNCTION_CLEARANCE^2 then return false end
      end
    end
    if y then
      local lo,hi=math.max(a,r.shift-half),math.min(b,r.shift+half)
      local function errorAt(u) return math.abs(y+k*u-layout.reach(r,u-r.shift)) end
      if a<=r.shift+half+math.max(e.ar,e.br) and b>=r.shift-half-math.max(e.ar,e.br)
          and math.max(errorAt(lo),errorAt(hi))<(fit and 2.4 or 0.6) then
        if slab and toe then
          if not e.az or not e.bz then return false end
          local ax=layout.localPoint(f,e.ax,e.ay)
          local bx=layout.localPoint(f,e.bx,e.by)
          for _,u in ipairs({lo,hi}) do
            local roadZ=e.az+(e.bz-e.az)*(u-ax)/(bx-ax)
            if math.abs(roadZ-slab-layout.rampZ(toe,u-r.shift,1,r.width))>1 then return false end
          end
        end
        for _,p in ipairs({{e.ax,e.ay,e.aj},{e.bx,e.by,e.bj}}) do
          local x=layout.localPoint(f,p[1],p[2])
          if p[3] and math.abs(x-r.shift)<half+M.JUNCTION_CLEARANCE then return false end
        end
        matching=true
        if lo<=hi then intervals[#intervals+1]={lo,hi,y=y,k=k,edge=e} end
      end
    end
    -- Keep all crossing traffic clear of the swept approach up to the tie-in.
    local ax,ay=layout.localPoint(f,e.ax,e.ay)
    local bx,by=layout.localPoint(f,e.bx,e.by)
    local pad=math.max(e.ar,e.br)
    -- The approved shoulder itself intersects the square padding at a skew.
    -- All other links must stay outside, including the longer side of the toe.
    if not matching then
      for j=0,11 do
        local x,z=layout.path(r,0,j/12)
        local u,v=layout.path(r,0,(j+1)/12)
        local top=v+(half*math.abs(r.skew)+2.5)*(j+1)/12
        if top>z and layout.segment({{math.min(x,u)-half,z,math.max(x,u)+half,top}},ax,ay,bx,by,pad) then return false end
      end
    end
  end
  table.sort(intervals,function(a,b) return a[1]<b[1] end)
  local reach=r.shift-half
  for _,span in ipairs(intervals) do
    if span[1]>reach+0.35 then return false end
    reach=math.max(reach,span[2])
  end
  if reach<r.shift+half-0.01 then return false end
  -- Match each physical lane and verge to its own supporting segment.
  -- A single tangent at the gate centre can leave gaps on a gentle bend.
  local function at(x)
    local u=r.shift+x
    for _,s in ipairs(intervals) do
      if u>=s[1]-0.35 and u<=s[2]+0.35 then
        local e=s.edge
        local ax=layout.localPoint(f,e.ax,e.ay)
        local bx=layout.localPoint(f,e.bx,e.by)
        return s.y+s.k*u,e.az and e.bz and e.az+(e.bz-e.az)*(u-ax)/(bx-ax)
      end
    end
  end
  if fit then
    local mouth={}
    for i,x in ipairs(layout.mouthOffsets(r)) do
      local y=at(x)
      if not y or y<10 or math.abs(y-r.length-r.skew*x)>2.5 then return false end
      mouth[i]=y
    end
    r.mouth=mouth
  end
  r.roadHeights={}
  for i=-half,half do
    local y,z=at(i)
    if not y or math.abs(y-layout.reach(r,i))>(r.mouth and 0.16 or 0.6) then return false end
    if math.abs(i)==half then r.roadHeights[i<0 and 0 or 10]=z end
  end
  for i=-4,4 do
    local _,z=at(i*r.width/8)
    r.roadHeights[5+i]=z
  end
  return true
end

function M.options(d,edges,refine)
  local choices,seen={},{}
  local reason="No nearby road links."
  for _,e in ipairs(edges) do
    if accessible(e) then reason="No suitable road detected facing a gate."; break end
    reason="No suitable road detected. Nearby links are protected or too narrow."
  end
  for index,r in ipairs(d.ramps) do
    local f=layout.rampFrame(r)
    for _,e in ipairs(edges) do
      local y,k,a,b=shoulder(f,e)
      if y and y>0 and a<48 and b>-48 then
        local offset=math.max(a+36,math.min(0,b-36))
        -- The bend limit permits only ~2 m of sideways travel on a
        -- 27 m driveway. The original six-metre grid misses that range.
        local shifts={0,offset,-6,6,-12,12,-24,24,-36,36}
        if refine then
          local step=math.min(1.5,y*y/400,y/5)
          shifts={-step,step,-3,3,-4.5,4.5,-9,9,-18,18,-30,30}
        end
        for _,shift in ipairs(shifts) do
          local length=y+k*shift
          local key=string.format('%d/%.1f/%.1f/%.2f',index,shift,length,k)
          if not seen[key] then
            seen[key]=true
            local spec={index=index,length=length,shift=shift,skew=k}
            local plan=layout.withAccess(d,{spec},layout.DEPTH)
            if not plan and shift==0 and not reason:find("mouth") and y<=500 then
              reason=string.format("Shoulder %.0f m away or too skewed for the approach.",length)
            elseif plan and not supported(plan.ramps[1],edges,nil,nil,true) then
              reason=string.format("No clear %d m mouth away from junctions and crossing traffic.",r.width+2*layout.SHOULDER)
            elseif plan then
              spec.mouth=plan.ramps[1].mouth
              choices[#choices+1]={spec=spec,score=length+math.abs(shift)*2+math.abs(k)*22,key=key}
            end
          end
        end
      end
    end
  end
  table.sort(choices,function(a,b)
    if a.score==b.score then return a.key<b.key end
    return a.score<b.score
  end)
  return choices,reason
end

-- No graph tie-in is necessary for an ordinary ramp. Keep the entire
-- approach off the carriageway and prefer gates facing nearby roads.
function M.standardOptions(d,edges)
  local options={}
  for index,r in ipairs(d.ramps) do
    local f=layout.rampFrame(r)
    local score=math.huge
    for _,e in ipairs(edges) do
      local x,y=layout.localPoint(f,e.ax,e.ay)
      local u,v=layout.localPoint(f,e.bx,e.by)
      local dx,dy=u-x,v-y
      local t=math.min(1,math.max(0,-(x*dx+y*dy)/math.max(0.01,dx*dx+dy*dy)))
      if y+t*dy>0 then score=math.min(score,math.abs(x+t*dx)+y+t*dy) end
    end
    options[#options+1]={index=index,score=score}
  end
  table.sort(options,function(a,b)
    if a.score==b.score then return a.index<b.index end
    return a.score<b.score
  end)
  return options
end

function M.overlaps(rects, edges, design, z, toes)
  if design and design.access then
    local why,edge=M.overlaps({rects[1]},edges)
    if why then return why,edge end
    for i,r in ipairs(design.ramps) do
      if r.standard then
        local f=layout.rampFrame(r)
        local half=r.width/2+layout.SHOULDER
        for _,e in ipairs(edges) do
          local x,y=layout.localPoint(f,e.ax,e.ay)
          local u,v=layout.localPoint(f,e.bx,e.by)
          if layout.segment({{-half,0,half,r.length}},x,y,u,v,math.max(e.ar,e.br)+0.4) then
            return 'Standard ramp would obstruct an existing road.',e
          end
        end
      elseif not supported(r,edges,z,toes and toes[i]) then return 'Road shoulder unavailable at '..r.id,{id=r.id} end
    end
    return
  end
  for _, e in ipairs(edges) do
    if layout.segment({ rects[1] }, e.ax, e.ay, e.bx, e.by, math.max(e.ar, e.br) + 0.4) then
      return 'The foundation would obstruct an existing road.', e
    end
    for i = 2, #rects do
      if layout.segment({ rects[i] }, e.ax, e.ay, e.bx, e.by, math.max(e.ar, e.br)) then
        local r=design and design.ramps[i-1]
        if not joins(r,e,z,toes and toes[i-1]) then
          return 'Unsafe driveway at '..(r and r.id or i-1)..'. Align the toe with a level road edge and keep traffic lanes clear.',e
        end
      end
    end
  end
end

local function candidate(ramp, edge)
  -- Transform the road centreline into the ramp frame. A steady crossing angle leaves room to turn.
  local f = layout.rampFrame(ramp)
  local ax, ay = layout.localPoint(f, edge.ax, edge.ay)
  local bx, by = layout.localPoint(f, edge.bx, edge.by)
  local dx, dy = bx - ax, by - ay
  local length = math.sqrt(dx*dx + dy*dy)
  if length < 1 or math.abs(dx) / length < math.cos(math.rad(M.MAX_ANGLE))
      or not accessible(edge) then return end
  local side = dx > 0 and -1 or 1
  local ex, ey = -dy / length * side, dx / length * side
  local lX, lY = ax + ex * edge.ar, ay + ey * edge.ar
  local rX, rY = bx + ex * edge.br, by + ey * edge.br
  local span = rX - lX
  if math.abs(span) < 0.1 then return end
  local function target(x)
    local u = (x - lX) / span
    return lY + u * (rY - lY), u
  end
  local half = ramp.width / 2 + M.SHOULDER_FLARE
  local left, lu = target(-half)
  local right, ru = target(half)
  local shortest, longest = math.min(left, right) - ramp.length, math.max(left, right) - ramp.length
  if shortest < M.MIN_GAP or longest > layout.MAX_CONNECTION or math.min(lu, ru) < 0 or math.max(lu, ru) > 1 then return end
  if edge.aj and math.min(lu, ru) * length < M.JUNCTION_CLEARANCE
      or edge.bj and (1 - math.max(lu, ru)) * length < M.JUNCTION_CLEARANCE then return end
  return { ramp = ramp, frame = f, target = target, edge = edge, longest = longest,
    score = (shortest + longest) / 2 + math.abs(dy) / length * 22 }
end

local function sectionFits(candidate, edges, buildings)
  local ramp, f = candidate.ramp, candidate.frame
  local half = ramp.width / 2 + M.SHOULDER_FLARE
  local area = { { -half, ramp.length, half, ramp.length + candidate.longest } }
  for _, edge in ipairs(edges) do
    if edge ~= candidate.edge then
      local ax, ay = layout.localPoint(f, edge.ax, edge.ay)
      local bx, by = layout.localPoint(f, edge.bx, edge.by)
      if layout.segment(area, ax, ay, bx, by, math.max(edge.ar, edge.br)) then return false end
    end
  end
  for _, outline in ipairs(buildings) do
    local localRing = {}
    for i, p in ipairs(outline) do
      local x, y = layout.localPoint(f, p.x, p.y)
      localRing[i] = { x = x, y = y }
    end
    if layout.overlaps(area, localRing) then return false end
  end
  return true
end

local function fit(c, slab, toe, sample)
  local road, ramp = c.edge, c.ramp
  local sections, lastGrade = {}, {}
  local count = math.ceil(c.longest / M.SAMPLE_STEP)
  local function fail(why) return nil, why end
  for j = 0, count do
    local row = {}
    for lane = 0, layout.RAMP_LANES do
      local t = j / count
      local flare = M.SHOULDER_FLARE * math.max(0, 1 - c.longest * (1 - t) / M.FLARE_LENGTH)
      if j == 0 then flare = 0 end
      local width = ramp.width + 2 * flare
      local across = (lane / layout.RAMP_LANES - 0.5) * width
      local endpoint, fraction = c.target(across)
      local y = ramp.length + (endpoint - ramp.length) * t
      local x, py = layout.world(c.frame, across, y)
      local ground, top = sample(x, py)
      if not ground or not top then return fail('Waiting for road connection collision.') end
      local z = ground + 0.06
      if j == 0 then z = slab + toe[lane + 1]
      elseif j == count then
        local expected = road.az + (road.bz - road.az) * fraction
        if math.abs(expected - top) > 1.0 then return fail('Road shoulder elevation disagrees with the road graph.') end
        z = top - 0.02
      end
      if j < count and top > ground + layout.OBSTRUCTION then return fail('A physical obstruction blocks the road connection.') end
      if lane > 0 and math.abs(z - slab - row[lane].z) > M.MAX_CROSS_GRADE * width / layout.RAMP_LANES then
        return fail('Road connection cross slope is too steep.')
      end
      if j > 0 then
        local v = sections[j][lane + 1]
        local step = math.sqrt((x - v.x)^2 + (py - v.y)^2)
        if step < 0.1 then return fail('The road connection has an abrupt transition.') end
        local grade = (z - slab - v.z) / step
        if math.abs(grade) > M.MAX_GRADE then return fail('The road connection is too steep.') end
        if math.abs(grade - (lastGrade[lane] or 0)) > M.MAX_GRADE_CHANGE
            or j == count and math.abs(grade) > M.MAX_GRADE_CHANGE then
          return fail('The road connection has a sharp grade change.')
        end
        lastGrade[lane] = grade
      end
      row[lane + 1] = { x = x, y = py, z = z - slab }
    end
    sections[j + 1] = row
  end
  -- Check midway between lanes and rows as well as at the mesh vertices.
  for i = 2, #sections do
    local a, b = sections[i - 1], sections[i]
    for lane = 1, #a - 1 do
      local p, q = a[lane], b[lane + 1]
      local ground, top = sample((p.x + q.x) / 2, (p.y + q.y) / 2)
      if not ground or not top then return fail('Waiting for road connection collision.') end
      local z = slab + (p.z + q.z) / 2
      if top > z + M.MAX_LIP or z - ground > layout.DEPTH - 0.15 then
        return fail('Uneven ground blocks the road connection.')
      end
    end
  end
  return { ramp = c.index, sections = sections }
end

function M.contains(connection, x, y, margin)
  local sections = connection.sections
  for i = 2, #sections do
    local a, b = sections[i - 1], sections[i]
    local x0, y0, x1, y1 = math.huge, math.huge, -math.huge, -math.huge
    for _, p in ipairs({ a[1], a[#a], b[1], b[#b] }) do
      x0, y0, x1, y1 = math.min(x0, p.x), math.min(y0, p.y), math.max(x1, p.x), math.max(y1, p.y)
    end
    if layout.contains({ { x0, y0, x1, y1 } }, x, y, margin) then return true end
  end
  return false
end

function M.connect(ramps, edges, buildings, slab, toes, sample)
  local candidates = {}
  for index, ramp in ipairs(ramps) do
    for _, edge in ipairs(edges) do
      local c = candidate(ramp, edge)
      if c then c.index = index; candidates[#candidates + 1] = c end
    end
  end
  table.sort(candidates, function(a, b)
    if a.score ~= b.score then return a.score < b.score end
    if a.index ~= b.index then return a.index < b.index end
    return a.edge.id < b.edge.id
  end)
  local why
  for _, c in ipairs(candidates) do
    if sectionFits(c, edges, buildings) then
      local connection, failure = fit(c, slab, toes[c.index], sample)
      if connection then return connection end
      if not why then why = failure end
    elseif not why then
      why = 'A mapped building or another road blocks the connection.'
    end
  end
  return nil, why or 'No suitable road connection. Try rotating a ramp towards a nearby road.'
end

return M
