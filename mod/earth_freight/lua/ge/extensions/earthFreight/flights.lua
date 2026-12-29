-- The Heli tab's side of the controller: hiring the EF-2 Waler, the EF-3 Jahash or the EF-4 rocket to see the world, the signal beacons
-- picked up from it, and getting the player back in their car. attach(c) adds these methods to a
-- controller made by core.new; they share its state. Nothing about a hire is saved: Save waits
-- until the player is back in their car. A beacon found is kept like money, by the next Save.
-- The helicopter takes the car's place where it stands, as a new car from the vehicle selector
-- would; Back to my car brings the car back there, with its job, fuel, parts and damage, and
-- Earth teleports the helicopter back first when it is far away.
local location = require('earthFreight/location')
local pricing = require('earthFreight/pricing')
local heli = require('earthFreight/heli')
local beacons = require('earthFreight/beacons')
local places = require('earthFreight/places')
local jobs = require('earthFreight/jobs')
local trialRuns = require('earthFreight/trialRuns')
local distanceUnits = require('earthFreight/distanceUnits')
local kelpie = require('earthFreight/kelpie')
local M = {}

local dollars = pricing.dollars
-- Sightseeing: a free Moonhawk takes the car's place, the same way a hired helicopter does, and
-- Return to your job brings the car back. It is a hire with sightseeing = true: no fee, no
-- beacons and no crash bill. The game is saved first, so nothing can be lost while away.
M.SIGHTSEEING = { model = 'moonhawk', key = 'earth_freight_sightseeing',
  config = 'vehicles/moonhawk/earth_freight_sightseeing.pc', name = 'Moonhawk Sightseeing' }

function M.attach(c)
  -- The race car is a hire too (trialRuns.lua).
  trialRuns.attach(c)
  -- And the Kelpie, which comes out beside the truck instead of in its place (kelpie.lua).
  kelpie.attach(c)
  -- The hire is one shipped with this mod (heli.HIRE: the Waler), or nil for the Bell 407.
  function c:shippedHire() return heli.HIRE end
  function c:flyingTruck() return self:shippedHire() == heli.FLYING_TRUCK end
  -- What the player hires, in words: 'Waler', or 'helicopter' for the Bell 407; 'Jahash' when which is 'plane', 'Rocket' when it is 'rocket'.
  function c:craftName(which)
    if self.hire and not self.hire.sightseeing and not self.hire.trial then return self.hire.craft or 'helicopter' end
    if which == 'plane' then return heli.JAHASH.name end
    if which == 'rocket' then return heli.ROCKET.name end
    if which == 'bike' then return heli.MERICK500.name end
    local shipped = self:shippedHire()
    return shipped and shipped.name or 'helicopter'
  end

  -- The yard's name on the HUD for hired-vehicle messages.
  function c:heliTab()
    return "Mad Merick's Prototype Yard"
  end

  -- The Bell 407 config to hire, looked up once in the game's list; nil without the mod. The Waler ships with this one.
  function c:heliConfig(which)
    if which == 'plane' then return heli.JAHASH end
    if which == 'rocket' then return heli.ROCKET end
    if which == 'bike' then return heli.MERICK500 end
    if self:shippedHire() then return self:shippedHire() end
    if self.heliFound == nil and self.garage and self.garage.configs then
      local list = self.garage:configs()
      if #list > 0 then self.heliFound = heli.findHeli(list) or false end
    end
    return self.heliFound or nil
  end

  -- Why a helicopter (or the Jahash, the rocket or the Merick 500, when which is 'plane', 'rocket' or 'bike') cannot be hired now, or nil when it can.
  function c:hireProblem(which)
    if not self.profile or self.error or self.state ~= 'READY' or not self.arrived or not self.garage or not self.aircraft then
      return 'Heli flights are unavailable right now.'
    end
    if not self:heliConfig(which) then return 'Install the ' .. heli.MOD_NAME .. ' mod to hire a helicopter.' end
    if self.hire then return self.hire.trial and self:awayText() or self.hire.sightseeing and 'Return to your job first.' or 'You already have a ' .. self:craftName() .. '.' end
    local problem = self:testedProblem(which, self:craftName(which)) or self:leaveCarProblem('test the ' .. self:craftName(which))
    if problem then return problem end
    if not self:canAfford(heli.HIRE_FEE) then
      return 'Not enough money. A test costs ' .. dollars(heli.HIRE_FEE) .. ': you need '
        .. dollars(heli.HIRE_FEE - self.profile.progression.balance) .. ' more.'
    end
    return nil
  end

  -- Whether this prototype was tested today: each can be tested once a day (heli.HIRE_FEE).
  function c:testedToday(which)
    local tests = self.profile and self.profile.prototypeTests
    return type(tests) == 'table' and tests[heli.testKey(which)] == heli.today(self.now())
  end

  function c:testedProblem(which, name)
    if not self:testedToday(which) then return nil end
    return 'You have tested the ' .. name .. ' today. Each prototype can be tested once a day: test it again tomorrow.'
  end

  -- What a test that has just ended pays: TEST_PAY once it ran TEST_SECONDS without a crash, paid into the career here.
  -- Returns the words for the flash.
  function c:payTest(h)
    if not h or not h.test then return '' end
    if h.crashed then return ' A crashed test pays nothing.' end
    if self.clock - h.at < heli.TEST_SECONDS then
      return ' The test was shorter than ' .. math.floor(heli.TEST_SECONDS / 60) .. ' minutes, so it paid nothing.'
    end
    self:addMoney(heli.TEST_PAY)
    self.diag:event('prototype_test_paid', tostring(h.test))
    return ' Thanks for testing the ' .. tostring(h.craft or h.name) .. ': you were paid ' .. dollars(heli.TEST_PAY) .. '.'
  end

  -- How long until a test running now has earned its pay, in seconds (0 once it has), or nil when it pays nothing.
  function c:testLeft(h)
    if not h or not h.test or h.crashed then return nil end
    return math.max(0, heli.TEST_SECONDS - (self.clock - h.at))
  end

  -- Marks a test as taken today, or (done false, when the prototype never turned up) gives the day back.
  function c:markTested(which, done)
    if not self.profile then return end
    local tests = type(self.profile.prototypeTests) == 'table' and self.profile.prototypeTests or {}
    tests[heli.testKey(which)] = done ~= false and heli.today(self.now()) or nil
    self.profile.prototypeTests = next(tests) and tests or nil
  end

  -- Why the player cannot leave their car for a helicopter or the sightseeing car, or nil.
  function c:leaveCarProblem(doing)
    if self.stranded then return 'You teleported without paying for a relocation. Pay in the pop-up, or go back first.' end
    if self.booking then return 'Teleport to your relocation booking, or cancel it, first.' end
    if self.vipRun then return 'Drop your VIP off first.' end
    if self.pendingParts or self.pendingCar or self.pendingTrailerParts or self.pendingTrailer then return 'Settle your garage bill first.' end
    if self.insurancePending then return 'Wait for your car to reach the road first.' end
    if self.trailerOut then return 'Store your trailer on the Garage tab first.' end
    local vehicle = self.lastSample and self.lastSample.valid and self.lastSample.vehicle
    if not self.ownedParts or not vehicle or vehicle.id ~= self.ownedParts.id then return 'Get in your own car first.' end
    if not self.odometer:stopped() then return 'Stop the car to ' .. doing .. '.' end
    return nil
  end

  -- Why Go sightseeing is off, or nil when it is on.
  function c:sightseeingProblem()
    if not self.profile or self.error or self.state ~= 'READY' or not self.arrived or not self.garage then
      return 'Sightseeing is unavailable right now.'
    end
    if self.hire then return self.hire.trial and self:awayText() or self.hire.sightseeing and 'You are already sightseeing.' or 'Press Back to my car on the ' .. self:heliTab() .. ' first.' end
    return self:leaveCarProblem('go sightseeing')
  end

  -- Go sightseeing: saves the game, then the Moonhawk takes the car's place where it stands. The car,
  -- its job, fuel and damage wait for Return to your job.
  function c:goSightseeing()
    local problem = self:sightseeingProblem()
    if problem then self.sightseeingFeedback = problem; return false end
    if not self:manualSave() then
      self.sightseeingFeedback = 'Could not save your game, so you have not left. ' .. tostring(self.feedback or '')
      return false
    end
    if self.endMaydayRun then self:endMaydayRun('heli') end
    local car, owned = M.SIGHTSEEING, self.ownedParts
    self.hire = { sightseeing = true, stage = 'spawning', at = self.clock, model = car.model, name = car.name, carModel = owned.model,
      spot = location.copy(self.lastSample), carDamage = self:carDamageNow(),
      fuel = self.fuel and self.fuel.vehicleId == owned.id and self.fuel.litres or nil, airborne = 0, rolls = 0 }
    self.appliedWeight, self.tankReading, self.ourRespawn = nil, nil, true
    local ok, why, detail = self.garage:spawnConfig(car.model, car.config)
    if not ok then
      self.hire, self.ourRespawn = nil, nil
      self:applyWeight(true)
      self.sightseeingFeedback = 'Could not bring out the sightseeing car. Your game is saved; try again.'
      self.diag:event('sightseeing_failed', tostring(why) .. (detail and (': ' .. detail) or ''), 'E')
      return false
    end
    self.quote, self.lastDamage, self.sightseeingFeedback = nil, nil, nil
    self.diag:event('sightseeing_started', '')
    return true
  end

  -- Return to your job: no confirming, as nothing is lost. Earth teleports the Moonhawk back to the
  -- car first when it is far away.
  function c:returnToJob()
    if not self.hire or not self.hire.sightseeing then return false end
    -- Robbing as the admin robber: Return calls it off.
    if self.hire.admin and self.adminDrive then return self:adminStop() end
    return self:backToCar(false)
  end

  -- What the player is told when a career button is pressed while away from their car.
  function c:awayText()
    if self.hire and self.hire.trial then return 'You are in the race car. Press Back to my car on the Time Trials tab first.' end
    if self.hire and self.hire.sightseeing then return 'You are sightseeing. Press Return to your job first.' end
    if self.hire and self.hire.kelpie then return 'You have the Kelpie out. Press Back to my car on the ' .. self:heliTab() .. ' first.' end
    return 'You are flying a hired ' .. self:craftName() .. '. Press Back to my car on the ' .. self:heliTab() .. ' first.'
  end

  -- Hire helicopter: the first press asks to confirm. The helicopter takes the car's place where it
  -- stands; the car, its job and its fuel wait for Back to my car. which = 'plane' hires the Jahash instead, 'rocket' the rocket, 'bike' the Merick 500.
  function c:hireHeli(which)
    which = (which == 'plane' or which == 'rocket' or which == 'bike') and which or 'heli'
    local problem = self:hireProblem(which)
    if problem then
      self.heliArmed, self.heliFeedback = false, problem
      return false
    end
    if self.heliArmed ~= which then
      self.heliArmed = which
      self.heliFeedback = 'Press Confirm test: testing the ' .. self:craftName(which) .. ' is free. Test it for at least '
        .. math.floor(heli.TEST_SECONDS / 60) .. ' minutes, then press Back to my car, and you are paid ' .. dollars(heli.TEST_PAY)
        .. '. Each prototype can be tested once a day.'
        .. ' Your car waits here' .. (self.load and ' with its job' or '') .. '.'
        .. (which == 'plane' and ' It takes off from where your car stands: park at the start of about ' .. distanceUnits.metres(heli.RUNWAY_METRES)
          .. ' of straight, clear road first, facing along it.' or '')
        .. (which == 'rocket' and ' It stands up where your car is: park with at least ' .. distanceUnits.metres(heli.CLEAR_METRES)
          .. ' of flat, open ground all round first.' or '')
      return false
    end
    self.heliArmed = false
    if self.endMaydayRun then self:endMaydayRun('heli') end
    local config, owned = self:heliConfig(which), self.ownedParts
    self.hire = { stage = 'spawning', at = self.clock, model = config.model, name = config.name, carModel = owned.model,
      spot = location.copy(self.lastSample), carDamage = self:carDamageNow(),
      fuel = self.fuel and self.fuel.vehicleId == owned.id and self.fuel.litres or nil, airborne = 0, rolls = 0,
      truck = config == heli.FLYING_TRUCK or nil, packhorse = config == heli.PACKHORSE or nil, plane = config == heli.JAHASH or nil,
      rocket = config == heli.ROCKET or nil, bike = config == heli.MERICK500 or nil,
      craft = (config == heli.FLYING_TRUCK or config == heli.PACKHORSE or config == heli.JAHASH or config == heli.ROCKET
        or config == heli.MERICK500) and config.name or nil, test = which }
    -- The car's weight and tank reading go with it.
    self.appliedWeight, self.tankReading, self.ourRespawn = nil, nil, true
    local ok, why, detail = self.garage:spawnConfig(config.model, config.config)
    if not ok then
      self.hire, self.ourRespawn = nil, nil
      self:applyWeight(true)
      self.heliFeedback = 'Could not bring the ' .. self:craftName(which) .. ' out. You have not been charged.'
      self.diag:event('heli_failed', tostring(why) .. (detail and (': ' .. detail) or ''), 'E')
      return false
    end
    if heli.HIRE_FEE > 0 then self:spend(heli.HIRE_FEE, 'heli') end
    self:markTested(which)
    self.quote, self.lastDamage, self.heliFeedback = nil, nil, nil
    self.diag:event('heli_hired', tostring(config.model) .. '/' .. tostring(config.key))
    return true
  end

  -- How far the hired craft is off the ground, or nil when unknown. In a rocket nothing felt below means very high.
  function c:hireHeight()
    local height, rocket = self.aircraft and self.aircraft:height(), self.hire and self.hire.rocket
    if height and self.hire then self.hire.felt = true end
    return height and math.max(0, height - (rocket and heli.STANDS or 0)) or nil
  end

  -- Whether the hired craft is more than this many metres up. With nothing felt below it is very high, unless the ground
  -- has never been felt on this hire: then the game can't say, and it counts as down.
  function c:hireAbove(metres)
    local h = self.hire
    if not h or h.sightseeing then return false end
    local height = self:hireHeight()
    if height then return height > metres end
    return h.rocket or h.felt or false
  end

  -- Whether the player is up in a rocket they took from the game's vehicle selector, not from its Hire button.
  function c:unhiredRocketUp()
    if not (self.pendingCar and self.lastSample and self.lastSample.vehicle and self.lastSample.vehicle.model == heli.ROCKET.model) then return false end
    local height = self.aircraft and self.aircraft:height()
    return not height or height > heli.STANDS + 3 or (tonumber(self.lastSample.speed) or 0) > 1
  end

  -- Called every tick while flying: counts the time spent at least MIN_HEIGHT up, and every
  -- FIND_SECONDS of it may pick up a beacon, unless one is waiting or on board already.
  function c:watchBeacons()
    local h = self.hire
    local dt = self.clock - (h.watchedAt or self.clock)
    h.watchedAt = self.clock
    local height = self:hireHeight() or (h.rocket and math.huge)
    if not height or height < beacons.MIN_HEIGHT then return end
    h.airborne = h.airborne + dt
    if h.airborne < (h.rolls + 1) * beacons.FIND_SECONDS then return end
    h.rolls = h.rolls + 1
    -- Beacons are off (beacons.ON): the time up still counts, for coming back down, but none turns up.
    if not beacons.ON then return end
    if self.beacon or (self.load and self.load.beacon) then return end
    if self.random() >= beacons.FIND_CHANCE then return end
    local found = beacons.find(self.lastSample, h.spot, self.random, self.lastBeaconLine)
    if not found then
      self.diag:event('beacon_out_of_reach', '')
      return
    end
    self.beacon, self.lastBeaconLine = found, found.line
    local text = 'You just received signal beacon coordinates for a "don\'t ask questions" job. ' .. dollars(beacons.PAY)
      .. ', no weight, no questions. Check the job board: it is on the Jobs page. It goes quiet in 1 hour.'
    self:showFlash('delivered', 'SIGNAL BEACON PICKED UP', text)
    if self.trigger then pcall(self.trigger, 'EarthFreightBeacon', { title = 'SIGNAL BEACON PICKED UP', text = text }) end
    self.diag:event('beacon_found', string.format('%.5f,%.5f -> %.5f,%.5f', found.pickup.latitude, found.pickup.longitude,
      found.drop.latitude, found.drop.longitude))
  end

  -- A crash ends the hire: it costs the crash fee (or all the money, if less),
  -- and the player is put back in their car.
  function c:heliCrashed(new, damage)
    local h = self.hire
    h.crashed = true
    local fee = math.min(heli.CRASH_FEE, self.profile.progression.balance)
    if fee > 0 then self:spend(fee, 'heli_crash') end
    self.diag:event('heli_crashed', string.format('%d, new damage %.0f of %.0f', fee, new, damage))
    self:showFlash('cancelled', self:craftName():upper() .. ' CRASHED', 'The insurance cost ' .. dollars(fee) .. ' and your hire is over.'
      .. ' Taking you back to your car.')
    self:backToCar(true)
  end

  -- Back to my car: the first press asks to confirm. Near the car, landed, the car takes the
  -- helicopter's place; farther away, Earth teleports the helicopter back first. forced is a crash,
  -- which goes back without asking and, with no teleport, swaps where the helicopter lies.
  function c:backToCar(forced)
    local h = self.hire
    if h and h.kelpie then return self:kelpieBack(forced) end
    if not h or h.stage == 'spawning' or h.stage == 'swapping' then return false end
    if h.stage == 'teleporting' and not forced then
      self:awayFeedback('Teleporting back to your car. The terrain takes a few seconds to load.')
      return false
    end
    if not forced and not h.sightseeing and not self.backArmed then
      self.backArmed = true
      local left = self:testLeft(h)
      self.heliFeedback = 'Press Confirm: the ' .. self:craftName() .. ' goes back and your test ends. You can test it again tomorrow.'
        .. (left and left > 0 and ' Test it for ' .. math.ceil(left / 60) .. ' more minutes first to be paid ' .. dollars(heli.TEST_PAY) .. '.' or '')
      return false
    end
    self.backArmed = false
    local sample = self.lastSample
    local away = sample and sample.valid and location.distance(sample, h.spot)
    -- Straight up is still near the car, so a craft that high goes back by teleport like one that is far away.
    local high = self:hireAbove(forced and heli.DOWN_METRES or heli.HIGH_METRES)
    if away and away <= heli.RETURN_METRES and not (high and self.adapter.teleport) then
      if not forced and self:hireAbove(heli.LANDED_METRES) then
        self.heliFeedback = 'Land first: your car comes back where the ' .. self:craftName() .. ' stands.'
        return false
      end
      return self:swapBack()
    end
    if self.adapter.teleport then
      local ok, why, detail = self.adapter:teleport(h.spot, 'Worldwide Trucking: your car')
      self.diag:event('heli_teleport', ok and 'requested' or (tostring(why) .. ':' .. tostring(detail or '')), ok and 'I' or 'W')
      if ok then
        h.stage, h.teleportAt, h.arrivedAt, h.fromHigh = 'teleporting', self.clock, nil, high or h.rocket
        self:awayFeedback('Teleporting back to your car. The terrain takes a few seconds to load.')
        return true
      end
    end
    if forced then return self:swapBack() end
    if h.sightseeing then
      self.sightseeingFeedback = 'BeamNG.Earth could not teleport you. Drive back to your car' .. (away and (', '
        .. distanceUnits.metres(away) .. ' ' .. (location.compassPoint(location.bearing(sample, h.spot)) or '')) or '')
        .. ', then press Return to your job again.'
      return false
    end
    if high and away and away <= heli.RETURN_METRES then
      self.heliFeedback = 'BeamNG.Earth could not bring you down. Land by your car, then press Back to my car again.'
      return false
    end
    self.heliFeedback = 'Fly back to your car' .. (away and (', ' .. distanceUnits.metres(away) .. ' '
      .. (location.compassPoint(location.bearing(sample, h.spot)) or '')) or '') .. ', and land within '
      .. heli.RETURN_METRES .. ' m of it. Then press Back to my car again.'
    return false
  end

  -- Feedback for the Heli tab, or for the sightseeing panel while sightseeing.
  function c:awayFeedback(text)
    if self.hire and self.hire.trial then self.trialFeedback = text
    elseif self.hire and self.hire.sightseeing then self.sightseeingFeedback = text else self.heliFeedback = text end
  end

  -- The hired vehicle is gone and the player has none: their own car is put down where the camera is, with its fuel and
  -- the damage it had, and the hire ends once it is there (the 'swapping' stage, as for Back to my car). A test ended
  -- this way pays nothing, and the prototype can be tested again today.
  function c:hireLost()
    local h, owned = self.hire, self.ownedParts
    if not owned or not self.garage or not self.garage.spawnFirst then return false end
    self.arrivingModel, self.arrivingValue = owned.model, owned.value
    self.arrivingUsed = (owned.used or owned.paid) and { value = owned.value, km = owned.km, used = owned.used } or nil
    self.appliedWeight, self.tankReading, self.ourRespawn = nil, nil, true
    local ok, why, detail = self.garage:spawnFirst(owned.model, owned.config)
    if not ok then
      self.arrivingModel, self.arrivingValue, self.arrivingUsed = nil, nil, nil
      h.goneAt = self.clock
      self.diag:event('hire_lost_failed', tostring(why) .. (detail and (': ' .. detail) or ''), 'E')
      return false
    end
    local name = h.craft or h.name or 'vehicle'
    if h.test then self:markTested(h.test, false) end
    self.fuel = h.fuel and { vehicleId = owned.id, litres = h.fuel, restore = true } or nil
    self.owedDamage, self.lastDamage, self.quote = h.carDamage or 0, nil, nil
    h.stage, h.swapAt, h.respawned, h.lost, h.test, h.goneAt = 'swapping', self.clock, nil, true, nil, nil
    self.backArmed, self.heliArmed = false, false
    self:awayFeedback(nil)
    self:showFlash('cancelled', 'BRINGING YOUR CAR BACK', 'The ' .. name .. ' is gone, so your own car is on its way, with'
      .. ' your job and fuel.' .. (h.trial and '' or h.sightseeing and '' or ' You can test it again today.'))
    self.diag:event('hire_lost', tostring(h.model), 'W')
    return true
  end

  -- The car takes the helicopter's place, with the parts, fuel and damage it had; like a reverted
  -- car it looks new, but its repair is still owed.
  function c:swapBack()
    local h, owned = self.hire, self.ownedParts
    self.arrivingModel, self.arrivingValue = owned.model, owned.value
    self.arrivingUsed = (owned.used or owned.paid) and { value = owned.value, km = owned.km, used = owned.used } or nil
    self.appliedWeight, self.tankReading, self.ourRespawn = nil, nil, true
    local ok, why, detail = self.garage:spawnConfig(owned.model, owned.config)
    if not ok then
      self.arrivingModel, self.arrivingValue, self.arrivingUsed, self.ourRespawn = nil, nil, nil, nil
      h.stage = 'flying'
      self:awayFeedback(h.sightseeing and 'Could not bring your car back. Press Return to your job again.'
        or 'Could not bring your car back. Press Back to my car again.')
      self.diag:event('heli_return_failed', tostring(why) .. (detail and (': ' .. detail) or ''), 'E')
      return false
    end
    self.fuel = h.fuel and { vehicleId = owned.id, litres = h.fuel, restore = true } or nil
    self.owedDamage, self.lastDamage, self.quote = h.carDamage or 0, nil, nil
    h.stage, h.swapAt, h.respawned = 'swapping', self.clock, nil
    self:awayFeedback(nil)
    return true
  end

  -- Called every tick before the garage: moves a hire along. The garage leaves the helicopter
  -- alone; once the car is back, it takes the car as the player's own again.
  function c:watchHire()
    local h = self.hire
    if not h then
      if self.heliArmed and self:hireProblem(self.heliArmed) then self.heliArmed = false end
      if self.kelpieArmed and self:kelpieProblem() then self.kelpieArmed = false end
      return
    end
    if h.kelpie then return self:watchKelpie() end
    local sample = self.lastSample
    local vehicle = sample and sample.valid and sample.vehicle or nil
    local model = vehicle and vehicle.model
    -- No vehicle at all: the hired one is gone. After a moment, the player's own car comes back for them.
    if not vehicle and type(sample) == 'table' and sample.reason == 'vehicle_required' then
      h.goneAt = h.goneAt or self.clock
      if self.clock - h.goneAt >= heli.LOST_SECONDS then self:hireLost() end
      return
    end
    h.goneAt = nil
    if h.stage == 'spawning' then
      -- A Time Trials swap (the race car for the bike, or back; trialRuns.lua's swapRide) waits for the new one itself.
      local arrived = model and (model ~= h.carModel or (h.respawned and model == h.model))
      if h.swapping then arrived = model and model == h.model end
      if arrived then
        h.stage, h.heliId, h.respawned = 'flying', vehicle.id, nil
        if h.swapping then
          h.swapping, h.swapFrom = nil, nil
          return
        end
        -- The admin robber's car (adminRobber.lua) says its own.
        if h.admin then return end
        -- The race car (trialRuns.lua) goes on to the track's start.
        if h.trial then
          local where = self.venueRide and 'Taking the ' .. h.name .. ' to the motocross track.'
            or ('Taking the ' .. h.name .. ' to the start.')
          self:showFlash('delivered', 'TIME TRIALS', 'Your game is saved. ' .. where .. ' Teleports are free'
            .. ' while you race. Press Back to my car on the Time Trials tab when you are done.')
          return
        end
        if h.sightseeing then
          self:showFlash('delivered', 'SIGHTSEEING', 'Your game is saved. Go anywhere you like: use the BeamNG.Earth map to'
            .. ' teleport, and Street View to look around. Nothing here costs money. Press Return to your job when you are done.')
          return
        end
        if h.truck then
          self:startFlyingTruck()
          self:showFlash('delivered', 'HOVER RHINO HIRED', 'Drive it like any truck: the accelerator, brake, steering and'
            .. ' gears work as usual, and it leans to turn. Bind Thrust up and Thrust down in Options, Controls to climb and'
            .. ' drop. Scout the towns and their jobs on Mad Merick\'s Prototype Yard.'
            .. ' Press Back to my car there when you are done.')
          return
        end
        if h.packhorse then
          self:showFlash('delivered', 'WALER HIRED', 'Press I to start the engines: they take about 20 seconds. Then W and S climb and'
            .. ' descend, A and D turn, and the arrow keys lean it. Let go and it holds still. Scout the towns and their jobs'
            .. ' on Mad Merick\'s Prototype Yard. Press Back to my car there when you are done.')
          return
        end
        if h.bike then
          self:showFlash('delivered', 'MERICK 500 HIRED', 'Ride it like any bike: W is the gas, S the brake, A and D steer and'
            .. ' the gears work as usual. Numpad 8, 2, 4 and 6 or a joystick lean the rider forward, back and to the sides, on'
            .. ' the ground and in the air. Shift+N changes the riding help. Press Back to my car on Mad Merick\'s Prototype'
            .. ' Yard when you are done.')
          return
        end
        if h.plane then
          self:showFlash('delivered', 'JAHASH HIRED', 'Press I to start the engine: it takes about 12 seconds. Press F for half flap, hold W for'
            .. ' full power, steer with A and D, and pull back with the down arrow at about 110 km/h. Let go and it flies level.'
            .. ' Land on a straight, clear road. Press Back to my car on Mad Merick\'s Prototype Yard when you are done.')
          return
        end
        if h.rocket then
          local site = self.rocketSite
          self:showFlash('delivered', 'ROCKET HIRED', site and ('Press I to light the engines, then hold W to lift off: the Arc flies you to '
            .. site.name .. ' and waits above the ground there. Hold S to set it down. N flies it by hand.'
            .. ' Press Back to my car on Mad Merick\'s Prototype Yard when you are done.')
            or ('Press I to light the engines, then hold W to climb, as far as space. Let go and it comes'
            .. ' home by itself and waits above the ground. Hold S to set it down. The arrow keys lean it.'
            .. ' Pick a landing site on Mad Merick\'s Prototype Yard to fly an arc instead.'
            .. ' Press Back to my car on Mad Merick\'s Prototype Yard when you are done.'))
          return
        end
        self:showFlash('delivered', 'HELICOPTER HIRED', 'Fly anywhere you like and scout the towns, the terrain and their'
          .. ' jobs on Mad Merick\'s Prototype Yard. Press Back to my car there when you are done.')
      elseif h.swapping and self.clock - h.at >= heli.SPAWN_SECONDS then
        -- The swap didn't happen: what was out is still out.
        local was = h.swapFrom or {}
        h.stage, h.swapping, h.swapFrom = 'flying', nil, nil
        h.model, h.name, h.ride = was.model or h.model, was.name or h.name, was.ride or h.ride
        self.trialFeedback = 'The swap did not happen. Try again.'
        self.diag:event('trial_swap_missing', '', 'W')
      elseif self.clock - h.at >= heli.SPAWN_SECONDS and h.sightseeing then
        self.hire, self.ourRespawn = nil, nil
        self:applyWeight(true)
        if h.trial then self.trialFeedback = 'The race car did not turn up. Your game is saved; try again.'
        else self.sightseeingFeedback = 'The sightseeing car did not turn up. Your game is saved; try again.' end
        self.diag:event('sightseeing_missing', '', 'W')
      elseif self.clock - h.at >= heli.SPAWN_SECONDS then
        self.hire, self.ourRespawn = nil, nil
        if heli.HIRE_FEE > 0 then self:addMoney(heli.HIRE_FEE) end
        if h.test then self:markTested(h.test, false) end
        self:applyWeight(true)
        self.heliFeedback = 'The ' .. (h.craft or 'helicopter') .. ' did not turn up. You can test it again today.'
        self.diag:event('heli_missing', '', 'W')
      end
      return
    end
    if h.stage == 'swapping' then
      local back = model == h.carModel and (h.model ~= h.carModel or h.respawned)
      if back and h.admin then
        self.hire = nil
        self:showFlash('delivered', 'BACK IN YOUR CAR', 'Your car is just as you left it, with your job, money and fuel.')
        self.diag:event('admin_robber_returned', '')
      elseif back and h.trial then
        self.hire = nil
        self:showFlash('delivered', 'BACK IN YOUR CAR', 'Your car is just as you left it, with your job, money and fuel.')
        self.diag:event('trial_returned', '')
      elseif back and h.sightseeing then
        self.hire = nil
        self:showFlash('delivered', 'BACK TO WORK', 'Your car is just as you left it, with your job, money and fuel.')
        self.diag:event('sightseeing_returned', '')
      elseif back then
        self.hire = nil
        self:showFlash('delivered', 'BACK IN YOUR CAR', 'Your car is just as you left it.' .. self:payTest(h)
          .. (self.beacon and ' Your beacon is on the Jobs page. Save to keep it.' or ''))
        self.diag:event('heli_returned', string.format('%.0f s up', h.airborne))
      elseif self.clock - h.swapAt >= heli.SPAWN_SECONDS then
        self.arrivingModel, self.arrivingValue, self.arrivingUsed, self.ourRespawn = nil, nil, nil, nil
        h.stage = 'flying'
        self:awayFeedback(h.sightseeing and 'Your car did not come back. Press Return to your job again.'
          or 'Your car did not come back. Press Back to my car again.')
      end
      return
    end
    -- The rocket takes no crash damage, so nothing it does counts as a crash.
    if h.stage == 'flying' and not h.sightseeing and not h.rocket and vehicle and model == h.model then
      local d = self.garage:inspect()
      if d and d.id == vehicle.id then
        h.readings = h.readings or {}
        local crashed, new = heli.crashed(h.readings, self.clock, d.damage)
        if crashed then return self:heliCrashed(new, d.damage) end
      end
    end
    if h.stage == 'teleporting' then
      local away = vehicle and location.distance(sample, h.spot)
      if away and away <= heli.RETURN_METRES and not (h.fromHigh and self:hireAbove(heli.DOWN_METRES)) then
        h.arrivedAt = h.arrivedAt or self.clock
        if self.clock - h.arrivedAt >= heli.SETTLE_SECONDS then self:swapBack() end
      elseif self.clock - h.teleportAt >= heli.TELEPORT_SECONDS then
        h.stage = 'flying'
        self:awayFeedback(h.sightseeing and 'Not back yet? Press Return to your job again.'
          or 'Not back yet? Press Back to my car again, or fly back to your car and land by it.')
      end
      return
    end
    if self.backArmed and h.stage ~= 'flying' then self.backArmed = false end
    if h.stage == 'flying' and h.truck and vehicle and model == h.model and self.clock - (h.startedAt or 0) >= heli.START_SECONDS then
      self:startFlyingTruck()
    end
    if h.stage == 'flying' and not h.sightseeing and not h.bike then self:watchBeacons() end
  end

  -- Thrust up or Thrust down pressed (held) or let go in the Hover Rhino (earthFreightHover.lua): the HUD plays
  -- MadMerick's thrust sound from the start on each press and fades it on let-go. Ignored unless flying the Rhino.
  function c:rhinoThrust(which, held)
    local h = self.hire
    if not (h and h.truck and h.stage == 'flying') or (which ~= 'up' and which ~= 'down') then return false end
    if self.trigger then pcall(self.trigger, 'EarthFreightRhinoThrust', { which = which, held = held == true }) end
    return true
  end

  -- Starts the flying truck's hover in the truck (again: a reset of the truck can drop it).
  function c:startFlyingTruck()
    local h = self.hire
    h.startedAt = self.clock
    if not (self.garage and self.garage.vehicleLua) then return false end
    local ok, why = self.garage:vehicleLua(heli.START_COMMAND)
    if not ok and not h.startFailed then
      h.startFailed = true
      self.diag:event('flying_truck_start_failed', tostring(why), 'W')
    end
    return ok
  end

  -- The sightseeing button and, while sightseeing, the HUD's sightseeing panel.
  function c:sightseeingView(current)
    if self.state ~= 'READY' or not self.arrived or not self.profile or not self.garage then return nil end
    local h = self.hire
    -- In the race car the Time Trials tab has its own way back.
    if h and h.trial then return nil end
    if not h or not h.sightseeing then
      local problem = self:sightseeingProblem()
      -- A helicopter has its own way back.
      if self.hire then return nil end
      return { allowed = problem == nil, problem = problem, feedback = self.sightseeingFeedback }
    end
    local away = current and location.distance(current, h.spot)
    return { on = true, stage = h.stage, returnAllowed = h.stage == 'flying', feedback = self.sightseeingFeedback,
      car = { distanceMetres = away, direction = away and away > 0 and location.compassPoint(location.bearing(current, h.spot)) or nil } }
  end

  -- The Heli tab.
  function c:heliView(current)
    if self.state ~= 'READY' or not self.arrived or not self.profile then return nil end
    local config = self:heliConfig()
    local out = {
      fee = heli.HIRE_FEE, crashFee = heli.CRASH_FEE, installed = config ~= nil, modName = heli.MOD_NAME, modAuthor = heli.MOD_AUTHOR,
      modPage = heli.MOD_PAGE, name = config and config.name or nil, feedback = self.heliFeedback, picture = heli.picture(config),
      -- The Waler ships with this mod: the tab says which, and nothing needs installing.
      truck = self:flyingTruck() or nil, packhorse = self:shippedHire() == heli.PACKHORSE or nil, craft = self:craftName(),
      testPay = heli.TEST_PAY, testMinutes = math.floor(heli.TEST_SECONDS / 60),
      beaconsOn = beacons.ON or nil, beaconPay = beacons.PAY, beaconMinutes = beacons.FIND_SECONDS / 60, beaconChance = beacons.FIND_CHANCE * 100,
      beaconHeight = beacons.MIN_HEIGHT, beaconKm = beacons.CAR_METRES / 1000,
    }
    local h = self.hire
    if not h or h.sightseeing then
      out.problem = self:hireProblem()
      out.hireAllowed, out.armed = out.problem == nil, self.heliArmed == 'heli'
      local problem = self:hireProblem('plane')
      out.plane = { name = heli.JAHASH.name, picture = heli.picture(heli.JAHASH), problem = problem, hireAllowed = problem == nil, armed = self.heliArmed == 'plane',
        runwayMetres = heli.RUNWAY_METRES }
      problem = self:hireProblem('rocket')
      out.rocket = { name = heli.ROCKET.name, picture = heli.picture(heli.ROCKET), problem = problem, hireAllowed = problem == nil, armed = self.heliArmed == 'rocket',
        clearMetres = heli.CLEAR_METRES, arc = self:rocketSiteView(current) }
      problem = self:hireProblem('bike')
      out.bike = { name = heli.MERICK500.name, picture = heli.picture(heli.MERICK500), problem = problem, hireAllowed = problem == nil, armed = self.heliArmed == 'bike' }
      out.kelpie = self:kelpieView()
      return out
    end
    if h.kelpie then
      out.hired = self:kelpieHiredView()
      return out
    end
    local away = current and location.distance(current, h.spot)
    local heading = self.lastSample and location.finite(self.lastSample.heading) and self.lastSample.heading or self.heading
    local bearing = away and away > 0 and location.bearing(current, h.spot) or nil
    local hired = {
      testLeft = self:testLeft(h), stage = h.stage, plane = h.plane, rocket = h.rocket, bike = h.bike, backArmed = self.backArmed, crashed = h.crashed or nil, backAllowed = h.stage == 'flying',
      car = { distanceMetres = away, direction = bearing and location.compassPoint(bearing) or nil,
        arrow = bearing and heading and (bearing - heading) % 360 or nil,
        near = away ~= nil and away <= heli.RETURN_METRES, radiusMetres = heli.RETURN_METRES },
      height = h.stage == 'flying' and self:hireHeight() or nil,
      -- The Hover Rhino's hum loops on the HUD while it flies.
      hum = (h.truck and h.stage == 'flying') or nil,
      -- Every FIND_SECONDS up high may bring a beacon: how long until the next chance.
      nextChanceSeconds = math.max(0, (h.rolls + 1) * beacons.FIND_SECONDS - h.airborne),
      towns = {},
      arc = h.rocket and self:rocketSiteView(current) or nil,
    }
    if current and h.stage == 'flying' then
      local list = places.nearest(current, heli.TOWNS)
      for _, n in ipairs(list) do
        hired.towns[#hired.towns + 1] = { name = n.place.name, size = n.place.size, distanceMetres = n.metres,
          direction = n.metres > 0 and location.compassPoint(location.bearing(current, n.place)) or nil }
      end
      local nearest = list[1] and list[1].place
      if nearest then
        hired.here = { name = nearest.name, region = nearest.region, boost = jobs.roadBonusFor(places.boost(nearest)),
          distanceMetres = list[1].metres }
        -- Its job board, as it would pay the car: to plan the next run. Nothing can be taken from the air.
        hired.board = self:boardView(nearest, false)
      end
    end
    out.hired = hired
    return out
  end
end

return M
