local T = dofile((arg[0]:match('^(.*)[/\\]') or '.') .. '/testlib.lua')
local F = require('fixtures')
local TR = require('earthFreight/trailers')
local P = require('earthFreight/persistence')
local places = require('earthFreight/places')

-- Keeping the trailers with the truck (MadMerick, 30 Dec): Recover rig brings back the whole rig close by and
-- hitches it again, and a rig saved hitched reconnects by itself after a reload.
local A, B = P.DIRECTORY .. 'save-a.json', P.DIRECTORY .. 'save-b.json'
local function placeNamed(name)
  for _, p in ipairs(places.list) do if p.name == name then return p end end
end
local stClair = placeNamed('St Clair')
local box = 'vehicles/boxutility/earth_freight_trailer_boxes.pc'

local function semi() local g = F.garage(); g.fitted.hitch = 'semi_fifthwheel'; return g end

-- A semi with a lead trailer, a dolly and a second trailer, all hitched.
local function roadTrain()
  local c, io, a, g = F.controller({ garage = semi() })
  c:tick(0.1); c:tick(0.6); c:tick(0.6)
  c.profile.progression.balance = 2000000
  T.check(c:buyTrailer(1), 'lead bought'); local lead = c.trailerOut.id
  c.trailer.maxKg = 5000; c:readTrailerSpace()
  c.spareTrailers = {
    { model = 'semi_dolly', config = 'vehicles/semi_dolly/base.pc', name = 'Dolly', paid = 3000, stored = true, at = 'depot' },
    { model = 'boxutility', config = box, name = 'Second', paid = 5000, stored = true, at = 'depot', maxKg = 5000 },
  }
  c:couplerChanged(1, lead, true); F.advance(c, TR.SETTLE_SECONDS + 0.2)
  T.check(c:addToRig(1), 'dolly added'); local dolly = c.train[1].out.id
  T.check(c:addToRig(1), 'second added'); local second = c.train[2].out.id
  c:couplerChanged(lead, dolly, true); c:couplerChanged(second, dolly, true)
  F.advance(c, TR.SETTLE_SECONDS + 0.2)
  return c, io, a, g, lead, dolly, second
end

-- Each trailer that comes back is lined up and hitched by itself, in order, once the truck is stopped.
local function reconnects(c, g, label)
  local out = c.trailerOut
  T.check(out and out.reconnect, label .. ': the lead will reconnect')
  local hitches = #g.hitches
  F.advance(c, math.max(TR.RECONNECT_FIRST_SECONDS, TR.RECONNECT_GAP_SECONDS) + 0.2)
  T.check(#g.hitches > hitches, label .. ': asked to couple'); T.eq(g.hitches[#g.hitches].id, out.id, label .. ': the lead')
  T.eq(g.alignments[#g.alignments].child, out.id, label .. ': lined up on the hitch first')
  T.eq(g.alignments[#g.alignments].parent, 1, label .. ': behind the truck')
  c:couplerChanged(1, out.id, true)
  T.eq(out.reconnect, nil, label .. ': done once hitched')
  local parent = out.id
  for i = 1, 2 do
    F.advance(c, TR.SETTLE_SECONDS + 0.2)
    local el = c.train[i]
    T.check(el ~= nil, label .. ': train ' .. i .. ' back'); if not el then return end
    T.check(el.out.reconnect, label .. ': train ' .. i .. ' will reconnect')
    F.advance(c, TR.RECONNECT_FIRST_SECONDS + 0.2)
    T.eq(g.hitches[#g.hitches].id, el.out.id, label .. ': train ' .. i .. ' asked to couple')
    T.eq(g.hitches[#g.hitches].other, parent, label .. ': to the one ahead')
    c:couplerChanged(parent, el.out.id, true)
    parent = el.out.id
  end
  T.eq(c.trainComing, nil, label .. ': the whole rig is back')
end

-- A reload: a rig saved hitched comes back and reconnects by itself.
do
  local c, io, a = roadTrain()
  T.check(c:manualSave(), 'saved')
  local saved = io.files[A].trailer and io.files[A] or io.files[B]
  T.eq(saved.trailer.hitched, true, 'the lead saved as hitched'); T.eq(saved.train[2].hitched, true, 'and the road train')
  local r, _, ra, rg = F.controller({ io = io, garage = semi() })
  ra.pose = F.copy(a.pose); r:tick(0.1); r:vehicleSpawned(); r:tick(0.1); r:tick(0.1)
  T.check(r.trailerOut ~= nil, 'lead back out')
  reconnects(r, rg, 'reload')
  -- Tries a few times, then leaves it to the player.
  r.trailerOut.hitched = false; r.trailerOut.reconnect = { tries = 0, at = r.clock }
  F.advance(r, (TR.RECONNECT_TRIES + 1) * TR.RECONNECT_GAP_SECONDS)
  T.eq(r.trailerOut.reconnect, nil, 'gives up after a few tries')
  T.check(r.trailerFeedback:find('Back up to it', 1, true), 'tells the player to back up to it')
end

-- An older save without the mark, or a trailer that wasn't hitched, comes back for the player to hitch, as before.
do
  local c, io, a = roadTrain()
  T.check(c:manualSave(), 'saved')
  for _, name in ipairs({ A, B }) do
    local s = io.files[name]
    if s and s.trailer then s.trailer.hitched = nil; for _, t in ipairs(s.train or {}) do t.hitched = nil end end
  end
  local r, _, ra, rg = F.controller({ io = io, garage = semi() })
  ra.pose = F.copy(a.pose); r:tick(0.1); r:vehicleSpawned(); r:tick(0.1); r:tick(0.1)
  T.check(r.trailerOut ~= nil, 'lead back out'); T.eq(r.trailerOut.reconnect, nil, 'not reconnected')
  F.advance(r, TR.RECONNECT_FIRST_SECONDS + 1)
  T.eq(#rg.alignments, 0, 'not lined up on the hitch')
end

-- Recover rig with the whole rig hitched: it all comes back and reconnects.
do
  local c, _, _, g = roadTrain()
  T.check(c:recoverRig(), 'recovered')
  T.eq(c.trailerOut, nil, 'the lead came off'); T.eq(#c.trainComing, 2, 'and the road train')
  T.check(c.recoverFeedback:find('hitches itself', 1, true), 'the player is told it hitches itself')
  F.advance(c, 3)
  reconnects(c, g, 'recover')
end

-- A trailer that came loose close by comes back too; one far away stays where it is.
do
  local c, _, _, g, lead = roadTrain()
  c:couplerChanged(1, lead, false); g.distances[lead] = 60
  T.check(c:recoverRig(), 'recovered'); T.eq(g.trailers[lead], nil, 'a loose trailer 60 m away comes back')
  T.eq(#c.trainComing, 2, 'with the road train behind it')
  F.advance(c, 3); T.check(c.trailerOut and c.trailerOut.reconnect, 'and hitches itself')

  local d, _, _, dg, dlead = roadTrain()
  d:couplerChanged(1, dlead, false); dg.distances[dlead] = TR.RECOVER_RIG_METRES + 50
  T.check(d:recoverRig(), 'recovered'); T.check(dg.trailers[dlead] ~= nil, 'a loose trailer far away stays')
  T.eq(d.trailerOut.id, dlead, 'still the lead'); T.eq(#d.train, 2, 'with its road train')
  T.check(not d.trailerReturning, 'not coming back')
end

-- Behind the lead: a loose trailer far away, with none of the job in it, goes to the depot; the rest comes back.
do
  local c, _, _, g, _, _, second = roadTrain()
  c:couplerChanged(second, c.train[1].out.id, false); g.distances[second] = 400
  T.check(c:recoverRig(), 'recovered')
  T.eq(#c.trainComing, 1, 'only the dolly comes back'); T.eq(c.trainComing[1].name, 'Dolly', 'the dolly')
  T.eq(c.spareTrailers[#c.spareTrailers].name, 'Second', 'the far one is parked'); T.eq(c.spareTrailers[#c.spareTrailers].at, 'depot', 'at the depot')
  T.check(c.recoverFeedback:find('too far away', 1, true), 'the player is told')
end

-- With part of the job in it, a far trailer still comes back.
do
  local c, _, _, g, _, _, second = roadTrain()
  T.check(c:takeJob(F.offer(c, stClair, 'parts')), 'a job')
  c:couplerChanged(second, c.train[1].out.id, false); g.distances[second] = 400
  T.check(c:recoverRig(), 'recovered'); T.eq(#c.trainComing, 2, 'the loaded trailer comes back')
end

-- Add to rig: the trailer put out behind the rig couples by itself, and one that hasn't hitched yet keeps the game's
-- auto coupling on, so backing up to it works; once it has hitched, it is left alone so it can be unhitched.
do
  local c, _, _, g, lead = roadTrain()
  T.check(c:parkFromRig(1), 'road train parked')
  T.check(c:addToRig(#c.spareTrailers - 1), 'dolly added again'); local dolly = c.train[1].out.id
  T.check(c.train[1].out.reconnect, 'it couples by itself')
  F.advance(c, math.max(TR.RECONNECT_FIRST_SECONDS, TR.RECONNECT_GAP_SECONDS) + 0.2)
  T.eq(g.hitches[#g.hitches].id, dolly, 'asked to couple'); T.eq(g.hitches[#g.hitches].other, lead, 'to the lead')
  F.advance(c, TR.RECONNECT_TRIES * TR.RECONNECT_GAP_SECONDS + 1)
  T.eq(c.train[1].out.reconnect, nil, 'stops lining it up after a few tries')
  local asks = #g.hitches
  F.advance(c, TR.RECONNECT_GAP_SECONDS + 0.2)
  T.check(#g.hitches > asks, 'still keeps auto coupling on while it has never hitched')
  c:couplerChanged(lead, dolly, true); c:couplerChanged(lead, dolly, false)
  asks = #g.hitches
  F.advance(c, TR.RECONNECT_GAP_SECONDS * 2)
  T.eq(#g.hitches, asks, 'left alone once it has hitched')
end

-- Repair fixes the rig's trailers with the truck, each its own line on the quote, and every one couples again.
do
  local c, _, _, g, lead, dolly, second = roadTrain()
  g.damage = 3000; g.trailers[lead].damage = 2000; g.trailers[second].damage = 1500
  F.advance(c, 1.2)
  local balance = c:view().balance
  T.check(c:requestRepairQuote(), 'quoted')
  -- After the truck's own receipt lines.
  local lines = {}
  for _, line in ipairs(c.quote.lines) do if line.kind == 'trailer' then lines[#lines + 1] = line end end
  T.eq(c.quote.lines[#c.quote.lines].kind, 'trailer', 'the trailers come last')
  T.eq(#lines, 2, 'a line for each damaged trailer'); T.eq(lines[1].kind, 'trailer', 'marked as trailers')
  T.eq(lines[1].name, c.trailer.name, 'the lead first'); T.eq(lines[2].name, 'Second', 'then the second trailer')
  local trailers = lines[1].price + lines[2].price
  T.check(trailers > 0, 'priced'); T.check(c.repairFeedback:find('fixed with it', 1, true), 'the player is told')
  local cost = c.quote.cost
  T.check(c:repairVehicle(), 'repaired')
  T.eq(c:view().balance, balance - cost, 'charged the whole quote, trailers included')
  T.eq(g.trailerRepairs, 2, 'both damaged trailers respawned as new')
  T.eq(c:trailerDamage(), 0, 'the lead owes nothing'); T.eq(c.train[2].out.damage, 0, 'nor the second')
  T.check(c.trailerOut.reconnect and c.train[1].out.reconnect and c.train[2].out.reconnect, 'every trailer couples again')
  T.check(c.repairFeedback:find('fixed too', 1, true), 'told the trailers were fixed')
end

-- The truck's respawn (Repair, or a part change) drops it off the fifth wheel: the lead trailer couples again.
do
  local c, _, _, g, lead = roadTrain()
  T.eq(c.trailerOut.reconnect, nil, 'nothing to do while hitched')
  c:vehicleSpawned(1)
  T.check(c.trailerOut.reconnect, 'set to couple again after the respawn')
  c:couplerChanged(1, lead, false)
  local aligned, hitches = #g.alignments, #g.hitches
  F.advance(c, TR.RECONNECT_FIRST_SECONDS + 0.05)
  T.eq(#g.alignments, aligned + 1, 'lined up on the hitch'); T.eq(#g.hitches, hitches, 'not asked to couple in the same moment')
  F.advance(c, TR.COUPLE_DELAY_SECONDS + 0.1)
  T.eq(#g.hitches, hitches + 1, 'asked to couple a moment later'); T.eq(g.hitches[#g.hitches].id, lead, 'the lead')
end

-- Still hitched when it is due (the respawn kept the coupling): nothing is done.
do
  local c, _, _, g = roadTrain()
  c:vehicleSpawned(1)
  local aligned = #g.alignments
  F.advance(c, TR.RECONNECT_FIRST_SECONDS + 0.5)
  T.eq(c.trailerOut.reconnect, nil, 'dropped'); T.eq(#g.alignments, aligned, 'not moved')
end

T.done('Keeping the trailers with the truck')
