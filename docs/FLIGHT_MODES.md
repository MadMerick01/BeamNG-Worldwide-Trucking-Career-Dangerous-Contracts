# Jahash and Waler flight modes

Both aircraft spawn and reset in **Assisted**. Start with the aircraft level and match the collective before leaving Assisted in the Waler. Mode changes are local to the current aircraft. The actions can be rebound under Vehicle Specific controls.

| From Assisted | Flight controls | Wind |
| --- | --- | --- |
| Default | Build 506 levelling and automatic trim or hover assistance | Half the sampled wind |
| Shift+N · Realistic | Direct pilot input with pitch, roll and yaw rate feedback | Full wind and synthetic gusts |
| N · Simulation | Direct pilot input without the extra rate feedback | Full wind and synthetic gusts |

N returns either manual mode to Assisted. Shift+N switches Simulation to Realistic or Realistic back to Assisted. The engine governor, existing physical limits and damage thresholds stay the same. Both manual modes require manual Jahash trim and Waler collective. The Waler retains its approximate rotor flapping resistance in all modes.

## Air and ground

The vehicle requests a world-space vector from the game engine's core_environment.getGroundWind about four times per second. The API dump lists the getter without its return schema. The adapter assumes metres per second towards the direction of travel. A scalar speed alone has no direction and is ignored. Missing or invalid readings decay to calm after a one-second timeout. The 0.45 s filter smooths wind and mode transitions. The three sinusoidal gust components scale with horizontal wind and vanish in calm air.

The aircraft subtract wind from world velocity for the aerodynamic calculations. Brakes, ground steering, impact detection and vertical speed retain ground references. Jahash airspeed, stall warning and wind audio follow the airflow.

## Experimental Simulation effects

- On the Jahash, lift moves aft by up to 10% chord as individual wing sections separate. This changes pitching moment. No scripted spins or recovery.
- The Waler adds up to 1.5 m/s of the upstream rotor's previous induced flow to the downstream disc according to airspeed and alignment. This is a tuning approximation.
- Up to 10% of each rotor force or each wing station's normal load goes to the corresponding hub or spar nodes. Direct impulses are limited to 1/30 s of load and 0.2 m/s per node per frame. The equivalent translation and rotation are subtracted from the whole-aircraft push. Remaining loads use the existing distribution. This is an initial structural loading experiment.

## BeamNG test card

1. In calm conditions compare take-off, hover, landing and parking with Build 506. Check N and Shift+N in each aircraft and reset to Assisted.
2. Park the Jahash facing into a known 10 m/s headwind. After settling, expect roughly 18 km/h indicated in Assisted and around 36 km/h in manual modes. Reverse the wind and check crosswind response in flight. If wind has no effect, verify the getter's return shape, direction and units before tuning.
3. Hover the Waler in a crosswind. Check drift, then change heading 180 degrees. Watch for an unexpected collective change or sudden pitch.
4. In Simulation check spar and hub motion with node debug enabled at 20 and 60 FPS. Compare turns and stalls empty and loaded. Report any sustained oscillation or unintended breakage.
