-- earthFreightHeli/sound: how loud and how high each of the Packhorse's sounds plays (docs/HELICOPTER.md, "Sound"),
-- and how far round the rotors have turned. Pure maths, like the other files here: efHeliFlight.lua does the playing.
-- The sounds are loops made by tools/make_packhorse_sounds.py.
local M = {}

M.VOLUME = 1.0            -- everything louder or quieter
M.FULL_RPM = 240
-- The rotor speed each rotor loop was made at. Must match tools/make_packhorse_sounds.py.
M.REF_RPM = { rotor = 240, rotor_slow = 80 }
M.FADE = { 90, 160 }      -- rpm over which the slow swish gives way to the full beat
M.BLUR_RPM = 150          -- the blur disc shows from here up
M.TURBINE_UP, M.TURBINE_DOWN = 4, 7   -- seconds: the engines wind up quicker than the rotors, and run down slowly
M.HOVER_KW, M.HARD_KW = 1500, 4000    -- rotor power from which the blades start to slap, and slap hardest

local function clamp(x, lo, hi) return math.max(lo, math.min(hi, x)) end

-- The rotors' angle (degrees, 0 to 360) after dt seconds at rpm.
function M.turn(angle, rpm, dt) return (angle + rpm * 6 * dt) % 360 end

-- The engines' speed (0 to 1) after dt seconds with them on or off.
function M.windUp(n, running, dt)
  local target = running and 1 or 0
  return n + (target - n) * math.min(1, dt / (running and M.TURBINE_UP or M.TURBINE_DOWN))
end

-- { name = { volume, pitch } } for each loop. rpm = rotor speed, kw = rotor power, engines = 0 to 1 from windUp.
function M.levels(rpm, kw, engines)
  local turning = clamp(rpm / M.FULL_RPM, 0, 1.2)
  local fade = clamp((rpm - M.FADE[1]) / (M.FADE[2] - M.FADE[1]), 0, 1)
  local work = clamp((kw - M.HOVER_KW) / (M.HARD_KW - M.HOVER_KW), 0, 1)
  local function pitch(name) return clamp(rpm / M.REF_RPM[name], 0.2, 2) end
  return {
    rotor = { M.VOLUME * fade * (0.45 + 0.35 * turning + 0.2 * work), pitch('rotor') },
    rotor_slow = { M.VOLUME * (1 - fade) * clamp(rpm / 50, 0, 1) * 0.5, pitch('rotor_slow') },
    slap = { M.VOLUME * fade * work * 0.7, pitch('rotor') },
    turbine = { M.VOLUME * clamp(engines, 0, 1) ^ 1.5 * 0.4, 0.3 + 0.7 * clamp(engines, 0, 1) },
  }
end

return M
