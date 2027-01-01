-- Crash cover: insurance that keeps the job (MadMerick, 24 Dec). Repair bills cost so much that skipping them was the
-- sensible choice, so players never paid them and learnt that crashes cost nothing. Now every crash costs a little,
-- straight away or out of the job's pay, and the truck's repairs are covered:
--  * On a job, each crash takes JOB_SHARE of that job's pay, at most MAX_JOB_SHARE in all, off the pay at delivery.
--  * With no job on, a crash's repair costs its price, at most the licence limit (below). Short of it, it is owed as
--    insurance debt (workshop.lua), which comes out of the next deliveries.
--  * A crash's damage is insured: reset once stopped, or press Repair, and it is fixed for free. Resetting while moving
--    counts as a crash, so a reset can't save a bad corner. A flat tyre is fixed the same way.
--  * Any other damage (small knocks, a part that failed, such as a clutch) is a normal repair, paid at the garage's
--    price (MadMerick, 25 Dec: "players should be able to choose to repair any damage or use insurance"). A reset once
--    stopped with such damage on the truck charges that repair, owed as insurance debt when short; a reset from one of
--    the mod's own moves (a tow, a teleport) leaves it owed on the Garage tab instead.
-- The insured damage is self.insured ({ id, damage }): the crash hits since the truck was last fixed.
-- A crash is CRASH_DAMAGE of new damage within CRASH_SECONDS: a sudden hit. Damage that creeps up slowly, as a heavy
-- truck's frame and springs settle under its load and trailers, is no crash (Hobo, 24 Dec: 7 crashes for one light
-- post on a road train). The hit must also come with an impact: the truck's speed changing by IMPACT_SPEED within
-- IMPACT_SECONDS, harder than any braking. Damage with no impact, such as a loaded fifth wheel bending as a heavy
-- trailer couples or as the rig drives, is no crash (JAGUZZ1, 30 Dec: 18 crashes, 30% of a $564,630 job, for
-- hitching a trailer). It is a normal repair if anything. Hitching any trailer to the truck (attachHitchJolt) lets
-- the truck settle for HITCH_SETTLE_SECONDS, as a trailer does: the jolt of coupling is never billed.
-- One crash is one crash: hits that keep coming within INCIDENT_SECONDS of the last (a truck rolling down a bank,
-- a trailer slamming into the cab) are insured with it but not counted again. Dangerous contracts
-- (a job with a contract, the desert run included) keep their own rules: nothing here applies on one, and repairs are
-- priced as before. attach(c) adds these methods to a controller made by core.new.
--
-- Insurance points, licence limits and abandoned jobs (MadMerick, 31 Dec, after Hobo's pull request 575, whose
-- points and licence table these follow; Hobo's points were per repair, these are per crash):
--  * Every career has POINTS_MAX insurance points. A point is used when the player claims on the insurance for a
--    repair (MadMerick and Hobo, 1 Jan: points are claims, not collisions): the Repair drawer offers Use insurance
--    (1 point) or Pay in full, and a reset claims by itself when that saves money and a point is left. However many
--    crashes one repair fixes, a claim is one point. Paid in full, crash damage costs its whole price (past the reset
--    cap), and a job's crashes take nothing off its pay. Points come back, POINTS_PER_DAY a real day and
--    POINTS_PER_STEP for every POINTS_KM driven.
--  * With no job on, a crash claimed on the insurance costs the price of the parts it broke or the limit of the
--    licence class of the vehicle driven (LICENCE_LIMIT), whichever is lower.
--  * On a job, a claim fixes the job's crash damage free, and each of its crashes takes JOB_SHARE of the pay at
--    delivery (at most MAX_JOB_SHARE). Crashes not yet repaired at delivery count as claimed.
--  * A crash stays with the time it happened: an off-job crash still costs its limit when repaired on a job, and a
--    job's crash is still free when repaired after it is delivered. Each covered crash's damage is tagged 'job' or
--    'own' (off a job) on the bill.
--  * Abandoning a job (or losing it) charges what its crashes already claimed would have taken off its pay, as well
--    as the abandon fee, and the job's crash damage not yet repaired stops being covered: it stays on the truck as a
--    normal repair (Hobo's rule; each crash is paid for once). What a player can't pay becomes insurance debt.
local pricing = require('earthFreight/pricing')
local M = {}

-- One-line settings. Tune these after testing in game. ON false goes back to the old rules everywhere: repairs owed
-- at their price and the insurance claim after a serious crash.
M.ON = true
M.CRASH_DAMAGE, M.CRASH_SECONDS = 1000, 2
-- An impact: the truck's speed changing by this many metres a second (3 m/s is about 11 km/h or 7 mph) within this
-- many seconds. Even a hard stop of a car takes about half a second to lose that much.
M.IMPACT_SPEED, M.IMPACT_SECONDS = 3, 0.35
M.INCIDENT_SECONDS = 5
-- The damage a crash insures is what went on the bill from CRASH_SECONDS before it was found until this long after
-- its last hit: the parts it broke are known a moment later (partBill.lua).
M.INSURE_GRACE_SECONDS = 3
M.HITCH_SETTLE_SECONDS = 6
-- Creep: damage that comes slowly, under CREEP_DAMAGE in any CREEP_SECONDS, with no impact, is not damage at all but
-- the truck flexing, as a heavy rig's frame and coupler do when reversing or under a load. It is never billed
-- (stickman, 30 Dec: a $427,990 truck's repair went from $3,113 to $9,422 while reversing, touching nothing). Faster
-- damage, such as scraping a wall, is a normal repair.
M.CREEP_DAMAGE, M.CREEP_SECONDS = 200, 2
M.CREEP_LOG_STEP = 100
M.JOB_SHARE, M.MAX_JOB_SHARE = 0.10, 0.30
-- Insurance points: the most a career holds (and starts with), and how they come back.
M.POINTS_MAX = 20
M.POINTS_PER_DAY, M.DAY_SECONDS = 1, 86400
M.POINTS_PER_STEP, M.POINTS_KM = 2, 100
-- The most a covered crash with no job on costs to repair, by the licence class of the vehicle driven (Hobo's table).
M.LICENCE_LIMIT = { L = 500, C = 1000, LC = 2000, TrC = 2000, LR = 4000, MR = 7500, HR = 15000, HC = 30000, MC = 50000, RT = 50000 }
-- A reset this soon after one of the mod's own moves of the car (a tow, Recover rig, an insurance claim, a teleport the
-- mod asked for) is that move's, not the player's.
M.OWN_MOVE_SECONDS = 10
-- What resets can charge for damage that isn't insured: at most RESET_CAP_SHARE of what the truck is worth (at least
-- RESET_CAP_MIN) for all the resets within RESET_CAP_SECONDS, so resetting again and again, as when stuck, adds no
-- more (MadMerick, 30 Dec, after tnmgaming's $227,234 insurance debt). The rest of that damage is written off: the
-- reset has already mended it. The Garage tab's own Repair is never capped.
M.RESET_CAP_SHARE, M.RESET_CAP_MIN, M.RESET_CAP_SECONDS = 0.10, 100, 600
-- Saves written under these rules keep the uninsured repair owed with the car. An older save's damage was the old,
-- unpaid repair bills, which are written off once (progression.damageRules).
M.DAMAGE_RULES = 2

local dollars = pricing.dollars

-- What a job's crashes take off its pay: JOB_SHARE each, at most MAX_JOB_SHARE, in whole dollars.
function M.jobCut(pay, crashes)
  if type(pay) ~= 'number' or pay <= 0 or type(crashes) ~= 'number' or crashes <= 0 then return 0 end
  return math.floor(pay * math.min(M.MAX_JOB_SHARE, crashes * M.JOB_SHARE) + 0.5)
end

-- The most an off-job crash's repair costs in a vehicle of this licence class (an index of licence.CLASSES or an id).
function M.licenceLimit(class)
  local classes = require('earthFreight/licence').CLASSES
  local id = type(class) == 'number' and classes[class] and classes[class].id or class
  return M.LICENCE_LIMIT[id] or M.LICENCE_LIMIT.L
end

-- Points after the time and km since they were last counted: { points, day, km } from a career's saved values.
-- day is the wall-clock second the last whole day was counted from; km is what was driven toward the next award.
function M.recover(points, day, km, now, driven)
  points = math.max(0, math.min(M.POINTS_MAX, math.floor(tonumber(points) or M.POINTS_MAX)))
  now = tonumber(now) or 0
  day = tonumber(day) or now
  if day > now then day = now end
  local days = math.floor((now - day) / M.DAY_SECONDS)
  if days > 0 then
    points = math.min(M.POINTS_MAX, points + days * M.POINTS_PER_DAY)
    day = day + days * M.DAY_SECONDS
  end
  km = math.max(0, tonumber(km) or 0) + math.max(0, tonumber(driven) or 0)
  local steps = math.floor(km / M.POINTS_KM)
  if steps > 0 then
    points = math.min(M.POINTS_MAX, points + steps * M.POINTS_PER_STEP)
    km = km - steps * M.POINTS_KM
  end
  -- Full, km don't wait for the next point.
  if points >= M.POINTS_MAX then km = 0 end
  return points, day, km
end

local function percent(share) return math.floor(share * 100 + 0.5) end

-- The most the resets of RESET_CAP_SECONDS can charge, for a truck worth this much.
function M.resetCap(worth)
  worth = tonumber(worth) or 0
  if worth ~= worth or worth < 0 then worth = 0 end
  return math.max(M.RESET_CAP_MIN, math.floor(worth * M.RESET_CAP_SHARE + 0.5))
end

-- The crashes of a job that its pay loses JOB_SHARE for: those repaired on the insurance (claimedCrashes), and those
-- not repaired yet (after repairedCrashes), which would be claimed. Crashes paid for in full cost the job nothing.
function M.cutCrashes(load)
  if type(load) ~= 'table' then return 0 end
  local crashes, repaired = load.crashes or 0, math.min(load.crashes or 0, load.repairedCrashes or 0)
  return math.min(crashes, (load.claimedCrashes or 0) + crashes - repaired)
end

function M.attach(c)
  -- Insurance points (progression.insurancePoints, nil when full; insurancePointsDay and insurancePointsKm keep the
  -- day and km counting toward the next ones). Counting them brings in the days gone by.
  function c:insurancePoints()
    local p = self.profile and self.profile.progression
    if not p then return M.POINTS_MAX end
    local points, day, km = M.recover(p.insurancePoints, p.insurancePointsDay, p.insurancePointsKm, self.now and self.now() or 0, 0)
    p.insurancePoints = points < M.POINTS_MAX and points or nil
    p.insurancePointsDay = math.floor(day)
    p.insurancePointsKm = km > 0 and km or nil
    return points
  end

  -- Uses one point for a crash: true when there was one, so the crash is covered.
  function c:useInsurancePoint()
    local points = self:insurancePoints()
    if points <= 0 then return false end
    self.profile.progression.insurancePoints = points - 1
    return true
  end

  -- Km driven in the player's own vehicle, toward the next points (core's odometer).
  function c:insurancePointsDrive(km)
    local p = self.profile and self.profile.progression
    if not p or self.hire or self.onFoot or type(km) ~= 'number' or km <= 0 then return end
    local before = self:insurancePoints()
    if before >= M.POINTS_MAX then return end
    local points, day, left = M.recover(before, p.insurancePointsDay, p.insurancePointsKm, self.now and self.now() or 0, km)
    p.insurancePoints = points < M.POINTS_MAX and points or nil
    p.insurancePointsDay, p.insurancePointsKm = math.floor(day), left > 0 and left or nil
    if points > before and self.diag then self.diag:event('insurance_points', string.format('%d -> %d for km driven', before, points)) end
  end

  -- The licence limit of the vehicle driven now: its class, or the player's licence when it has none (an aircraft).
  function c:crashLimit()
    local class = self.rigClass and self:rigClass() or nil
    if not class then
      local held = self.profile and self.profile.progression.licence
      class = held and held.class or 'L'
    end
    return M.licenceLimit(class)
  end

  -- Whether crash cover applies now: always, except on a dangerous contract.
  function c:repairCovered()
    local load = self.load
    return M.ON and not (load and load.contract)
  end

  -- How much of this truck's damage is insured: the crash hits since it was last fixed. A respawn keeps it for the bill
  -- the respawn opens (insuredStash), until the parts are checked.
  -- A save keeps the crash damage not yet repaired with the car (savedClaim: its price in dollars, job and own, and the
  -- licence limit), so a reload can't mend it for nothing: it is part of the repair owed, and can still be claimed.
  local function savedClaimFor(self, id)
    local saved, owned = self.savedClaim, self.ownedParts
    if not saved or not owned or id == nil then return nil end
    -- It belongs to the car the save brought back: the first one asked about.
    saved.id = saved.id or owned.id
    if saved.id ~= id or owned.id ~= id then return nil end
    return saved
  end

  function c:insuredFor(id)
    if not self:repairCovered() or self.pricingInFull then return 0 end
    local saved = savedClaimFor(self, id)
    local extra = saved and require('earthFreight/partBill').points((saved.job or 0) + (saved.own or 0), self:carValueOf(id)) or 0
    -- Priced by part, a crash insures the parts it broke (partBill.lua).
    local parts = self.partInsuredPoints and self:partInsuredPoints(id, self:carValueOf(id))
    if parts then
      local stash = self.insuredStash
      return math.max(parts, stash and stash.id == id and stash.damage or 0) + extra
    end
    for _, held in ipairs({ self.insured, self.insuredStash }) do
      if held and held.id == id then return held.damage + extra end
    end
    return extra
  end

  -- The price of the truck's covered damage from crashes with no job on: what its parts cost (or its points priced at
  -- the garage's price), before the licence limit.
  local function ownPrice(self, id)
    local value = self:carValueOf(id)
    local saved = savedClaimFor(self, id)
    saved = saved and saved.own or 0
    local parts = self.partOwnPrice and self:partOwnPrice(id)
    if parts then return parts + saved end
    local own = 0
    for _, held in ipairs({ self.insured, self.insuredStash }) do
      if held and held.id == id then own = math.max(own, held.own or 0) end
    end
    if own < pricing.REPAIR_MIN_DAMAGE then return saved end
    return math.max(0, math.floor(own * pricing.repairRate(value) + 0.5)) + saved
  end

  -- The price of the truck's crash damage from a job: a claim fixes it free.
  local function jobPrice(self, id)
    local value = self:carValueOf(id)
    local saved = savedClaimFor(self, id)
    saved = saved and saved.job or 0
    local parts = self.partJobPrice and self:partJobPrice(id)
    if parts then return parts + saved end
    local job = 0
    for _, held in ipairs({ self.insured, self.insuredStash }) do
      if held and held.id == id then job = math.max(job, (held.damage or 0) - (held.own or 0)) end
    end
    if job < pricing.REPAIR_MIN_DAMAGE then return saved end
    return math.max(0, math.floor(job * pricing.repairRate(value) + 0.5)) + saved
  end

  -- What a claim on the insurance would save on the truck's repair now, in dollars, and the parts of it: the job's
  -- crash damage (all of it) and the off-job crash damage above the licence limit. 0 when nothing can be claimed.
  function c:claimSavings(id)
    if not self:repairCovered() then return 0, 0, 0, 0 end
    local job, own = jobPrice(self, id), ownPrice(self, id)
    local excess = self:ownExcess(id) or 0
    return math.max(0, job + own - excess), job, own, excess
  end

  -- The crash damage on the truck itself, for a reset (which mends only that, not a save's crash damage still owed):
  -- { id, job, own, excess, uncovered } in dollars, uncovered being crash parts charged in full from before.
  function c:liveClaim(id)
    local saved = self.savedClaim
    self.savedClaim = nil
    local ok, _, job, own, excess = pcall(self.claimSavings, self, id)
    self.savedClaim = saved
    if not ok then error(job, 0) end
    local _, limit = self:ownExcess(id)
    return { id = id, job = job, own = own, excess = excess, uncovered = self:uncoveredPrice(id) or 0, limit = limit }
  end

  -- A reset mended the truck's crash damage (liveClaim, as it stood before the reset): it claims on the insurance by
  -- itself when a point is left and the claim saves money, and otherwise charges the crash damage in full, past the
  -- reset cap. uninsured is the rest of the damage the reset mended, charged as any reset's (capped).
  function c:resetClaim(claim, uninsured, vehicleId)
    local job, own, excess = claim.job or 0, claim.own or 0, claim.excess or 0
    local savings = math.max(0, job + own - excess)
    local saved = self.savedClaim
    if savings > 0 and self:useInsurancePoint() then
      self:crashDamageMended(true)
      self.savedClaim = saved
      self.diag:event('reset_claim', string.format('job %d own %d, %d charged', job, own, excess))
      self:chargeReset(uninsured, vehicleId, claim.uncovered)
      if excess > 0 then
        local _, short = self:chargeExcess(excess, 'reset')
        self:showFlash('cancelled', 'CRASH REPAIRED: ' .. dollars(excess), 'Insurance paid the rest, for 1 point: '
          .. self:insurancePoints() .. ' left.' .. (short > 0 and (' ' .. dollars(short) .. ' is owed from your next deliveries.') or ''))
      else
        self:showFlash('cancelled', 'CRASH REPAIRED', 'Insurance paid, for 1 point: ' .. self:insurancePoints() .. ' left.'
          .. (job > 0 and self.load and not self.load.contract and ' The job loses its crash share at delivery.' or ''))
      end
      self:autoSaveSoon('your repair')
      return
    end
    -- Paid in full: the crash parts are charged at their price, not capped (what the player can't pay is owed).
    self:crashDamageMended(false)
    self.savedClaim = saved
    local crash = job + own
    self:chargeReset(uninsured, vehicleId, claim.uncovered)
    if crash > 0 then
      local _, short = self:chargeExcess(crash, 'reset')
      self.diag:event('reset_full', string.format('job %d own %d', job, own))
      self:showFlash('cancelled', 'CRASH REPAIRED: ' .. dollars(crash), 'Charged in full: '
        .. (savings > 0 and 'no insurance points left.' or 'it cost less than your ' .. dollars(claim.limit or self:crashLimit()) .. ' insurance limit.')
        .. (short > 0 and (' ' .. dollars(short) .. ' is owed from your next deliveries.') or ''))
      self:autoSaveSoon('your repair')
    end
  end

  -- The saved crash damage (savedClaim) as damage points, which are part of owedDamage.
  function c:savedClaimPoints(id)
    local saved = savedClaimFor(self, id)
    if not saved then return 0 end
    return require('earthFreight/partBill').points((saved.job or 0) + (saved.own or 0), self:carValueOf(id))
  end

  -- Whether the player can claim now: a point left and a claim that saves money.
  function c:claimAllowed(id)
    return self:insurancePoints() > 0 and self:claimSavings(id) > 0
  end

  -- For a save: the crash damage still on the truck, priced, to keep with the car (savedClaim), or nil.
  function c:savedVehicleClaim()
    local owned = self.ownedParts
    if not owned or not self:repairCovered() then return nil end
    local _, job, own = self:claimSavings(owned.id)
    if job <= 0 and own <= 0 then return nil end
    local _, limit = self:ownExcess(owned.id)
    return { job = job > 0 and job or nil, own = own > 0 and own or nil, limit = own > 0 and (limit or self:crashLimit()) or nil }
  end

  -- The price of the truck's damage from crashes with no insurance points left: a reset charges it in full.
  function c:uncoveredPrice(id)
    local parts = self.partUncoveredPrice and self:partUncoveredPrice(id)
    if parts then return parts end
    local held = self.uncovered
    if not held or held.id ~= id or held.damage < pricing.REPAIR_MIN_DAMAGE then return 0 end
    return math.max(0, math.floor(held.damage * pricing.repairRate(self:carValueOf(id)) + 0.5))
  end

  -- What fixing the off-job crash damage on the truck costs the player: its price or the licence limit of the
  -- vehicle it crashed in, whichever is lower. Nothing on a dangerous contract, where the price is charged in full.
  function c:ownExcess(id)
    if not self:repairCovered() or self.pricingInFull then return 0 end
    local limit = self.ownLimit and self.ownLimit.id == id and self.ownLimit.limit
    local saved = savedClaimFor(self, id)
    if saved and saved.limit then limit = math.max(limit or 0, saved.limit) end
    if not limit then return 0 end
    return math.min(ownPrice(self, id), limit), limit
  end

  -- Charges an off-job crash's repair (ownExcess) now: what the player can't pay becomes insurance debt.
  function c:chargeExcess(excess, why)
    if not excess or excess <= 0 or not self.profile then return 0 end
    local paid = math.min(excess, self.profile.progression.balance)
    if paid > 0 then self:spend(paid, 'repair') end
    local short = excess - paid
    if short > 0 then self.profile.progression.insuranceOwed = self:insuranceOwed() + short end
    self.diag:event('crash_excess', string.format('%s %d (%d owed)', tostring(why), excess, short))
    return excess, short
  end

  -- The damage of the truck that is not insured: all of it when crash cover doesn't apply.
  function c:uninsuredDamage(damage, id)
    return math.max(0, (damage or 0) - self:insuredFor(id))
  end

  -- The repair price of the player's own truck (id when known): its uninsured damage at the garage's price.
  function c:carRepairPrice(damage, value, id)
    if id == nil and self.ownedParts then id = self.ownedParts.id end
    return self:repairPrice(self:uninsuredDamage(damage, id), value)
  end

  -- The job a crash comes off, or nil: the job on board, unless it is in the truck parked for a robber chase.
  local function coveredJob(self)
    local load = self.load
    if not load or load.contract or self.bulkLoad then return nil end
    if self.jobCarParked and self:jobCarParked() then return nil end
    if type(load.pay) ~= 'number' or load.pay <= 0 then return nil end
    return load
  end

  -- What the crashes so far take off the job on board.
  function c:crashCut(load)
    load = load or self.load
    if not load or load.contract then return 0 end
    return M.jobCut(load.pay, M.cutCrashes(load))
  end

  -- Starts a crash's cover: says whose crash it is, so a claim later knows its terms. Uses no point: the claim does.
  -- Returns { kind = 'job', load } or { kind = 'own', limit } with no job on, which also keeps the licence limit.
  function c:coverCrash(id)
    local job = coveredJob(self)
    if job then return { kind = 'job', load = job } end
    local limit = self:crashLimit()
    if not (self.ownLimit and self.ownLimit.id == id and self.ownLimit.limit >= limit) then self.ownLimit = { id = id, limit = limit } end
    return { kind = 'own', limit = limit }
  end

  -- Crash flashes are kept to a line or two, as they cover the dash: the help page explains the rules.
  local function pointsLine(self)
    local left = self:insurancePoints()
    return ' ' .. left .. (left == 1 and ' point left.' or ' points left.')
  end

  -- Counts one crash: on a job, toward what the job's pay loses if it is claimed; with no job on, a claim costs at most
  -- the licence limit. With no points left the flash says a claim can't help. why is 'damage' or 'moving_reset'.
  function c:countCrash(why, detail, cover)
    if not self.profile then return end
    local title = why == 'moving_reset' and 'RESET WHILE MOVING' or 'CRASH'
    local first = why == 'moving_reset' and 'Resetting while moving is a crash. ' or ''
    if cover and self:insurancePoints() <= 0 then
      if cover.kind == 'job' and coveredJob(self) then
        local load = coveredJob(self)
        load.crashes, load.claimedCrashes = (load.crashes or 0) + 1, load.claimedCrashes or 0
      end
      self.diag:event('crash', string.format('%s %s, no insurance points', why, cover.kind) .. (detail and (' (' .. detail .. ')') or ''))
      self:showFlash('crash', title .. ': NO POINTS', first .. 'No insurance points left, so you pay the full repair.')
      self:autoSaveSoon('a crash')
      return
    end
    if not cover then
      self.diag:event('crash', string.format('%s not covered, no insurance points', why) .. (detail and (' (' .. detail .. ')') or ''))
      self:showFlash('crash', title .. ': NOT COVERED', first .. 'No insurance points left, so you pay the full repair.')
      self:autoSaveSoon('a crash')
      return
    end
    local load = cover.kind == 'job' and coveredJob(self) or nil
    if load then
      local before = self:crashCut(load)
      load.crashes, load.claimedCrashes = (load.crashes or 0) + 1, load.claimedCrashes or 0
      local cut = self:crashCut(load)
      self.diag:event('crash', string.format('%s job %d -> %d', why, before, cut) .. (detail and (' (' .. detail .. ')') or ''))
      local text = cut > before
        and ('Insurance fixes it for 1 point and ' .. dollars(cut - before) .. ' of the pay.')
        or ('Insurance fixes it for 1 point.')
      if self.noteCrashFee and self.ownedParts then
        self:noteCrashFee(self.ownedParts.id, (why == 'moving_reset' and 'Reset while moving' or 'Crash') .. ': '
          .. math.floor(M.JOB_SHARE * 100 + 0.5) .. '% of the job\'s pay with insurance, taken at delivery', cut - before)
      end
      self:showFlash('crash', title, first .. text .. pointsLine(self))
      self:autoSaveSoon('a crash')
      return
    end
    local limit = cover.limit or self:crashLimit()
    self.diag:event('crash', string.format('%s no job, limit %d', why, limit) .. (detail and (' (' .. detail .. ')') or ''))
    self:showFlash('crash', title, first .. 'No job on: insurance pays above ' .. dollars(limit) .. ', for 1 point.'
      .. pointsLine(self))
    self:autoSaveSoon('a crash')
  end

  -- Whether one of the mod's own moves of the car could have caused a reset just now.
  function c:ownMove()
    local now, grace = self.clock or 0, M.OWN_MOVE_SECONDS
    local function recent(at) return at ~= nil and now - at <= grace end
    return self.ourRespawn or self.insurancePending or (self.insuredUntil and now <= self.insuredUntil)
      or (self.recoverUntil and now <= self.recoverUntil) or recent(self.towedAt)
      or recent(self.contractTeleportAt) or recent(self.bookingTeleportAt)
      or self.pendingParts or self.pendingCar or self.trailerSpawning
      or (self.settleUntil and now < self.settleUntil) or false
  end

  -- The game reset the player's truck (Insert or the recovery menu). Moving, that is a crash; stopped, it is free.
  function c:crashCoverReset(vehicleId)
    local owned = self.ownedParts
    if not owned or vehicleId ~= owned.id or not self.vehicleProvided or not self.arrived then return end
    if self.hire or self.onFoot or not self:repairCovered() or self:ownMove() then return end
    self.lastReset = { at = self.clock or 0, id = vehicleId, moving = self.odometer and not self.odometer:stopped() or false }
    if self.lastReset.moving then
      local cover = self:coverCrash(vehicleId)
      do
        local raw = self.rawDamage
        if raw and raw.id == vehicleId then
          local held = self.insured and self.insured.id == vehicleId and self.insured or nil
          local before = held and held.damage or 0
          local added = math.max(0, raw.damage - before)
          local job = cover.kind == 'job' and held and held.jobLoad == cover.load and held.job or 0
          self.insured = { id = vehicleId, damage = raw.damage,
            own = math.min(raw.damage, (held and held.own or 0) + (cover.kind == 'own' and added or 0)),
            jobLoad = cover.load or (held and held.jobLoad), job = cover.kind == 'job' and job + added or (held and held.job) }
        end
        if self.insurePartLines then self:insurePartLines(vehicleId, nil, cover.kind, cover.load) end
      end
      self:countCrash('moving_reset', nil, cover)
    end
  end

  -- The game reset the truck, mending damage that was not insured (watchResets). After the player's own reset once
  -- stopped, that repair is charged now (owed as insurance debt when short); after anything else, it stays owed.
  -- What resets may still charge now (RESET_CAP_SHARE within RESET_CAP_SECONDS), in dollars.
  function c:resetAllowance(value)
    local now, kept, used = self.clock or 0, {}, 0
    for _, charge in ipairs(self.resetCharges or {}) do
      if now - charge.at < M.RESET_CAP_SECONDS then kept[#kept + 1] = charge; used = used + charge.cost end
    end
    self.resetCharges = kept
    return math.max(0, M.resetCap(value or pricing.DEFAULT_CAR_PRICE) - used)
  end

  local function noteResetCharge(self, cost)
    if cost <= 0 then return end
    self.resetCharges = self.resetCharges or {}
    self.resetCharges[#self.resetCharges + 1] = { at = self.clock or 0, cost = cost }
  end

  -- uncovered is the price of the parts broken in crashes with no insurance points left: charged in full, never
  -- capped (owed on the Garage tab after a reset that isn't the player's own). The cap is for everything else.
  function c:chargeReset(uninsured, vehicleId, uncovered, why)
    why = why or 'no insurance points for that crash'
    local reset = self.lastReset
    local mine = reset and reset.id == vehicleId and not reset.moving and (self.clock or 0) - reset.at <= M.OWN_MOVE_SECONDS
    self.lastReset = nil
    local value = self:carValueOf(vehicleId)
    uncovered = math.max(0, math.floor(tonumber(uncovered) or 0))
    if uncovered > 0 then
      local points = math.min(uninsured, require('earthFreight/partBill').points(uncovered, value))
      uninsured = uninsured - points
      if mine then
        local paid = math.min(uncovered, self.profile.progression.balance)
        if paid > 0 then self:spend(paid, 'repair') end
        local short = uncovered - paid
        if short > 0 then self.profile.progression.insuranceOwed = self:insuranceOwed() + short end
        self.diag:event('reset_uncovered', string.format('%d charged (%d owed)', uncovered, short))
        self:showFlash('cancelled', 'REPAIRED: ' .. dollars(uncovered), 'Crash damage charged in full: ' .. why .. '.'
          .. (short > 0 and (' ' .. dollars(short) .. ' is owed from your next deliveries.') or ''))
        self:autoSaveSoon('your repair')
      else
        self.owedDamage = self.owedDamage + points
        self.quote = nil
        self.diag:event('reset_uncovered_owed', string.format('%d owed', uncovered))
        self:showFlash('cancelled', 'REPAIR STILL OWED', dollars(uncovered) .. ' is owed on the Garage tab: ' .. why .. '.')
      end
    end
    if uninsured < pricing.REPAIR_MIN_DAMAGE then return end
    local allowance = self:resetAllowance(value)
    if allowance <= 0 then
      self.diag:event('reset_capped', string.format('%.1f uninsured damage written off', uninsured))
      self:showFlash('cancelled', 'REPAIRED', 'Free: your recent resets were already charged the most they can be.')
      return
    end
    if not mine then
      -- Owed as damage: only as much as the allowance pays for.
      local before = self:repairPrice(self.owedDamage, value)
      local rate = pricing.repairRate(value)
      local fee = before > 0 and 0 or pricing.REPAIR_CALLOUT_FEE
      if rate > 0 then uninsured = math.min(uninsured, math.max(0, allowance - fee) / rate) end
      if uninsured <= 0 then return end
      self.owedDamage = self.owedDamage + uninsured
      noteResetCharge(self, math.max(0, self:repairPrice(self.owedDamage, value) - before))
      self.quote = nil
      self.diag:event('reset_owed', string.format('%.1f uninsured damage', uninsured))
      self:showFlash('cancelled', 'REPAIR STILL OWED', dollars(self:repairPrice(self.owedDamage, value)) .. ' of non-crash damage is owed on the Garage tab.')
      return
    end
    local full = self:repairPrice(uninsured, value)
    local cost = math.min(full, allowance)
    noteResetCharge(self, cost)
    local paid = math.min(cost, self.profile.progression.balance)
    if paid > 0 then self:spend(paid, 'repair') end
    local short = cost - paid
    if short > 0 then self.profile.progression.insuranceOwed = self:insuranceOwed() + short end
    self.diag:event('reset_repair', string.format('%.1f uninsured damage, %d (%d owed)', uninsured, cost, short))
    self:showFlash('cancelled', 'REPAIRED: ' .. dollars(cost), 'For damage that wasn\'t a crash.'
      .. (cost < full and (' Resets charge at most ' .. dollars(M.resetCap(value or pricing.DEFAULT_CAR_PRICE)) .. ' per ' .. math.floor(M.RESET_CAP_SECONDS / 60) .. ' minutes, so the rest is free.') or '')
      .. (short > 0 and (' ' .. dollars(short) .. ' is owed from your next deliveries.') or ''))
    self:autoSaveSoon('your repair')
  end

  -- A trailer, dolly or another vehicle hitched to the truck or its rig (trailers.lua couplerChanged): the coupling
  -- jolts the truck and its fifth wheel takes the trailer's weight, so it settles for HITCH_SETTLE_SECONDS, keeping
  -- the damage it had. Only hitching: a trailer torn off in a crash must not hide the crash.
  function c:attachHitchJolt()
    if self.startSettle then self:startSettle(true, M.HITCH_SETTLE_SECONDS) end
    self.crashWindow = nil
  end

  -- Called every tick before watchResets: keeps self.creep ({ id, damage }), the slow damage with no impact that
  -- vehicleDamage leaves out. A lower reading (a reset, a repair) or another car starts it again from nothing.
  function c:watchCreep()
    local owned = self.ownedParts
    local raw = self.garage and self.garage:inspect()
    if not raw or not owned or raw.id ~= owned.id or self.hire or self.onFoot then
      self.creepWindow = nil
      return
    end
    local now, window = self.clock or 0, self.creepWindow
    if not window or window.id ~= raw.id or raw.damage < window.last then
      self.creepWindow = { id = raw.id, last = raw.damage, readings = { { at = now, damage = raw.damage, speed = raw.speed } } }
      self.creep = nil
      return
    end
    local kept, lowest, impact = {}, raw.damage, raw.speed == nil
    local slow, fast = raw.speed, raw.speed
    for _, r in ipairs(window.readings) do
      if now - r.at <= M.CREEP_SECONDS then
        kept[#kept + 1] = r
        lowest = math.min(lowest, r.damage)
        if raw.speed ~= nil and r.speed ~= nil and now - r.at <= M.IMPACT_SECONDS then
          slow, fast = math.min(slow, r.speed), math.max(fast, r.speed)
        end
      end
    end
    if raw.speed ~= nil and fast - slow >= M.IMPACT_SPEED then window.impactAt = now end
    impact = impact or (window.impactAt ~= nil and now - window.impactAt <= M.CREEP_SECONDS)
    kept[#kept + 1] = { at = now, damage = raw.damage, speed = raw.speed }
    window.readings = kept
    local rise = raw.damage - window.last
    window.last = raw.damage
    if rise > 0 and (impact or raw.damage - lowest >= M.CREEP_DAMAGE) then self.hitAt = now end
    if rise <= 0 or impact or raw.damage - lowest >= M.CREEP_DAMAGE then return end
    local creep = self.creep and self.creep.id == raw.id and self.creep or { id = raw.id, damage = 0, logged = 0 }
    creep.damage = creep.damage + rise
    self.creep = creep
    if creep.damage - creep.logged >= M.CREEP_LOG_STEP then
      creep.logged = creep.damage
      self.diag:event('damage_creep', string.format('%.0f slow damage with no hit not billed, %s', creep.damage, tostring(owned.model)))
    end
  end

  -- kind 'none' is a crash with no points left: its damage is kept apart (self.uncovered), not insured. load is the
  -- job of a 'job' crash: its damage is kept (insured.job) until it is repaired, for an abandon (unrepairedJob).
  local function addInsured(self, id, amount, cap, kind, load)
    if amount <= 0 or not self:repairCovered() then return end
    if kind == 'none' then
      local held = self.uncovered and self.uncovered.id == id and self.uncovered.damage or 0
      self.uncovered = { id = id, damage = math.min(cap, held + amount) }
      return
    end
    local held = self.insured and self.insured.id == id and self.insured or nil
    local damage = math.min(cap, self:insuredFor(id) + amount)
    local own = (held and held.own or 0) + (kind == 'own' and amount or 0)
    local jobLoad, job = held and held.jobLoad, held and held.job or 0
    if kind == 'job' and load then
      if jobLoad ~= load then jobLoad, job = load, 0 end
      job = job + amount
    end
    self.insured = { id = id, damage = damage, own = math.min(damage, own), jobLoad = jobLoad, job = jobLoad and math.min(damage, job) or nil }
  end

  -- Called every tick with the truck's bill (vehicleDamage, self.rawDamage): keeps the last CRASH_SECONDS of it, and
  -- while a crash is being insured (self.insuring), what goes on the bill is insured.
  function c:watchInsured(bill)
    if not bill then self.billHistory = nil; return end
    local now, history = self.clock or 0, self.billHistory
    if not history or history.id ~= bill.id then
      history = { id = bill.id, readings = {} }
      self.billHistory = history
    end
    local last = history.readings[#history.readings]
    if last and bill.damage < last.damage then history.readings, last = {}, nil end
    local insuring = self.insuring
    if insuring and (insuring.id ~= bill.id or now > insuring.untilAt) then self.insuring, insuring = nil, nil end
    if insuring and last and bill.damage > last.damage then addInsured(self, bill.id, bill.damage - last.damage, bill.damage, insuring.kind, insuring.load) end
    local kept = {}
    for _, r in ipairs(history.readings) do if now - r.at <= M.CRASH_SECONDS then kept[#kept + 1] = r end end
    kept[#kept + 1] = { at = now, damage = bill.damage }
    history.readings = kept
  end

  -- A crash was found: what went on the bill in the last CRASH_SECONDS is insured, and so is what goes on it until
  -- untilAt. Within a crash already being insured, it just goes on longer.
  -- kind is the crash's cover: 'job' (of load), 'own' (with no job on) or 'none' (no points left: not insured).
  function c:insureCrash(id, untilAt, kind, load)
    local insuring, history = self.insuring, self.billHistory
    if self.insurePartLines and not (insuring and insuring.id == id) then self:insurePartLines(id, (self.clock or 0) - M.CRASH_SECONDS, kind, load) end
    if not (insuring and insuring.id == id) and history and history.id == id and #history.readings > 0 then
      local lowest, now = math.huge, history.readings[#history.readings].damage
      for _, r in ipairs(history.readings) do lowest = math.min(lowest, r.damage) end
      addInsured(self, id, now - lowest, now, kind, load)
    end
    if insuring and insuring.id == id then kind, load = insuring.kind, insuring.load end
    self.insuring = { id = id, untilAt = math.max(untilAt, insuring and insuring.id == id and insuring.untilAt or 0), kind = kind, load = load }
  end

  -- Called every tick with the truck's damage reading (as vehicleDamage gives it, with its speed): counts a crash
  -- when the damage rose by CRASH_DAMAGE or more within the last CRASH_SECONDS and the truck took an impact in that
  -- time. The readings of that window are kept; after a crash, or a lower reading (a reset, a repair, a new car), it
  -- starts again from the reading now. A hit within INCIDENT_SECONDS of the last crash's last hit is part of it.
  -- When the game gives no speed, any sudden hit counts, as before.
  function c:watchCrashes(raw)
    local owned = self.ownedParts
    if not raw or not owned or raw.id ~= owned.id or self.hire or self.onFoot or self.ourRespawn
        or self.insurancePending or self.pendingParts or self.pendingCar or not self:repairCovered() then
      self.crashWindow = nil
      return
    end
    local now = self.clock or 0
    local window = self.crashWindow
    if not window or window.id ~= raw.id then
      self.crashWindow = { id = raw.id, readings = { { at = now, damage = raw.damage, speed = raw.speed } } }
      return
    end
    local keep = math.max(M.CRASH_SECONDS, M.IMPACT_SECONDS)
    local kept, lowest = {}, raw.damage
    for _, r in ipairs(window.readings) do
      if now - r.at <= keep then
        kept[#kept + 1] = r
        if now - r.at <= M.CRASH_SECONDS then lowest = math.min(lowest, r.damage) end
      end
    end
    local last = window.readings[#window.readings]
    -- A lower reading (a reset, a repair) ends any crash going on: the next hit is a new one.
    if last and raw.damage < last.damage then kept, lowest, window.incidentUntil = {}, raw.damage, nil end
    kept[#kept + 1] = { at = now, damage = raw.damage, speed = raw.speed }
    window.readings = kept
    -- An impact: the speed changed by IMPACT_SPEED within IMPACT_SECONDS. No speed known: any hit is one.
    if raw.speed ~= nil then
      local slow, fast = raw.speed, raw.speed
      for _, r in ipairs(kept) do
        if r.speed ~= nil and now - r.at <= M.IMPACT_SECONDS then slow, fast = math.min(slow, r.speed), math.max(fast, r.speed) end
      end
      if fast - slow >= M.IMPACT_SPEED then window.impactAt = now end
    end
    local hit = raw.damage - lowest
    if hit < M.CRASH_DAMAGE then return end
    local impact = raw.speed == nil or (window.impactAt ~= nil and now - window.impactAt <= M.CRASH_SECONDS)
    if not impact then
      -- Logged once a window, so a log shows damage the game gave with no crash behind it.
      if not window.noImpactLogged then
        window.noImpactLogged = true
        self.diag:event('crash_ignored', string.format('%.0f in %gs with no impact, %s', hit, M.CRASH_SECONDS, tostring(owned.model)))
      end
      return
    end
    window.readings, window.noImpactLogged = { { at = now, damage = raw.damage, speed = raw.speed } }, nil
    local same = window.incidentUntil and now <= window.incidentUntil
    window.incidentUntil = now + M.INCIDENT_SECONDS
    -- A new crash uses an insurance point; the hits of the same crash share its cover.
    if not same then window.cover = self:coverCrash(raw.id) end
    local cover = window.cover or { kind = 'none' }
    self:insureCrash(raw.id, window.incidentUntil + M.INSURE_GRACE_SECONDS, cover.kind, cover.load)
    if same then
      self.diag:event('crash_same', string.format('%.0f more in the same crash, %s', hit, tostring(owned.model)))
      return
    end
    self:countCrash('damage', string.format('%.0f in %gs, %s', hit, M.CRASH_SECONDS, tostring(owned.model)), window.cover)
  end

  -- For the Garage tab: what crash cover costs, or nil when it doesn't apply.
  function c:crashCoverView()
    if not self:repairCovered() then return nil end
    local owned = self.ownedParts
    return { percent = percent(M.JOB_SHARE), maxPercent = percent(M.MAX_JOB_SHARE), limit = self:crashLimit(),
      points = self:insurancePoints(), maxPoints = M.POINTS_MAX,
      insured = owned and self:insuredFor(owned.id) >= pricing.REPAIR_MIN_DAMAGE or nil }
  end

  -- A job given up or lost before delivery (core dropJob): what its crashes would have taken off its pay is charged now,
  -- owed as insurance debt when short. Returns what it charged, and what of it is owed.
  function c:chargeAbandonedCrashes(load)
    if not M.ON or not load or load.contract then return 0, 0 end
    -- The job's crash damage still on the truck is no longer covered: a normal repair, at its price.
    local owned = self.ownedParts
    if owned then
      if self.uncoverJobLines then self:uncoverJobLines(owned.id, load) end
      local held = self.insured
      if held and held.id == owned.id and held.jobLoad == load then
        self.insured = { id = held.id, damage = math.max(0, held.damage - (held.job or 0)), own = held.own }
      end
    end
    -- A reloaded job's crash damage, kept by the save, is owed in full the same way.
    if self.savedClaim then self.savedClaim.job = nil end
    local cut = M.jobCut(load.pay, load.claimedCrashes or 0)
    if cut <= 0 then return 0, 0 end
    local paid = math.min(cut, self.profile.progression.balance)
    if paid > 0 then self:spend(paid, 'insurance') end
    local short = cut - paid
    if short > 0 then self.profile.progression.insuranceOwed = self:insuranceOwed() + short end
    self.diag:event('crash_abandon', string.format('%d claimed crashes, %d (%d owed)', load.claimedCrashes or 0, cut, short))
    return cut, short
  end

  -- The truck was mended (a repair or a reset), claimed on the insurance or not: the crashes of the job on board are
  -- repaired, and counted as claimed when they were (delivering or abandoning takes JOB_SHARE for those only). Nothing
  -- of the old damage is held apart any more.
  function c:crashDamageMended(claimed)
    local load = self.load
    if load and (load.crashes or 0) > 0 then
      local fresh = load.crashes - math.min(load.crashes, load.repairedCrashes or 0)
      if claimed then load.claimedCrashes = (load.claimedCrashes or 0) + fresh end
      load.repairedCrashes = load.crashes
    end
    self.insured, self.ownLimit, self.excessSeen, self.uncovered, self.savedClaim = nil, nil, nil, nil, nil
  end

  -- A delivery's pay after its crashes, and a line for the delivery message ('' when none).
  function c:payAfterCrashes(load)
    local cut = self:crashCut(load)
    if cut <= 0 then return load.pay, '' end
    local n = M.cutCrashes(load)
    return math.max(0, load.pay - cut), ' Insurance took ' .. dollars(cut) .. ' for ' .. n .. (n == 1 and ' crash.' or ' crashes.')
  end
end

return M
