-- Shipping (Relocate): the cheap way to take your vehicle to another region. The base is booked on the
-- Relocate tab, paid, then reached with Teleport (Earth's own teleport, as its map's Go). Anywhere else is
-- reached with the BeamNG.Earth map's Teleport here and paid for after, in a pop-up; until it is paid, or the
-- player is back where they jumped from, they are stranded.
-- Pure maths; no game globals.
local location = require('earthFreight/location')
local M = {}

-- The fee is set by the licence class of the rig being moved (the truck and the trailers hitched to it, not the
-- licence the player holds): early vehicles are cheap, road trains dear (MadMerick, 19 Dec, then doubled). In the
-- order of licence.CLASSES.
M.CLASS_FEES = { 300, 500, 800, 1100, 1400, 2400, 4000, 7000, 14000, 30000 }
-- Farther costs a bit more: KM_SHARE more for each KM_STEP km, up to MAX_TIMES the class's fee.
M.KM_STEP, M.KM_SHARE, M.MAX_TIMES = 1000, 0.10, 2
-- A relocation to one of the player's bases costs this share of the fee; one to the town sponsoring
-- relocations costs nothing: the town pays.
M.BASE_SHARE = 0.5
-- A teleport that lands this close to the booked destination uses up the booking.
M.ARRIVE_METRES = 5000
-- After a teleport without a booking, getting back this close to where you jumped from frees you.
M.RETURN_METRES = 1000

-- The sponsored relocation: a town in one of the hardest regions pays for relocating there, to it or
-- anywhere within OFFER_RADIUS_METRES of it. A new town is offered every OFFER_SECONDS. (Before 19 Dec 2026
-- the player paid and a delivery there paid it back: a save from then still gets that back, offerPays.)
M.OFFER_SECONDS = 300
M.OFFER_RADIUS_METRES = 50000

-- The offer showing at a time (seconds), from a list of places, and the seconds until the next.
-- The pick is a hash of the time window, so it is the same for everyone in that window.
function M.offer(now, list)
  if type(now) ~= 'number' or not list or #list == 0 then return nil end
  local window = math.floor(now / M.OFFER_SECONDS)
  local h = (window * 2654435761) % 4294967296
  h = (h * 1103515245 + 12345) % 2147483648
  return list[h % #list + 1], M.OFFER_SECONDS - (now - window * M.OFFER_SECONDS)
end

-- Whether a delivery at a place pays back an offer's shipping.
function M.offerPays(place, offer)
  local d = offer and location.distance(place, offer)
  return d ~= nil and d <= M.OFFER_RADIUS_METRES
end

-- The fee of a class index (1 Learner ... 10 Road Train Master) before distance; Learner's when unknown.
function M.classFee(class)
  local n = #M.CLASS_FEES
  class = type(class) == 'number' and math.max(1, math.min(n, math.floor(class))) or 1
  return M.CLASS_FEES[class]
end

-- How many times the class's fee a relocation this many metres costs.
function M.distanceTimes(metres)
  return math.min(M.MAX_TIMES, 1 + math.max(0, metres or 0) / 1000 / M.KM_STEP * M.KM_SHARE)
end

-- Whole dollars to relocate a rig of a class index from a point to a destination. kind: 'base' (half price),
-- 'sponsored' (free) or nil.
function M.fee(from, destination, class, kind)
  local d = location.distance(from, destination)
  if not d then return nil end
  if kind == 'sponsored' then return 0 end
  local fee = M.classFee(class) * M.distanceTimes(d)
  if kind == 'base' then fee = fee * M.BASE_SHARE end
  return math.floor(fee + 0.5)
end

function M.arrived(point, booking)
  local d = booking and location.distance(point, booking)
  return d ~= nil and d <= M.ARRIVE_METRES
end

function M.returned(point, from)
  local d = from and location.distance(point, from)
  return d ~= nil and d <= M.RETURN_METRES
end

return M
