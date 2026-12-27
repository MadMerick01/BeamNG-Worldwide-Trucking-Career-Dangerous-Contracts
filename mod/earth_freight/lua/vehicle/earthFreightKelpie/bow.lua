-- earthFreightKelpie/bow: where the EF-5 Kelpie's bow doors and folding ramp are as the bow opens (docs/KELPIE.md). Pure
-- maths: no game calls. The same numbers and sums as tools/blender/kelpie_layout.py, which built the model and the frame.
-- Axes as in BeamNG: forward is minus y, left is plus x, up is plus z, in metres.
local M = {}

M.BOW, M.DECK, M.RAMP_SEC = -17.0, 1.2, 2.9
M.DOOR_OPEN = 108                 -- degrees each door swings out, about its vertical hinge
M.RAMP1_SHUT, M.RAMP1_OPEN = -88, 6        -- the first piece, about the deck's forward edge: standing up, and laid out
M.RAMP2_SHUT, M.RAMP2_OPEN = 183, 360      -- the second, from the first: folded down on it, and in line with it
M.DOORS_SHARE = 0.3               -- the first part of opening is the doors; the ramp waits until they are out of its way
M.SECONDS = 12                    -- to open all the way, or to close

local function smooth(t)
  t = math.max(0, math.min(1, t))
  return t * t * (3 - 2 * t)
end

-- Door degrees and the two ramp pieces' degrees once the bow is open (0 shut, 1 open).
function M.pose(open)
  local doors = M.DOOR_OPEN * smooth(open / M.DOORS_SHARE)
  local s = smooth((open - M.DOORS_SHARE) / (1 - M.DOORS_SHARE))
  return doors, M.RAMP1_SHUT + (M.RAMP1_OPEN - M.RAMP1_SHUT) * s, M.RAMP2_SHUT + (M.RAMP2_OPEN - M.RAMP2_SHUT) * s
end

-- The props' values: how far each part has turned from where the model has it, shut.
function M.props(open)
  local doors, a1, a2 = M.pose(open)
  return { efk_door = doors, efk_ramp1 = a1 - M.RAMP1_SHUT, efk_ramp2 = a2 - M.RAMP2_SHUT }
end

local function turnX(p, c, degrees)
  local a = math.rad(degrees)
  local cs, sn = math.cos(a), math.sin(a)
  local y, z = p.y - c.y, p.z - c.z
  return { x = p.x, y = c.y + y * cs - z * sn, z = c.z + y * sn + z * cs }
end

M.HINGE = { x = 0, y = M.BOW, z = M.DECK }
-- The hinge between the pieces, shut.
M.HINGE2 = turnX({ x = 0, y = M.BOW - M.RAMP_SEC, z = M.DECK }, M.HINGE, M.RAMP1_SHUT)

-- Where a point of ramp piece 1 or 2 is with the bow open, given where it is shut (as the frame was built).
function M.swing(piece, p, open)
  local _, a1, a2 = M.pose(open)
  if piece == 2 then p = turnX(p, M.HINGE2, a2 - M.RAMP2_SHUT) end
  return turnX(p, M.HINGE, a1 - M.RAMP1_SHUT)
end

-- Which piece a node belongs to by its name (make_kelpie_jbeam.py names them r1.. and r2..), or nil.
function M.piece(name)
  if type(name) ~= 'string' then return nil end
  local k = name:match('^r([12])')
  return k and tonumber(k) or nil
end

return M
