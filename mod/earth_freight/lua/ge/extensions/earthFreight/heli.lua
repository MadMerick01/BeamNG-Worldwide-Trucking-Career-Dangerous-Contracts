-- Heli flights: the rules for hiring a helicopter, our own EF-2 Waler (M.HIRE; before it, stefan750's Revamped
-- Bell 407, a mod the player installs themselves), to see the world and scout it: towns, terrain and the jobs on their boards. A hire
-- earns nothing and costs HIRE_FEE until the player goes back to their car. While flying, the
-- player may pick up the signal of a "don't ask questions" job (beacons.lua). Pure maths; no game
-- globals.
local M = {}

M.MOD_NAME = 'Revamped Bell 407'
M.MOD_AUTHOR = 'stefan750'
M.MOD_PAGE = 'https://www.beamng.com/threads/revamped-bell-407-with-weapons.98195/'
-- Prototypes are tested, not hired (MadMerick, 30 Dec 2026; a hire was $1,000 as often as they liked before): a test is
-- free to start (HIRE_FEE), and pays TEST_PAY into the career when the player comes back with Back to my car after at
-- least TEST_SECONDS, without crashing, so players try them all. Each prototype can be tested once a day, by the
-- player's own calendar.
M.HIRE_FEE = 0
-- With no vehicle at all for LOST_SECONDS while away from their car (the game deleted the hired one, as BeamMP does with
-- a vehicle that blows up as it spawns: MadMerick, 30 Dec 2026), the player's own car is put down for them and the
-- hire ends, so nobody is left as a free camera with "Enter an active vehicle".
M.LOST_SECONDS = 3
M.TEST_PAY, M.TEST_SECONDS = 250, 180   -- $5,000 at first; $250 since MadMerick, 30 Dec 2026

-- The day a test counts for: the player's local date, so each prototype opens again at midnight.
function M.today(now) return os.date('%Y-%m-%d', now) end
-- Which prototype a hire of which is ('heli' for the Waler or the helicopter in its place), as the save keeps it.
function M.testKey(which)
  return (which == 'plane' or which == 'rocket' or which == 'bike' or which == 'kelpie') and which or 'heli'
end
-- A crash ends the hire, and costs this (or all the player's money, if less).
M.CRASH_FEE = 1000
-- This much new damage within CRASH_SECONDS is a crash: half of what BeamNG calls major. Knocks, scrapes and hard
-- landings that add up over a flight are not.
M.CRASH_DAMAGE, M.CRASH_SECONDS = 15000, 2
-- The towns listed on the Heli tab, nearest first.
M.TOWNS = 5
-- Back to my car swaps in place within RETURN_METRES of the car, landed; farther, Earth teleports
-- there first and the swap waits for the terrain for SETTLE_SECONDS, giving up after TELEPORT_SECONDS.
M.RETURN_METRES, M.LANDED_METRES, M.SETTLE_SECONDS, M.TELEPORT_SECONDS = 150, 3, 2, 30
-- Right above the car but more than HIGH_METRES up, Earth brings the craft down first too. The car is only put there once
-- the craft is within DOWN_METRES of the ground.
M.HIGH_METRES, M.DOWN_METRES = 150, 10
-- How long the helicopter, or the car coming back, has to turn up before the swap is called off.
M.SPAWN_SECONDS = 10
-- The Hover Rhino, MadMerick's flying truck (18 Dec), was the online hire before the Waler: his Dad Rhino, a cream and black T-Series semi with
-- no wheels, shipped with this mod, so nothing needs installing. It flies with lua/vehicle/extensions/earthFreightHover.lua,
-- started in the truck once it turns up and again every START_SECONDS, in case a reset of the truck dropped it.
M.FLYING_TRUCK = { model = 'us_semi', key = 'earth_freight_flying_truck',
  config = 'vehicles/us_semi/earth_freight_flying_truck.pc', name = 'Hover Rhino' }
M.START_SECONDS = 2
-- The EF-2 Waler was first called the Packhorse. Files, ids and the names in this code keep that, so cars people own
-- and their key bindings still work.
-- The hire is MadMerick's own helicopter, the EF-2 Waler (25 Dec), shipped with this mod. It flies itself
-- up from its own controller (vehicles/ef_packhorse/lua/controller/efHeliFlight.lua): the I key starts its engines.
M.PACKHORSE = { model = 'ef_packhorse', key = 'lifter', config = 'vehicles/ef_packhorse/lifter.pc', name = 'Waler' }
-- What the Shop's Hire EF-2 Waler button and the Prototype Yard (a tab of the Garage page) hire, online or not. M.FLYING_TRUCK brings the
-- Hover Rhino back, and nil the Bell 407.
M.HIRE = M.PACKHORSE
-- Hired beside it, by the Hire EF-3 Jahash button: MadMerick's own bush plane, empty, as a hire carries no freight. It
-- costs the same and follows the same rules, but needs a straight, clear road of about RUNWAY_METRES to take off and land.
M.JAHASH = { model = 'ef_jahash', key = 'empty', config = 'vehicles/ef_jahash/empty.pc', name = 'Jahash' }
M.RUNWAY_METRES = 300
-- And the EF-4 test rocket, by the Hire EF-4 Rocket button: the same price and rules. It stands on its tail, so the point
-- the game goes by is STANDS metres up, and it wants CLEAR_METRES of open ground all round.
M.ROCKET = { model = 'ef_rocket', key = 'test', config = 'vehicles/ef_rocket/test.pc', name = 'Rocket' }
M.STANDS, M.CLEAR_METRES = 9, 30
-- And the Merick 500, MadMerick's 1987-style 500 cc two-stroke dirt bike (tools/merick500), an early test version in the
-- Prototype Yard: the same price and rules. It rides on the ground, so a hire of it never finds a beacon.
M.MERICK500 = { model = 'merick500', key = 'merick500', config = 'vehicles/merick500/merick500.pc', name = 'Merick 500' }
-- The picture the game's vehicle selector shows for a config: the JPG beside its .pc file. The Prototype Yard shows it
-- beside each hire (MadMerick, 30 Dec 2026). Nil for a config the game holds no file for.
function M.picture(config)
  local path = config and config.config
  if type(path) ~= 'string' or not path:match('%.pc$') then return nil end
  return '/' .. path:gsub('%.pc$', '.jpg')
end
M.START_COMMAND = 'if not extensions.earthFreightHover then extensions.load("earthFreightHover") end '
  .. 'if extensions.earthFreightHover then extensions.earthFreightHover.start() end'

-- Whether this damage reading makes it a crash. readings = the ones kept so far, oldest first, always with the one before
-- this. now = the career's clock. Also returns how much was new.
function M.crashed(readings, now, damage)
  local least = damage
  for _, r in ipairs(readings) do least = math.min(least, r.damage) end
  while readings[1] and now - readings[1].at > M.CRASH_SECONDS do table.remove(readings, 1) end
  readings[#readings + 1] = { at = now, damage = damage }
  return damage - least >= M.CRASH_DAMAGE, damage - least
end

local function lower(s) return type(s) == 'string' and s:lower() or '' end
-- Configs fitted with guns are left for when nothing else is installed.
local ARMED = { 'weapon', 'armed', 'gun', 'rocket', 'military', 'missile' }
local function armed(info)
  local name = lower(info.name) .. ' ' .. lower(info.key)
  for _, word in ipairs(ARMED) do if name:find(word, 1, true) then return true end end
  return false
end

-- Whether a config from the game's list is a Bell 407: its model or name says Bell and 407.
function M.isHeli(info)
  if type(info) ~= 'table' or type(info.model) ~= 'string' or type(info.key) ~= 'string' then return false end
  local text = lower(info.model) .. ' ' .. lower(info.name)
  return text:find('407', 1, true) ~= nil and text:find('bell', 1, true) ~= nil
end

-- The Bell 407 config to hire from the game's config list, or nil when the mod is not installed:
-- one without weapons if there is one (one with a hook first), then the cheapest.
function M.findHeli(list)
  local best, bestScore
  for _, info in ipairs(list or {}) do
    if M.isHeli(info) then
      local score = (armed(info) and 2 or 0) + ((lower(info.name) .. lower(info.key)):find('hook', 1, true) and 0 or 1)
      local value = tonumber(info.value) or math.huge
      if not best or score < bestScore or (score == bestScore and (value < (tonumber(best.value) or math.huge)
          or (value == (tonumber(best.value) or math.huge) and info.model .. '/' .. info.key < best.model .. '/' .. best.key))) then
        best, bestScore = info, score
      end
    end
  end
  return best and { model = best.model, key = best.key, config = best.config, name = best.name } or nil
end

return M
