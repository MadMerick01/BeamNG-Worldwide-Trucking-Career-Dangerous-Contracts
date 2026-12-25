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
M.HOVER_KW, M.HARD_KW = 1500, 4000    -- rotor power from which the blades start to slap, and slap hardest

M.TURBINE_FULL = 0.8       -- the engines sound flat out from this share of their full speed (idle is 0.62)

M.STARTER = 0.6           -- how loud the starter is, from the moment the engines are switched on
M.STARTER_OUT = 1.2       -- seconds it takes to fade once both engines run
M.IDLE = 0.62             -- the engines' speed at idle, where the starter lets go (turbine.lua)

local function clamp(x, lo, hi) return math.max(lo, math.min(hi, x)) end

-- The rotors' angle (degrees, 0 to 360) after dt seconds at rpm.
function M.turn(angle, rpm, dt) return (angle + rpm * 6 * dt) % 360 end

-- The starter's loudness, 0 to 1, a moment later: all there at once, then it dies away when the engines have lit.
function M.fadeStarter(now, starting, dt) return starting and 1 or math.max(0, now - dt / M.STARTER_OUT) end

-- { name = { volume, pitch } } for each loop. rpm = rotor speed, kw = rotor power, engines = how fast they turn, 0 to 1,
-- blades = the share of the rotors that still have theirs (all of them when left out), starter = 0 to 1 (fadeStarter).
function M.levels(rpm, kw, engines, blades, starter)
  local spun = clamp(engines / M.IDLE, 0, 1)
  local turning = clamp(rpm / M.FULL_RPM, 0, 1.2)
  local fade = clamp((rpm - M.FADE[1]) / (M.FADE[2] - M.FADE[1]), 0, 1)
  local work = clamp((kw - M.HOVER_KW) / (M.HARD_KW - M.HOVER_KW), 0, 1)
  engines = clamp(engines / M.TURBINE_FULL, 0, 1)
  local volume = M.VOLUME * (blades or 1)
  local function pitch(name) return clamp(rpm / M.REF_RPM[name], 0.2, 2) end
  return {
    rotor = { volume * fade * (0.45 + 0.35 * turning + 0.2 * work), pitch('rotor') },
    rotor_slow = { volume * (1 - fade) * clamp(rpm / 50, 0, 1) * 0.5, pitch('rotor_slow') },
    slap = { volume * fade * work * 0.7, pitch('rotor') },
    turbine = { M.VOLUME * clamp(engines, 0, 1) ^ 0.8 * 0.4, 0.3 + 0.7 * clamp(engines, 0, 1) },
    starter = { M.VOLUME * clamp(starter or 0, 0, 1) * M.STARTER, 0.5 + 0.5 * spun },
  }
end

return M
