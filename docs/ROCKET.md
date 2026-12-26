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
| Pictures and sound | `tools/make_rocket_textures.py`, `tools/make_rocket_sounds.py` |
| Tests | [test_rocket_flight.lua](../tests/test_rocket_flight.lua), [test_rocket_game.lua](../tests/test_rocket_game.lua) |

## How it flies

- About 30 tonnes on 1.2 MN of thrust: four times its weight. Fuel is a share of a tank that lasts seven minutes at full power, and does not change its weight.
- Air thins by 2.7 every 8.5 km. The drag area is 9 m² end on and 125 m² belly on, so falling belly first brakes it to about 60 m/s near the ground.
- Landing by hand has a guide on the HUD, and below 2 km W and S set the falling speed. Each frame the rescue flies Assisted's landing ahead of time with the same maths. Assisted takes over when half a second later would be too late.
- Every node gets the same push for its weight, so the frame feels no strain from the engines or the air, only from its legs. Its beams never bend for good, so it takes no crash damage.
- Assisted works out the fastest fall it can still stop from, `sqrt(2 * BRAKE * height)`, and lights the engines when it reaches it.
- The ground is felt with a ray up to 6 km long. Higher than that it goes by the height it took off from.

## What to look for in the game

`beamng.log` gets a line from `efRocketFlight` at each height mark on the way up and down: height, speed, fuel, how far the hull is out of shape, and frames a second.

## Not done yet

Orbit (the world is moved under the vehicle every 15 km sideways, so real orbital speed needs a guided flight), a door that opens, breaking up, and freight jobs.
