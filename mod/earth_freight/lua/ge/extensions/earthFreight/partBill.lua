-- The repair bill by part, as in the game's own career (stickman and MadMerick, 30 Dec: "you could have a totally
-- wrecked truck still keep taking damage points forever"). Once a part of the player's truck is broken, bent past a
-- threshold or has failed, it goes on the bill once, at its own price (its jbeam value, a mod's fixed price, or the
-- garage's flat price when it has none). Hitting it again adds nothing. The vehicle side (lua/vehicle/earthFreight/
-- partProbe.lua, built on Hobo's probe in pull request 575) says which parts are damaged, about once a second.
--
-- The rest of the mod still counts a truck's damage in points (owed repairs, saves, the fleet, insurance): the bill is
-- turned into the points that price to it (pricing.repairCost), so a reset, a tow, a save or a crash's cover all work
-- as before, only priced by part. Crashes are still found from the game's damage reading (crashCover.lua).
-- When the game gives no part data (or never answers), the truck is priced by points as before.
local pricing = require('earthFreight/pricing')
local modPrices = require('earthFreight/modPrices')
local M = {}

M.ON = true
M.POLL_SECONDS = 1
-- No answer from the vehicle in this long: price this truck by points.
M.TIMEOUT_SECONDS = 6
-- A drop in the game's damage reading bigger than this mends the truck (a reset, a repair, a respawn), when it leaves
-- at most MEND_LEFT of what the truck had: a reset or a repair takes it to nothing or near it. A small dip in the
-- reading, as while the terrain or physics reload, is not a mend, and keeps the bill and its crash marks (Hobo, 1 Jan:
-- a $500 crash repair charged $3,900 after the crash's parts came back as other damage).
M.MEND_DROP = 1
M.MEND_LEFT = 0.25
-- A part bent or broken with no hit in the last HIT_SECONDS (crashCover's watchCreep) was bent by the truck flexing,
-- as an exhaust stack does while a heavy rig reverses: it is never billed, until the truck is mended (Hobo, 31 Dec:
-- three exhaust parts billed $2,200 with no crash). A failure, such as a flat tyre, is always billed.
M.HIT_SECONDS = 3

-- Parts that are never billed: the car's base, paint, the driver and settings with nothing to replace. A failure
-- (a flat tyre on a wheel's data part) is always billed.
function M.excluded(row)
  if type(row) ~= 'table' then return true end
  if row.why == 'flat' or row.why == 'failed' or row.why == 'leaking' then return false end
  local id = type(row.id) == 'string' and row.id:lower() or ''
  local name = type(row.name) == 'string' and row.name:lower() or ''
  return row.helper == true or id:find('wheel_?data') ~= nil or id:find('occupant') ~= nil or name:find('occupant') ~= nil
    or id:find('_driver$') ~= nil or id:find('driver_model') ~= nil or id == 'driver' or name == 'driver'
    or id:find('_paint_design') ~= nil or id:find('_paint_selection') ~= nil or id:find('_config_only') ~= nil
    or id:find('_cosmetic_metadata') ~= nil
end

-- Tags a part line with a crash's cover (crashCover.lua): kind 'job' (load is the job), 'own' or 'none'.
function M.tag(line, kind, load)
  if kind == 'none' then line.uncovered = true; return end
  line.insured = kind or true
  if kind == 'job' then line.load = load end
end

-- What replacing a part costs, in whole dollars.
function M.price(row)
  local value = modPrices.part(row.id, tonumber(row.value))
  if type(value) ~= 'number' or value ~= value or value <= 0 or value == math.huge then value = pricing.DEFAULT_PART_PRICE end
  return math.floor(value + 0.5)
end

-- A part's name as the player sees it.
function M.name(row, path)
  local name = type(row.name) == 'string' and row.name or nil
  if name and (name:find('{{', 1, true) or name:find('^ui%.') or name:match('^%s*$')) then name = nil end
  if name then return name end
  local key = tostring(row.id or path or 'part'):match('([^/]+)$') or 'part'
  return (key:gsub('_', ' '):gsub('^%l', string.upper))
end

-- The points that price to dollars on a truck worth value: pricing.repairCost(points, value) = call-out + dollars.
function M.points(dollars, value)
  if not dollars or dollars <= 0 then return 0 end
  local rate = pricing.repairRate(value)
  if not rate or rate <= 0 then return 0 end
  return math.max(pricing.REPAIR_MIN_DAMAGE, dollars / rate)
end

function M.attach(c)
  -- Called every tick before the damage is read (workshop watchParts): asks the truck which parts are damaged, and
  -- starts the bill again when the truck is mended or another one is driven.
  function c:watchPartBill()
    if not M.ON then return end
    local owned = self.ownedParts
    local raw = self.garage and self.garage:inspect()
    if not raw or not owned or raw.id ~= owned.id or self.hire or self.onFoot then return end
    local now, bill = self.clock or 0, self.partBill
    if not bill or bill.id ~= raw.id then
      bill = { id = raw.id, mode = self.garage.probeParts and 'pending' or 'points', since = now, lines = {}, total = 0,
        raw = raw.damage, serial = self.partSerial or 0, flexed = {}, fees = {} }
      bill.from = bill.serial + 1
      self.partBill = bill
    end
    if raw.damage < bill.raw - M.MEND_DROP and raw.damage <= bill.raw * M.MEND_LEFT then
      -- Mended: answers asked before now describe the old damage.
      bill.lines, bill.total, bill.from, bill.flexed, bill.fees = {}, 0, (self.partSerial or 0) + 1, {}, {}
    end
    bill.raw = raw.damage
    if bill.mode == 'pending' and now - bill.since > M.TIMEOUT_SECONDS then
      bill.mode = 'points'
      self.diag:event('parts_unavailable', 'no answer, priced by damage points', 'W')
    end
    if bill.mode ~= 'points' and (not bill.polledAt or now - bill.polledAt >= M.POLL_SECONDS) then
      bill.polledAt = now
      self.partSerial = (self.partSerial or 0) + 1
      local ok = self.garage:probeParts(raw.id, self.partSerial)
      if not ok and bill.mode == 'pending' then bill.mode = 'points' end
    end
  end

  -- The truck's answer: the parts damaged now.
  function c:partsReading(serial, vehicleId, reading)
    local bill = self.partBill
    if not bill or bill.id ~= vehicleId or type(serial) ~= 'number' or serial < bill.from or type(reading) ~= 'table' then return end
    if not reading.valid then
      if bill.mode == 'pending' then
        bill.mode = 'points'
        self.diag:event('parts_unavailable', tostring(reading.reason) .. ', priced by damage points', 'W')
      end
      return
    end
    if bill.mode == 'points' then return end
    bill.mode = 'parts'
    -- Settling after a spawn, a reset or a hitch: what it shows is how it stands, not damage.
    if self.settleUntil and (self.clock or 0) < self.settleUntil then return end
    local now = self.clock or 0
    -- A crash's part is insured as 'job' or 'own' (no job on), as the crash was (crashCover.lua).
    local insuring = self.insuring and self.insuring.id == vehicleId and now <= self.insuring.untilAt and self.insuring or nil
    local hit = self.hitAt ~= nil and now - self.hitAt <= M.HIT_SECONDS
    for path, row in pairs(type(reading.parts) == 'table' and reading.parts or {}) do
      local bent = row.why == 'bent' or row.why == 'broken'
      if not bill.lines[path] and not bill.flexed[path] and not M.excluded(row) and bent and not hit and not insuring then
        bill.flexed[path] = true
        self.diag:event('part_flex_ignored', string.format('%s %s with no hit, not billed', M.name(row, path), tostring(row.why)))
      elseif not bill.lines[path] and not bill.flexed[path] and not M.excluded(row) then
        local line = { name = M.name(row, path), price = M.price(row), why = row.why, at = now }
        if insuring then M.tag(line, insuring.kind, insuring.load) end
        bill.lines[path] = line
        bill.total = bill.total + line.price
        self.diag:event('part_damaged', string.format('%s %s $%d%s', line.name, tostring(row.why), line.price, insuring and ' (crash)' or ''))
      end
    end
  end

  -- A crash insures the parts that went on the bill since since (crashCover insureCrash), or all of them (a reset
  -- while moving), as kind: 'job' (of load) or 'own' (no job on); 'none', a crash with no points, leaves them
  -- uninsured but charged in full by a reset.
  function c:insurePartLines(vehicleId, since, kind, load)
    local bill = self.partBill
    if not bill or bill.id ~= vehicleId then return end
    for _, line in pairs(bill.lines) do
      if not line.insured and not line.uncovered and (since == nil or (line.at or 0) >= since) then M.tag(line, kind, load) end
    end
  end

  -- An abandoned job's crash parts still on the truck: no longer insured, a normal repair.
  function c:uncoverJobLines(vehicleId, load)
    local bill = self.partBill
    if not bill or bill.id ~= vehicleId then return end
    for _, line in pairs(bill.lines) do
      if line.insured == 'job' and line.load == load then line.insured, line.load = nil, nil end
    end
  end

  -- What the parts of crashes with no points left cost, in dollars; nil when the truck is priced by points.
  function c:partUncoveredPrice(vehicleId)
    local bill = self.partBill
    if not M.ON or not bill or bill.id ~= vehicleId or bill.mode == 'points' then return nil end
    local total = 0
    for _, line in pairs(bill.lines) do if line.uncovered then total = total + line.price end end
    return total
  end

  -- What the parts insured by a job's crashes cost, in dollars; nil when the truck is priced by points.
  function c:partJobPrice(vehicleId)
    local bill = self.partBill
    if not M.ON or not bill or bill.id ~= vehicleId or bill.mode == 'points' then return nil end
    local job = 0
    for _, line in pairs(bill.lines) do if line.insured and line.insured ~= 'own' then job = job + line.price end end
    return job
  end

  -- What the parts insured by crashes with no job on cost, in dollars; nil when the truck is priced by points.
  function c:partOwnPrice(vehicleId)
    local bill = self.partBill
    if not M.ON or not bill or bill.id ~= vehicleId or bill.mode == 'points' then return nil end
    local own = 0
    for _, line in pairs(bill.lines) do if line.insured == 'own' then own = own + line.price end end
    return own
  end

  -- What the crashes insure of the truck's bill, as points; nil when it is priced by points.
  function c:partInsuredPoints(vehicleId, value)
    local bill = self.partBill
    if not M.ON or not bill or bill.id ~= vehicleId or bill.mode == 'points' then return nil end
    local insured = 0
    for _, line in pairs(bill.lines) do if line.insured then insured = insured + line.price end end
    return M.points(insured, value)
  end

  -- A crash fee of the truck since it was last mended, for the receipt: { text, price }.
  function c:noteCrashFee(vehicleId, text, price)
    local bill = self.partBill
    if not bill or bill.id ~= vehicleId then return end
    bill.fees[#bill.fees + 1] = { text = text, price = price }
  end

  -- The bill of the truck with this id, priced by part, as points (M.points); nil when it is priced by points.
  function c:partBillPoints(vehicleId, value)
    local bill = self.partBill
    if not M.ON or not bill or bill.id ~= vehicleId or bill.mode == 'points' then return nil end
    return M.points(bill.total, value)
  end

  -- For the Garage tab: the parts on the bill now, the ones to pay for first, dearest first, or nil.
  function c:partBillView()
    local bill, owned = self.partBill, self.ownedParts
    if not bill or not owned or bill.id ~= owned.id or bill.mode ~= 'parts' or bill.total <= 0 then return nil end
    local list = {}
    -- Priced for paying in full (workshop.lua), no part is the insurance's.
    local full = self.pricingInFull
    for _, line in pairs(bill.lines) do
      local insured = not full and line.insured
      list[#list + 1] = { name = line.name, price = line.price, insured = insured and true or nil, own = insured == 'own' or nil }
    end
    table.sort(list, function(a, b)
      if (a.insured or false) ~= (b.insured or false) then return not a.insured end
      if a.price ~= b.price then return a.price > b.price end
      return a.name < b.name
    end)
    return list
  end

  -- The crash fees of the truck since it was last mended, or nil.
  function c:crashFeesView()
    local bill, owned = self.partBill, self.ownedParts
    if not bill or not owned or bill.id ~= owned.id or not bill.fees or #bill.fees == 0 then return nil end
    return bill.fees
  end
end

return M
