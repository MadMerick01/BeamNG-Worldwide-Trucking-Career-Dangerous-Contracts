# EF-4 test rocket

26 December 2026 · MadMerick

A first flyable version, to learn how the game copes with 390 km of height before any more detail goes into it. It can be hired in the career like the Waler and the Jahash (`heli.lua`, `flights.lua`), or picked in the vehicle selector.

| What | Where |
| --- | --- |
| Flight maths, with every setting at the top | [flight.lua](../mod/earth_freight/lua/vehicle/earthFreightRocket/flight.lua) |
| Game glue: controls, flame, sounds, screen, log | [efRocketFlight.lua](../mod/earth_freight/vehicles/ef_rocket/lua/controller/efRocketFlight.lua) |
| Model and pictures | `blender -b -P tools/blender/build_rocket.py -- ef_rocket.dae default.jpg` |
| Frame and materials | `python tools/blender/make_rocket_jbeam.py` |
| Dash: places, scales and lights | [rocket_gauges.py](../tools/blender/rocket_gauges.py), drawn by `tools/make_rocket_dials.py` |
| The cockpit round the dash: side screens, overhead switches, keypad, couches, hatch | `sides`, `overhead`, `pedestal`, `seat` and `walls` in `build_rocket.py`, placed by `rocket_gauges.py` |
| Pre-flight checks, countdown and coast jobs | [cockpit.lua](../mod/earth_freight/lua/vehicle/earthFreightRocket/cockpit.lua), clicked by `SWITCHES` in `make_rocket_jbeam.py` or the HUD |
| Pictures and sound | `tools/make_rocket_textures.py`, `tools/make_rocket_sounds.py` |
| Mission control on the radio | [radio.lua](../mod/earth_freight/lua/vehicle/earthFreightRocket/radio.lua), voiced by `tools/make_rocket_radio.py` |
| Tests | [test_rocket_flight.lua](../tests/test_rocket_flight.lua), [test_rocket_game.lua](../tests/test_rocket_game.lua), [test_rocket_cockpit.lua](../tests/test_rocket_cockpit.lua), [test_rocket_radio.lua](../tests/test_rocket_radio.lua) |

## How it flies

- About 30 tonnes on 1.2 MN of thrust: four times its weight. Fuel is a share of a tank that lasts seven minutes at full power, and does not change its weight.
- Air thins by 2.7 every 8.5 km. The drag area is 9 m² end on and 125 m² belly on, so falling belly first brakes it to about 60 m/s near the ground. The heat tiles are on the front, round the cockpit's tempered glass, so it falls front down and the pilots look at the Earth.
- It flies in Assisted only for now: `handFlying` in `efRocketFlight.lua` is off, so N only says so and X is not bound. The by-hand code, its guide and the rescue stay, and the tests still fly them with `handFlying` on.
- Landing by hand (switched off for now) has a guide on the HUD, and below 2 km W and S set the falling speed. Each frame the rescue flies Assisted's landing ahead of time with the same maths. Assisted takes over when half a second later would be too late.
- Every node gets the same push for its weight, so the frame feels no strain from the engines or the air, only from its legs. Its beams never bend for good, so it takes no crash damage.
- Assisted works out the fastest fall it can still stop from, `sqrt(2 * BRAKE * height)`, and lights the engines when it reaches it.
- The ground is felt with a ray up to 6 km long. Higher than that it goes by the height it took off from.

## The pilot's steps

Every flight is an Arc (MadMerick, 27 Dec: "make it same for all flights, a level of interactability but not steering").
With no site picked the site is where it took off (`s.home`), set at lift-off and moved on by `flight.drift` like any other.
`s.steps` (on unless `handFlying`) zeroes the stick, and each step in `flight.STEPS` waits for `flight.press` (W, on its
rising edge in the controller): ignite, liftoff, boost (from `BOOST_FROM`), cutoff (when the climb would coast; waiting, it
holds the speed it needs), reentry (falling below `ARC_REENTRY * 1.3`), burn (lying belly first below `UPRIGHT * BURN_ASK`)
and touchdown (waiting above the site). The `TIMED` ones go by themselves after `ASK_SECONDS`, and sooner when waiting would
be unsafe: cutoff when the fuel is down to its reserve, reentry below `ARC_REENTRY`, the burn below `UPRIGHT * 0.6` or too
fast for the air to stop it. Readings give `ask`, `askLeft`, `passed` (each step done by 'you' or 'auto'), `nextIn` and `eta`
(the landing time, from the `DOWN` table, flown in tests). The HUD lists them under the height.

## The switches

MadMerick, 27 Dec: "preflight checks and countdown, and also buttons to press on coast, not too busy, no scoring for now and
no bar timing. There should be instructions for player", and "the preflight buttons can have various startup/hum sounds that
preface the rocket ignition".

- **Pre-flight checks:** `CHECKS` in `cockpit.lua`, in turn: BATT 1, BUS A, CABIN, the landing site (`dest`) and ARM. Each
  plays its own start-up sound and turns up the cockpit's hum (`HUM` in `efRocketFlight.lua`). Out of turn, it says which
  comes first.
- **Landing site:** MadMerick, 28 Dec: "choose the destination as part of the launch, after you have pressed the first few
  buttons the ui should show the map ... with a confirm button to close it ... the hire button can just place the rocket".
  `dest` has `hud = true` and no cockpit switch: while it is the one to do, the HUD covers the screen with the Arc's map
  (`.ef-rocket-pick`, `rocketPicking()`), and Confirm flips it. Hiring only places the rocket.
- **The hum** plays at `HUM_SHARE` of its level and fades out over `HUM_FADE` seconds once the rocket leaves the ground
  (MadMerick, 28 Dec: "the constant noise ... its actually annoying").
- **Countdown:** with the checks done, W (or I) starts `COUNT` seconds, a beep each second. At `IGNITE_AT` it presses the
  ignite step and at nought lift-off, so both count as the pilot's. S holds it until the engines light.
- **Coast jobs:** `JOBS`, `JOB_COUNT` of them a flight, from `JOB_FIRST` seconds into the coast and then every `JOB_GAP`, none
  with less than `JOB_MARGIN` to re-entry. A chime, a warning on the HUD and the switch to click. Left for `JOB_SECONDS`, or
  when re-entry comes, it goes by itself. Nothing is scored and nothing changes the flight.
- After landing every switch is off again (`safed`), and the hum stops. A reset by the ground does the same.
- Each switch can be clicked in the cockpit (a box round three light nodes held to the frame, like the Waler's) or on the
  HUD, which sends `flip(id)` to the controller.

## Mission control on the radio

MadMerick, 27 Dec: the "Aussie radio heavy" voice lines, "please add these to the rocket flight". Rapide is the rocket's call sign.

- `LINES` in `radio.lua`: 36 short calls, one for each check, the countdown and its hold, each step, every coast job, a job
  put right, and anything done for the pilot (a step that went by itself or a job left alone).
- The countdown is spoken from ten down to four (`COUNT`), each number at once (`now`), never queued: ignition's call comes at
  three.
- The flight's own moments come once a flight from `watch`: leaning onto its course past 800 m, belly first as the coast
  starts, a course correction, the top of the arc, the glow in the fall and, once it has stopped glowing for `COOL` seconds,
  through the heat. Waiting 2 km up and over the landing site come from the Arc's news.
- One call at a time, `GAP` apart. A call left waiting `STALE` seconds is dropped. On the pad a newer call takes the place of
  one still waiting, so quick switches don't pile up. Only the pilot's own rocket talks, from node a3 like the cockpit sounds.
- The files are `vehicles/ef_rocket/sounds/radio/<id>.ogg`. The voice is Kokoro-82M (Apache 2.0), its British `bm_george` with
  the vowels moved towards Australian, through a narrow, hissing radio. `tools/make_rocket_radio.py` makes them again, and
  prints each length for `LINES`.

## The big moments

MadMerick, 27 Dec: "lets do all 10" (more sound). `tools/make_rocket_sounds.py` makes them, and `hearMoments` in
`efRocketFlight.lua` plays them from the electrics values, so another player's copy hears them too.

- **ignition:** the engines lighting after at least 3 s off: at lift-off and for the landing burn. Coming in to land below
  5 km the engines may stop and light again; that is one burn, heard once, with no wind-down between.
- **clamps:** leaving the pad with the engines lit. **boom:** climbing through 1,235 km/h below 25 km, once a climb.
- **spooldown:** the engines cutting (not mid-landing). On the ground it brings **vent**, the tanks hissing out.
- **creak:** coasting in space with the engines off, every 15 to 40 s. **legs:** the legs coming back out at 60 m.
- **plasma:** a loop beside the rumble and wind, as loud as the belly is hot (300 to 1,300 °C on the heat dial).

MadMerick, 27 Dec: the voice lines "way too quiet", and "in space the audio seems to get lost". So the pilot's own one-shot
sounds (the switches, the radio and the big moments) go to the career HUD as `EarthFreightRocketSound` and play there, flat:
the game's 3D sound loses everything above about 250 km. The loops (rumble, wind, re-entry roar, cockpit hum) go the same way:
`EarthFreightRocketLoops` sends their loudness and pitch ten times a second, the 3D copies stay at nought, and the HUD stops
them if it hears nothing for 1.5 s. Another player's copy keeps the 3D sound.

Played by the HUD, they don't follow the game's volume sliders, and at full they were "too loud now" (MadMerick, 27 Dec). So
the HUD has **Rocket sound** under the steps: 0 to 100% in steps of 10, 40% to start, kept in the HUD's local storage
(`earthFreight.rocketVolume`). Every rocket sound plays at that share, and the loops at 60% of it, under mission control. The radio files are made at about -12 LUFS,
louder than the rumble, and while a call plays the rumble, wind and re-entry roar drop to `DUCK` (45%).

## Boost

`BOOST` (1.5) times the push, burning fuel as much faster. By hand it was switched with `toggleBoost`, which has no key while by hand is off. Assisted uses it by itself when normal power is not enough: climbing above `BOOST_FROM` (12 km) and braking hard. Going straight up and back it saves only about 10 seconds, because most of the trip is coasting up and falling down, and that time is set by how high it goes.

## The Arc

A landing site up to `ARC_MOST` (2,500 km) away, picked on the map in the Hire EF-4 Rocket tab ([rocketSite.lua](../mod/earth_freight/lua/ge/extensions/earthFreight/rocketSite.lua)). It is the town nearest the click, and near it the town's car park when Earth knows one. Four times a second the career tells the rocket where the site is from it (east and north along the great circle), its height above Earth's drawn ground (`groundHeight`), and whether the ground at the site is ready to land on (`ready` and `collisionReady`). In between the rocket moves the site by its own speed.

- **Climb:** straight up for 800 m, then it steers its push at the speed that coasts it over 370 km and down to 70 km above the site, leaning no more than 78 degrees and only fully from 30 km. Boost above 12 km.
- **Coast:** engines off, lying belly first with its front (the tiles and the cabin's windows) facing the Earth and its engines level along `a.lie`; a correction only turns it about the upright to push along `a.lie`. Once a second it works out where it would come down (`arcLands`: the fall through the air, belly first) and puts right anything more than 25 m/s off. It also learns how hard the game's gravity really pulls while it coasts out of the air: Earth moves the world under the rocket every 15 km, and that may or may not turn its speed with the ground's curve.
- **Fall:** Assisted's way home, braking at 18 m/s². Fast across, it lies across the way it goes, so the air brakes that too; slower, it slides towards the site. Until the ground there is ready and it is within 150 m, it waits 2 km up. Then it stops 40 m up as ever, and S sets it down. More than 15 km off or short of fuel low down, it lands where it is.

Flown in the tests from Auckland to Sydney (2,160 km): 15.5 minutes with the world curving and 13.7 with it flat, landing within a few metres with over half its fuel left. Straight up and back takes 14.3.

## What to look for in the game

`beamng.log` gets a line from `efRocketFlight` at each height mark on the way up and down: height, speed, fuel, how far the hull is out of shape, and frames a second. On an Arc it also notes each phase, and the career's log notes `rocket_rebased` each time Earth moves the world: how fast, how high, and how long since the last. At 4 km/s that should be about every 4 seconds; much longer gaps or low frame rates mean Earth is struggling, and the fallback is a teleport over the site at the top of the arc.

## Not done yet

Orbit (the Arc's guidance is half of it: an orbit is the same at 7.8 km/s for about 90 minutes), a door that opens, breaking up, and freight jobs.
