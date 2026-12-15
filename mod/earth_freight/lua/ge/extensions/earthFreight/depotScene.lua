local layout = require('earthFreight/depotLayout')
local paintMesh = require('earthFreight/depotPaint')
local M = {}
local PAINT, FENCE, STONE = 4, 8, 9
local nextId = 0
local surfaces = {
  { id = 'concrete', colour = '0.48 0.48 0.45 1', ground = 'CONCRETE',
    texture = '/assets/materials/tileable/concrete/concrete_plain/t_concrete_plain_b.color.dds' },
  { id = 'wall', texture='/assets/materials/tileable/metal/corrugated_modern/t_metal_corrugated_01_b.color.dds', colour = '0.28 0.36 0.40 1', ground = 'CONCRETE' },
  { id = 'roof', texture='/assets/materials/tileable/metal/cladding_zinc/t_metal_cladded_zinc_b.color.dds', colour = '0.42 0.45 0.48 1', ground = 'METAL' },
  { id = 'paint', colour = '0.90 0.73 0.27 1', ground = 'CONCRETE' },
  { id = 'containerRed', colour = '0.53 0.24 0.18 1', ground = 'METAL' },
  { id = 'containerBlue', colour = '0.14 0.32 0.38 1', ground = 'METAL' },
  { id = 'access', colour = '0.31 0.33 0.34 1', ground = 'ASPHALT',
    texture = '/assets/materials/tileable/road/m_asphalt/t_asphalt_b.color.dds' },
  { id = 'fence', colour = '0.30 0.36 0.38 1', ground = 'METAL' },
  { id = 'retaining', colour = '0.72 0.73 0.74 1', ground = 'CONCRETE',
    texture = '/assets/materials/tileable/brick/stone_brick_irregular/t_stone_brick_irregular_b.color.dds' },
}

local function point(x, y, z) return { x = x, y = y, z = z } end

function M.geometry(count, toes, d, connection, shoulders, preview)
  local groups = { design=d, paintKey = (d and d.id or 'legacy') .. '_' .. tostring(count) .. '_bayids82_' .. tostring(d and d.version or 1) }
  for _,a in ipairs(d and d.access or {}) do groups.paintKey=groups.paintKey..'_'..a.index..'w'..tostring(a.width) end
  for i = 1, #surfaces do groups[i] = {} end
  local function quad(group, a, b, c, e)
    local t = groups[group]
    t[#t + 1] = { a, b, c, e }
  end
  local function transform(f, x, y, z)
    if f then return point(layout.world(f, x, y, z)) end
    return point(x, y, z)
  end
  local function box(group, x0, y0, z0, x1, y1, z1, f, skipTop)
    local a, b, c, e = transform(f, x0, y0, z0), transform(f, x1, y0, z0), transform(f, x1, y1, z0), transform(f, x0, y1, z0)
    local i, j, k, l = transform(f, x0, y0, z1), transform(f, x1, y0, z1), transform(f, x1, y1, z1), transform(f, x0, y1, z1)
    if not skipTop then quad(group, i, j, k, l) end
    quad(group, e, c, b, a)
    if skipTop then group=STONE end
    quad(group, a, b, j, i)
    quad(group, b, c, k, j)
    quad(group, c, e, l, k)
    quad(group, e, a, i, l)
  end

  local width, half = layout.dimensions(count, d)
  box(1, -width, -half, -(d and d.depth or layout.DEPTH), width, half, 0, nil, true)

  local paint,stop
  local pump = d and d.id=='pump'
  if pump then
    quad(1,point(-width,-half,0),point(width,-half,0),point(width,half,0),point(-width,half,0))
    box(2,-9,-10,0,-5,10,2.8)
    box(7,-4,-1,0,-3,1,1.8)
    box(5,-4,-1,1.8,-3,1,2.1)
    for _,y in ipairs({-10,10}) do box(2,-4,y,0,-3.7,y+0.3,5) end
    box(3,-5,-11,5,6,11,5.3)
  else
  local w = d and d.warehouse or { x = 0, y = 0, width = 2 * layout.WAREHOUSE_HALF_WIDTH,
    length = 2 * layout.WAREHOUSE_HALF_LENGTH, height = layout.ROOF_HEIGHT, heading = 0 }
  local function deck(group, left, bottom, right, top)
    quad(group, point(left, bottom, 0), point(right, bottom, 0), point(right, top, 0), point(left, top, 0))
  end
  local modern=d and d.capacity
  local single=modern and w.width<24
  local left, right = w.x - w.width / 2 - 2, w.x + w.width / 2 + 2
  local bottom, top = w.y - w.length / 2 - 8, w.y + w.length / 2 + 8
  -- Adjacent regions share their edges exactly. There is no material overlay in collision.
  for _, x in ipairs({{-width, left}, {left, right}, {right, width}}) do
    for _, y in ipairs({{-half, bottom}, {bottom, top}, {top, half}}) do
      -- Split at apron edges so a tyre always meets exactly one deck.
      local apron=d and d.apron
      local function split(lo,hi,a,b)
        local parts={lo}
        if a>lo and a<hi then table.insert(parts,a) end
        if b>lo and b<hi then table.insert(parts,b) end
        table.insert(parts,hi)
        return parts
      end
      local xs=apron and split(x[1],x[2],apron[1],apron[3]) or x
      local ys=apron and split(y[1],y[2],apron[2],apron[4]) or y
      for i=2,#xs do for j=2,#ys do
        local concrete=x[1]==left and y[1]==bottom or apron and xs[i-1]>=apron[1] and xs[i]<=apron[3]
          and ys[j-1]>=apron[2] and ys[j]<=apron[4]
        deck(concrete and 1 or 7,xs[i-1],ys[j-1],xs[i],ys[j])
      end end
    end
  end
  local wf = layout.frame(w.x, w.y, 0, w.heading)
  local wx, wy, roof = w.width / 2, w.length / 2, w.height
  local wall = 0.35
  box(2, -wx - wall, -wy, 0, -wx, wy, roof, wf)
  box(2, wx, -wy, 0, wx + wall, wy, roof, wf)
  for _, y in ipairs({ -wy, wy - wall }) do
    if single then
      local door=layout.DOOR_WIDTH/2
      box(2,-wx,y,0,-door,y+wall,roof,wf)
      box(2,door,y,0,wx,y+wall,roof,wf)
      box(2,-door,y,layout.DOOR_HEIGHT,door,y+wall,roof,wf)
    else
      local a, b = wx / 2 - layout.DOOR_WIDTH / 2, wx / 2 + layout.DOOR_WIDTH / 2
      box(2, -wx, y, 0, -b, y + wall, roof, wf)
      box(2, -a, y, 0, a, y + wall, roof, wf)
      box(2, b, y, 0, wx, y + wall, roof, wf)
      box(2, -b, y, layout.DOOR_HEIGHT, -a, y + wall, roof, wf)
      box(2, a, y, layout.DOOR_HEIGHT, b, y + wall, roof, wf)
    end
  end
  box(3, -wx - 0.6, -wy - 0.6, roof, wx + 0.6, wy + 0.6, roof + 0.3, wf)

  if modern then
    -- Portal steel and cantilevered rain hoods above the 6.5 m clear opening.
    for _,side in ipairs({-1,1}) do
      local x=side*(wx-0.12)
      box(1,x-0.2,-wy,0,x+0.2,wy,0.65,wf)
      local y=side*(wy+1.6)
      box(3,-wx-0.4,y-1.7,6.85,wx+0.4,y+1.7,7.05,wf)
      box(6,-wx-0.5,y+side*1.6-0.1,6.7,wx+0.5,y+side*1.6+0.1,7.14,wf)
      for i=0,6 do
        local v=wy*(i/3-1)
        box(8,x-0.17,v-0.14,0,x+0.17,v+0.14,roof,wf)
        if side==1 then box(8,-wx,v-0.12,roof-0.38,wx,v+0.12,roof,wf) end
      end
      for _,centre in ipairs(single and {0} or {-wx/2,wx/2}) do
        for _,edge in ipairs({-5.08,5.08}) do
          local u=centre+edge
          box(6,u-0.08,side*wy-0.13,0,u+0.08,side*wy+0.13,6.65,wf)
          box(5,u-0.09,side*wy-0.14,0,u+0.09,side*wy+0.14,1.15,wf)
        end
      end
    end
  end

  paint = function(x0, y0, x1, y1, f)
    local z = 0.012
    quad(4, transform(f, x0, y0, z), transform(f, x1, y0, z), transform(f, x1, y1, z), transform(f, x0, y1, z))
  end
  local function outline(x, y, h, f, pullThrough)
    paint(-x, -y, -x + h, y, f)
    paint(x - h, -y, x, y, f)
    if not pullThrough then paint(-x, -y, x, -y + h, f) end
  end
  local function arrow(f,y)
    paint(-0.16,y-2,0.16,y,f)
    quad(PAINT,transform(f,-1,y,0.012),transform(f,1,y,0.012),
      transform(f,0.08,y+2,0.012),transform(f,-0.08,y+2,0.012))
  end
  local glyphs = {
    ['0']='abcdef', ['1']='bc', ['2']='abdeg', ['3']='abcdg', ['4']='bcfg',
    ['5']='acdfg', ['6']='acdefg', ['7']='abc', ['8']='abcdefg', ['9']='abcdfg',
    E='adefg', W='efbc', N='efbc', S='acdfg', ['-']='g',
  }
  local segments = {
    a={0, 1.1, 0.52, 1.24}, b={0.42, 0.6, 0.56, 1.24}, c={0.42, 0, 0.56, 0.65},
    d={0, 0, 0.52, 0.14}, e={0, 0, 0.14, 0.65}, f={0, 0.6, 0.14, 1.24}, g={0, 0.55, 0.52, 0.69},
  }
  for _, bay in ipairs(layout.parking(count, d)) do
    local bayFrame = layout.frame(bay.x, bay.y, 0, bay.heading)
    if d and d.oneWayAisle then arrow(bayFrame,-10) end
    local label = bay.id
    local mouthX, mouthY = layout.world(bayFrame, 0, bay.length / 2 - 1)
    local labelFrame = layout.frame(mouthX, mouthY, 0, (bay.heading + 180) % 360)
    local mouth = 0
    for i = 1, #label do
      local x = (i - 1) * 0.72 - #label * 0.36
      for segment in (glyphs[label:sub(i, i)] or ''):gmatch('.') do
        local box = segments[segment]
        paint(x + box[1], mouth + box[2], x + box[3], mouth + box[4], labelFrame)
      end
      local letter = label:sub(i, i)
      if letter == 'W' or letter == 'N' then
        -- A distinct centre stroke for W, and a diagonal stroke for N.
        if letter == 'W' then
          paint(x + 0.22, mouth, x + 0.34, mouth + 0.85, labelFrame)
          paint(x, mouth, x + 0.56, mouth + 0.14, labelFrame)
        else
          local h = 0.12
          quad(PAINT, transform(labelFrame, x + 0.04, mouth + 1.03, 0.012),
            transform(labelFrame, x + 0.42, mouth + 0.10, 0.012),
            transform(labelFrame, x + 0.42 + h, mouth + 0.10, 0.012),
            transform(labelFrame, x + 0.04 + h, mouth + 1.03, 0.012))
        end
      end
    end
    outline(bay.width / 2, bay.length / 2, 0.14, layout.frame(bay.x, bay.y, 0, bay.heading), d and (d.pullThrough or d.id == 'truckstop'))
  end
  if not single then paint(-0.08, -wy, 0.08, wy, wf) end
  local function stencil(text,f,y)
    for i=1,#text do
      local u=(i-1)*0.85-#text*0.425
      for segment in glyphs[text:sub(i,i)]:gmatch('.') do
        local b=segments[segment]
        paint(u+b[1],y+b[2],u+b[3],y+b[4],f)
      end
    end
  end
  if modern then
    -- Scuffs are a single render-only layer under the stencils. Keep them
    -- off the collision mesh and out of the moving placement ghost.
    groups.wear={}
    local function tracks(f,start,finish)
      for _,u in ipairs({-1,1}) do
        for j=0,5 do
          local y=start+(finish-start)*j/6
          local v=y+(finish-start)*0.15
          local x=u+0.025*j
          table.insert(groups.wear,{transform(f,x-0.14,y,0.006),transform(f,x+0.14,y,0.006),
            transform(f,x+0.16,v,0.006),transform(f,x-0.12,v,0.006)})
        end
      end
    end
    if d.capacity>5 then
      if d.oneWayAisle then
        -- Keep the through lane alongside the coupling strip, with open
        -- turning courts between its ends and the centred gates.
        local lane=d.circulation[1]
        local x=(lane[1]+lane[3])/2
        for y=lane[2],lane[4]-4,9 do paint(x-0.09,y,x+0.09,y+4) end
        for i=d.oneWayAisle,#d.circulation do
          local r=d.circulation[i]
          local f=layout.frame((r[1]+r[3])/2,0,0,0)
          for y=r[2]+10,r[4]-4,30 do arrow(f,y) end
        end
      else
        for y=-half+18,half-20,9 do paint(-0.09,y,0.09,y+4) end
      end
      for x=-width+16,width-16,9 do
        local y=d.circulation[2][2]+10
        if math.abs(x)>9 then paint(x,y-0.09,x+4,y+0.09) end
      end
    end
    for _,centre in ipairs(single and {0} or {-wx/2,wx/2}) do
      tracks(layout.frame(w.x+centre,w.y,0,0),-wy-7,wy+7)
      for _,x in ipairs({centre-3,centre+3}) do paint(x,-wy-5,x+0.12,wy+5,wf) end
    end
    local number=0
    for _,dock in ipairs(d.docks) do
      local df=layout.frame(dock.x,dock.y,0,dock.heading)
      for i=0,4 do
        number=number+1
        local u=-13.8+6.42*i
        local x,y=layout.world(df,u,15)
        tracks(layout.frame(x,y,0,dock.heading),2,15)
        stencil(string.format('%02d',number),layout.frame(x,y,0,dock.heading),0)
        for _,v in ipairs({u-1.95,u+1.95}) do paint(v,14,v+0.14,31,df) end
      end
    end
    local s=d.fuelSocket
    local sf=layout.frame(s.x,s.y,0,s.heading)
    local _,extent=require('earthFreight/depotStation').parts(s)
    outline(1.4,extent,0.12,sf,true)
    for y=-extent,extent-1,1.3 do
      quad(PAINT,transform(sf,-1.4,y,0.012),transform(sf,1.4,y+0.7,0.012),
        transform(sf,1.4,y+0.91,0.012),transform(sf,-1.4,y+0.21,0.012))
    end
    glyphs.O,glyphs.P='abcdef','abefg'
    segments.h,segments.i={-0.1,1.1,0.66,1.24},{0.21,0,0.35,1.15}
    glyphs.T='hi'
    stop=stencil
  end

  if d then
    local function structure(o, colour)
      local f = layout.frame(o.x, o.y, 0, o.heading)
      box(colour, -o.width / 2, -o.length / 2, 0, o.width / 2, o.length / 2, o.height, f)
    end
    if preview and modern then
      for _,o in ipairs(d.objects) do
        if o.collision then
          local x,y=layout.world(layout.frame(o.x,o.y,0,o.heading),o.cx,o.cy)
          structure({x=x,y=y,heading=o.heading,width=o.width,length=o.length,height=o.previewHeight},2)
        end
      end
    end
    if d.office then structure(d.office, 2) end
    for i, o in ipairs(d.containers or {}) do structure(o, 5 + i % 2) end
    for _, yard in ipairs({ d.assembly, d.handling }) do
      outline(yard.width / 2, yard.length / 2, 0.18, layout.frame(yard.x, yard.y, 0, yard.heading))
    end
  end

  end
  if d and d.access then groups.driveStart={[1]=#groups[1]+1,[7]=#groups[7]+1,[STONE]=#groups[STONE]+1} end
  for side, ramp in ipairs(layout.ramps(count, d)) do
    local rf = layout.rampFrame(ramp)
    local steps=ramp.profile and #ramp.profile-1 or 12
    local function rampPoint(x, step)
      local t = step / steps
      local across = not d and side == 1 and -x or x
      local u,v=layout.path(ramp,x,t)
      return transform(rf, u, v, toes and layout.rampZ(toes[side], across, t, ramp.width,ramp.profile) or 0)
    end
    local function verge(sign,j)
      local row=shoulders and shoulders[side][sign]
      local z=row and row[j+1] or rampPoint(sign*ramp.width/2,steps).z
      local u,v=layout.path(ramp,sign*(ramp.width/2+layout.SHOULDER),j/steps)
      return transform(rf,u,v,z)
    end
    for j = 0, steps-1 do
      for i = 0, layout.RAMP_LANES - 1 do
        local x0 = -ramp.width / 2 + ramp.width * i / layout.RAMP_LANES
        local x1 = x0 + ramp.width / layout.RAMP_LANES
        local a, b, c, e = rampPoint(x0, j), rampPoint(x1, j), rampPoint(x1, j + 1), rampPoint(x0, j + 1)
        quad(ramp.shift and 7 or 1, a, b, c, e)
        if ramp.shift and i==0 then
          for _,sign in ipairs({-1,1}) do
            local p,q=verge(sign,j),verge(sign,j+1)
            if sign>0 then p,q=q,p end
            quad(STONE,p,q,point(q.x,q.y,-d.depth),point(p.x,p.y,-d.depth))
          end
        end
        if i==0 then quad(1,verge(-1,j),a,e,verge(-1,j+1)) end
        if i==layout.RAMP_LANES-1 then quad(1,b,verge(1,j),verge(1,j+1),c) end
      end
    end
    if d and not pump then
      if stop then
        paint(1,-4,ramp.width/2-2,-3.6,rf)
        local x,y=layout.world(rf,ramp.width/4,-6)
        stop('STOP',layout.frame(x,y,0,ramp.heading),0)
        for _,side in ipairs({-1,1}) do
          local u=side*(ramp.width/2+1.4)
          box(FENCE,u-0.32,-4,0,u+0.32,-0.3,0.22,rf)
          box(8,u-0.18,-1.2,0,u+0.18,-0.82,3.1,rf)
          box(5,u-0.2,-1.22,2.6,u+0.2,-0.8,2.85,rf)
        end
      end
      paint(-0.12, -19, 0.12, -6, rf)
      quad(PAINT, transform(rf, 0, -7, 0.012), transform(rf, 0.9, -8, 0.012),
        transform(rf, 0, -5, 0.012), transform(rf, -0.9, -8, 0.012))
    end
  end
  for _, line in ipairs(pump and {} or layout.fence(count, d)) do
    local f = layout.frame(line.x, line.y, 0, line.heading)
    -- Thin steel security panels stay exactly at the slab edge, with a wider gap than the ramp.
    if d and d.capacity and not preview then
      box(1,-0.15,0,0,0.15,line.length,0.36,f)
      box(FENCE,-0.07,0,0.46,0.07,line.length,0.56,f)
      -- Continuous sill and rails, with steel uprights batched in the yard mesh.
      local n=math.ceil(line.length/0.55)
      for j=0,n do
        local u=j*line.length/n
        local t=j%6==0 and 0.075 or 0.032
        if j%6==0 then
          box(FENCE,-t,u-t,0.36,t,u+t,2.16,f)
        else
          local a,b,c,e=transform(f,0,u-t,0.36),transform(f,0,u+t,0.36),transform(f,0,u+t,2.16),transform(f,0,u-t,2.16)
          quad(FENCE,a,b,c,e)
          quad(FENCE,e,c,b,a)
        end
      end
    else
      box(FENCE, -0.055, 0, 0.04, 0.055, line.length, 2.15, f)
    end
    box(FENCE, -0.09, 0, 2.15, 0.09, line.length, 2.23, f)
  end
  if connection then
    for i = 2, #connection.sections do
      local a, b = connection.sections[i - 1], connection.sections[i]
      local lanes = #a
      for lane = 1, lanes - 1 do
        quad(7, a[lane], a[lane + 1], b[lane + 1], b[lane])
      end
      quad(STONE, a[1], b[1], point(b[1].x, b[1].y, b[1].z - layout.DEPTH), point(a[1].x, a[1].y, a[1].z - layout.DEPTH))
      local u, v = a[lanes], b[lanes]
      quad(STONE, v, u, point(u.x, u.y, u.z - layout.DEPTH), point(v.x, v.y, v.z - layout.DEPTH))
    end
  end
  return groups
end

function M.ghost(f, groups, reuse)
  local result = reuse or {}
  for i, quads in ipairs(groups) do
    result[i] = result[i] or {}
    for j, q in ipairs(quads) do
      local existing = result[i][j]
      if not existing then existing = {}; result[i][j] = existing end
      for k, v in ipairs(q) do
        local x, y, z = layout.world(f, v.x, v.y, v.z)
        if existing[k] then existing[k]:set(x, y, z) else existing[k] = vec3(x, y, z) end
      end
    end
  end
  return result
end

function M.draw(ghost, state, frame, obstruction)
  if not debugDrawer or not debugDrawer.drawTriSolid then return end
  local r, g, b = 250, 186, 68
  if state == 'pending' then r, g, b = 78, 165, 255 elseif state == 'valid' then r, g, b = 72, 214, 144 elseif state == 'invalid' then r, g, b = 244, 82, 73 end
  if frame and obstruction and debugDrawer.drawText then
    local x, y = obstruction.x, obstruction.y
    if not x and obstruction.bounds then
      local b = obstruction.bounds
      x, y = (b[1] + b[3]) / 2, (b[2] + b[4]) / 2
    end
    if x then
      local wx, wy, wz = layout.world(frame, x, y)
      debugDrawer:drawText(vec3(wx, wy, (obstruction.surface or wz) + 1.5), obstruction.category, ColorF(1, 0.36, 0.2, 1))
    end
  end
  local tint, stripe = color(r, g, b, 48), color(r, g, b, 170)
  for i, quads in ipairs(ghost) do
    local shade = i == 4 and stripe or tint
    for _, q in ipairs(quads) do
      debugDrawer:drawTriSolid(q[1], q[2], q[3], shade)
      debugDrawer:drawTriSolid(q[1], q[3], q[4], shade)
      debugDrawer:drawTriSolid(q[1], q[3], q[2], shade)
      debugDrawer:drawTriSolid(q[1], q[4], q[3], shade)
    end
  end
end

local function material(surface,d)
  if surface==surfaces[STONE] and not (FS and FS.fileExists and FS:fileExists(surface.texture)) then
    surface=surfaces[1]
  end
  local texture=d and d.materials and d.materials[surface.id]
  local name = 'earthFreightDepot_' .. surface.id .. (texture and '_'..d.id or '')
  texture=texture or surface.texture
  if not scenetree.findObject(name) then
    local mat = createObject('Material')
    mat.canSave = false
    mat:setField('mapTo', 0, name)
    mat:setField('diffuseColor', 0, surface.colour)
    if texture and FS and FS:fileExists(texture) then mat:setField('diffuseMap', 0, texture) end
    mat:setField('groundType', 0, surface.ground)
    assert(mat:registerObject(name) ~= false, 'could not register depot material')
  end
  return name
end

-- Render-only silhouette, independent of the active Earth collision block.
function M.distant(f,data,d)
  if not d or not d.warehouse or not writeFile then return end
  local w=d.warehouse
  local quads={}
  local function block(cx,cy,x,y,h)
    local a,b,c,e=point(cx-x,cy-y,h),point(cx+x,cy-y,h),point(cx+x,cy+y,h),point(cx-x,cy+y,h)
    table.insert(quads,{a,b,c,e})
    for _,pair in ipairs({{a,b},{b,c},{c,e},{e,a}}) do
      local u,v=pair[1],pair[2]
      table.insert(quads,{point(u.x,u.y,-1),point(v.x,v.y,-1),v,u})
    end
  end
  block(0,0,d.width/2,d.length/2,0)
  block(w.x,w.y,w.width/2,w.length/2,w.height)
  for _,o in ipairs(d.docks or {}) do
    block(o.x,o.y,o.heading==0 and 20 or 9,o.heading==0 and 9 or 20,12)
  end
  if d.office then local o=d.office; block(o.x,o.y,o.width/2,o.length/2,o.height) end
  nextId=nextId+1
  return paintMesh.place(f,quads,'far4_'..d.id..'_'..data.version,'earthFreightFar_'..nextId,
    function() material(surfaces[2]) end,'earthFreightDepot_wall')
end

-- Only the ramp deck, verges and skirts are replaceable. Yard asphalt
-- shares their material, so split by the recorded start of each range.
local function splitDrive(groups)
  if not groups.driveStart then return groups end
  local yard,drive={design=groups.design,paintKey=groups.paintKey,wear=groups.wear},{design=groups.design,driveOnly=true}
  for i,quads in ipairs(groups) do
    yard[i],drive[i]={},{}
    local start=groups.driveStart[i]
    for j,q in ipairs(quads) do
      local target=start and j>=start and drive[i] or yard[i]
      target[#target+1]=q
    end
  end
  return yard,drive
end

function M.spawn(f, groups)
  local yard,drive=splitDrive(groups)
  groups=yard
  local mesh, result
  local ok, err = pcall(function()
    local parts = {}
    for i, quads in ipairs(groups) do
      if i ~= PAINT and #quads > 0 then
        local part = { verts = {}, normals = {}, uvs = {}, faces = {}, material = material(surfaces[i],groups.design) }
        for _, q in ipairs(quads) do
          local first = #part.verts
          for _, v in ipairs(q) do
            local x, y, z = layout.world(f, v.x, v.y, v.z)
            part.verts[#part.verts + 1] = point(x - f.x, y - f.y, z - f.z)
            local u,w=v.x+v.z,v.y+v.z
            if i==STONE then
              -- Project in metres along the wall and vertically, independent of slab depth.
              u,w=math.abs(q[2].x-q[1].x)>math.abs(q[2].y-q[1].y) and v.x or v.y,-v.z
            end
            part.uvs[#part.uvs + 1] = { u = u / 4, v = w / 4 }
          end
          -- BeamNG's ProceduralMesh uses clockwise triangles and one-sided static collision.
          for _, face in ipairs({ { 0, 2, 1 }, { 0, 3, 2 } }) do
            local a, b, c = part.verts[first + 1], part.verts[first + face[3] + 1], part.verts[first + face[2] + 1]
            local u, v = vec3(b.x - a.x, b.y - a.y, b.z - a.z), vec3(c.x - a.x, c.y - a.y, c.z - a.z)
            local n = u:cross(v):normalized()
            local ni = #part.normals
            part.normals[ni + 1] = point(n.x, n.y, n.z)
            for _, j in ipairs(face) do part.faces[#part.faces + 1] = { v = first + j, u = first + j, n = ni } end
          end
        end
        parts[#parts + 1] = part
      end
    end
    mesh = createObject('ProceduralMesh')
    mesh.canSave = false
    nextId = nextId + 1
    local paint = not groups.driveOnly and paintMesh.place(f, groups[PAINT], groups.paintKey, 'earthFreightDepotMarkings_' .. nextId,
      function() material(surfaces[PAINT]) end)
    local visual = paint or { decals = groups[PAINT] }
    result = { name = "earthFreightDepotSolid_"..nextId, solid = mesh, paint = paint, visual = visual }
    if groups.wear then
      local wear={id='rubber',colour='0.17 0.17 0.16 1',ground='ASPHALT'}
      result.wear=paintMesh.place(f,groups.wear,'wear_'..groups.paintKey,'earthFreightTracks_'..nextId,
        function() material(wear) end,'earthFreightDepot_rubber')
    end
    assert(mesh:registerObject('earthFreightDepotSolid_' .. nextId) ~= false, 'could not register depot mesh')
    scenetree.MissionGroup:add(mesh.obj)
    assert(mesh:createMesh({ parts })~=false,"Depot mesh construction failed")
    mesh:setPosition(vec3(f.x, f.y, f.z))
    if groups.driveOnly then
      result.groups=groups
      return
    end
    result.yard=groups
    if drive then result.drive=assert(M.spawn(f,drive)) end
    require('earthFreight/depotObjects').load(result,f,groups.design)
    be:reloadCollision()
  end)
  if ok then return result end
  if mesh then M.remove(result or { solid = mesh }) end
  return nil, tostring(err)
end

function M.drawMarkings(mesh, frame)
  if not mesh or mesh.paint or not (mesh.visual and debugDrawer and debugDrawer.drawTriSolid) then return end
  local visual = mesh.visual
  if visual.frame ~= frame then
    visual.ghost = M.ghost(frame, { visual.decals }, visual.ghost)
    visual.frame = frame
  end
  local shade = color(230, 188, 65, 255)
  for _, q in ipairs(visual.ghost[1]) do
    debugDrawer:drawTriSolid(q[1], q[2], q[3], shade)
    debugDrawer:drawTriSolid(q[1], q[3], q[4], shade)
    debugDrawer:drawTriSolid(q[1], q[3], q[2], shade)
    debugDrawer:drawTriSolid(q[1], q[4], q[3], shade)
  end
end

function M.exists(mesh)
  if not mesh or not mesh.solid then return false end
  if mesh.drive and not M.exists(mesh.drive) then return false end
  if not scenetree or not scenetree.findObjectById then return true end
  local ok, id = pcall(function() return mesh.solid:getId() end)
  if not ok or type(id)~='number' then return false end
  local obj=scenetree.findObjectById(id)
  return obj~=nil and (not mesh.name or obj:getName()==mesh.name)
end

-- Test the actual triangles kept for rollback, including tapered verges.
-- Use the same diagonal as createMesh. Vertical skirts have no top area.
local function triangleZ(a,b,c,x,y)
  local bx,by,cx,cy=b.x-a.x,b.y-a.y,c.x-a.x,c.y-a.y
  local det=bx*cy-by*cx
  if math.abs(det)<1e-8 then return end
  local u=((x-a.x)*cy-(y-a.y)*cx)/det
  local v=(bx*(y-a.y)-by*(x-a.x))/det
  if u>=-1e-6 and v>=-1e-6 and u+v<=1.000001 then
    return a.z+u*(b.z-a.z)+v*(c.z-a.z)
  end
end

-- Index only upward/downward faces when an overlapping site needs them.
-- A hit in open yard space above the retiring slab remains an obstruction.
function M.yardHit(mesh,x,y,z)
  if not mesh.yard then return false end
  if not mesh.faces then
    mesh.faces={}
    for i,group in ipairs(mesh.yard) do
      if i~=PAINT then
        for _,q in ipairs(group) do
          local a,b,c=q[1],q[2],q[3]
          if math.abs((b.x-a.x)*(c.y-a.y)-(b.y-a.y)*(c.x-a.x))>1e-8 then
            table.insert(mesh.faces,q)
          end
        end
      end
    end
  end
  for _,q in ipairs(mesh.faces) do
    local h=triangleZ(q[1],q[3],q[2],x,y) or triangleZ(q[1],q[4],q[3],x,y)
    if h and math.abs(z-h)<0.045 then return true end
  end
  return false
end

function M.driveHeight(drive,x,y)
  -- The deck owns the shared seam with the verge.
  for _,i in ipairs({7,1}) do
    for _,q in ipairs(drive.groups[i]) do
      local z=triangleZ(q[1],q[3],q[2],x,y) or triangleZ(q[1],q[4],q[3],x,y)
      if z then return z,i==1 and 'verge' or 'deck' end
    end
  end
end

function M.replaceDrive(mesh,f,groups)
  local _,drive=splitDrive(groups)
  local old=mesh.drive
  if not drive or not old then return nil,'No independent driveway mesh.' end
  local nextDrive,why=M.spawn(f,drive)
  if not nextDrive then return nil,why end
  -- Register before retiring the old mesh. Publish just one collision set.
  if not M.exists(nextDrive) or not pcall(function() assert(old.solid:delete()~=false) end) then
    M.remove(nextDrive)
    return nil,'Driveway registration or retirement failed.'
  end
  mesh.drive=nextDrive
  local ok,err=pcall(function() be:reloadCollision() end)
  if not ok then
    local restored=M.restoreDrive(mesh,f,old)
    if log then log('E','wwDepot','Driveway collision reload failed: '..tostring(err)) end
    return nil,restored and 'Collision reload failed. Previous surface restored.' or 'Driveway rollback failed.'
  end
  return true
end

function M.restoreDrive(mesh,f,old)
  M.remove(mesh.drive)
  mesh.drive=M.spawn(f,old.groups)
  if not mesh.drive then
    mesh.drive=old -- mark the parent incomplete for normal streaming recovery
    return false
  end
  return pcall(function() be:reloadCollision() end)
end

function M.describe(mesh)
  local objects = {}
  if mesh then
    if mesh.drive then objects=M.describe(mesh.drive) end
    for _, obj in ipairs({ mesh.solid, mesh.paint }) do
      local registered, name = pcall(function() return obj:getName() end)
      local _, id = pcall(function() return obj:getId() end)
      local _, class = pcall(function() return obj:getClassName() end)
      objects[#objects + 1] = { name = registered and name or nil, id = type(id) == 'number' and id or nil,
        class = type(class) == 'string' and class or nil }
    end
  end
  return objects
end

function M.remove(mesh)
  if mesh then
    if mesh.drive then M.remove(mesh.drive) end
    if mesh.socket then M.remove(mesh.socket) end
    require('earthFreight/depotObjects').clear(mesh)
    if mesh.wear then pcall(function() mesh.wear:delete() end) end
    if mesh.paint then pcall(function() mesh.paint:delete() end) end
    pcall(function() mesh.solid:delete() end)
    pcall(function() be:reloadCollision() end)
  end
end

return M
