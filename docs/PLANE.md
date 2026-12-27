# Design document: EF-3 Jahash bush plane

25 December 2026 · MadMerick

## Concept 05 engineering baseline

[Editable Blender model](../tools/blender/EF-3%20Jahash.blend) · [Generator](../tools/blender/build_jahash.py) · [Lua core](../mod/earth_freight/lua/vehicle/earthFreightPlane/flight.lua) · [Regression tests](../tests/test_plane_flight.lua)

The repository model now supersedes the [original design](https://claude.ai/artifact/V8WVZqA5GZCs5SyGf8Ag8M) for shape and stations. Sections below this baseline describe design targets and earlier simulator studies. Only the checks listed here have been reproduced with the current core. A test aircraft can be spawned and flown (see [The test aircraft](#the-test-aircraft)); there is no yard entry yet.

Open the packed file in Blender 4.2. The side view is active. Select the wipers camera for the parked blades. Frame 1 closes the hatch and frame 60 opens it. The sample pallet marks a mass station. The sample pallet is not in the game model, which carries three of the game’s own L cargo boxes instead.

### Weight and balance

Stations are Blender Y in metres, positive aft, with Z measured from the ground. The wing leading edge is at −0.535 m. The nose and main axles are at −3.61 and +1.25 m. The 4.86 m wheelbase replaces the early 3.05 m layout. Each wheel figure is a static reaction expressed in kg equivalent.

| Load | Mass kg | CG as % chord | Nose | Each main |
| --- | ---: | ---: | ---: | ---: |
| Empty, no pilot | 1400 | 31.31 | 343 | 529 |
| Pilot and full fuel | 1880 | 27.31 | 490 | 695 |
| Plus 460 kg | 2340 | 29.71 | 588 | 876 |
| Plus 920 kg instead | 2800 | 31.33 | 686 | 1057 |
| 920 kg with 10 kg fuel | 2420 | 31.82 | 588 | 916 |

[Mass budget](../mod/earth_freight/lua/vehicle/earthFreightPlane/balance.lua) uses estimated component centroids, symmetric freight at +0.216 m and wing fuel at 0 m. The 23–38% chord limits are provisional. At full fuel, moving 920 kg to +1.4 m puts the CG outside them. Keep the combined freight centroid near the wing. Validate lateral balance, inertia, gear loads and stability from actual nodes before approving payloads.

### Reproduce the flight estimates

From the repository root with the pinned Lupa dependency installed, run
`python3 tests/run.py --child tests/test_plane_flight.lua`.

| Sea level | 1900 kg | 2300 kg | 2800 kg |
| --- | ---: | ---: | ---: |
| Clean / half / full flap stall, km/h | 98 / 89 / 85 | 108 / 98 / 94 | 119 / 108 / 103 |
| Level at 375 / 500 kW, km/h | 246 / 272 | 243 / 270 | 238 / 267 |
| Excess power climb estimate, m/s | 11.6 | 8.9 | 6.7 |

The tests solve longitudinal pitch trim, sweep for peak lift with a feathered prop, and solve level-flight force balance. Loaded feathered glide is about 9.2 to 1. Half-flap acceleration to 1.15 times the reference stall speed takes about 230 m at full weight. The ground estimate uses flat pavement, a 0.025 rolling coefficient (0.08 grass), static main load fraction for braking and a provisional 4.5 kN brake cap. It checks nose-up moment at rotation. It does not simulate the transition to flight, gear dynamics or obstacle clearance.

### Core interface and assumptions

Load `earthFreightPlane/balance` and `earthFreightPlane/flight` from the vehicle Lua path. Call `balance.load(fuelKg, cargoKg, cargoY, pilotKg)` and check `withinLimits`. Create one step function per aircraft with `flight.new()`. Call `step(load, air, controls, dt)`. Supply seconds for dynamic separation or omit dt for independent steady samples.

- Air-relative velocity u/v/w is forward/right/down in m/s. Rates p/q/r are right-handed rad/s. Density rho defaults to 1.225 kg/m³. Optional agl is wing height in metres.
- Power is shaft watts. Positive aileron, elevator and rudder command right roll, nose up and right yaw. Inputs span −1 to 1, flap spans 0 to 1. Reverse requires both leftGround and rightGround. Set feather for low drag at zero power. The lost mask indexes left strips 1–10 and right strips 11–20 from root out.
- The reused result contains body forces x/y/z in N and roll/pitch/yaw moments about CG in N·m. Gravity and contact forces are external. Copy values before the next call.
- The 20 strips use an effective slope of 5.18 per radian and local induced drag. Effective prop efficiency rises from 0.66 to 0.76. Both parameters were fitted to the reference performance table. Agreement measures regression against those targets, not independent flight validation. Tail area is about 4.15 m² and both fins together about 2.7 m². Wash and downwash are averaged.
- Checks include mirrored unpowered flight, control signs, loss of one wing, reattachment at prescribed angles, passive translational drag and 10,000 randomized inputs. The [test aircraft](#the-test-aircraft) adds free flight, the turbine and the JBeam adapter. Damage scales each strip's lift, the tail's and the propeller's thrust. Spar loads remain open.

## The test aircraft

Build step 2, and the controls and assists of step 3. It is in the vehicle selector as **EF-3 Jahash**, in two versions: Freight, with three L cargo boxes, and Empty. It can be hired in the career like the Waler (`heli.JAHASH`: the empty version, from the Garage's Shop and beside Relocate), but it is not for sale and carries no jobs.

| File | Job |
| --- | --- |
| `tools/blender/jahash_details.py` | The cabin windows and the small fittings outside, in the freight bay and at the seats |
| `tools/blender/jahash_skin.py`, `tools/make_jahash_textures.py` | Where the paint picture lies on the aircraft, and the paint picture itself: panel lines, rivets, dust and soot |
| `tools/blender/export_jahash.py` | Joins the Blender model into about 50 meshes, cuts the flaps, ailerons, elevator and rudders free, and takes the pictures |
| `tools/blender/make_jahash_jbeam.py` | Writes the jbeam, the freight bay, the materials and the configurations |
| `tools/blender/jahash_layout.py`, `jahash_materials.py` | What those two share |
| `tools/make_jahash_sounds.py` | Makes the propeller and stall horn; the turbine, starter and hatch motor are the Waler’s |
| `earthFreightPlane/body.lua` | Turns the flight core’s forces into one push a frame |
| `earthFreightPlane/engine.lua`, `ground.lua`, `assists.lua`, `sound.lua` | Turbine and propeller speed, wheels, assists, sounds |
| `vehicles/ef_jahash/lua/controller/efPlaneFlight.lua` | The only file that calls the game |
| `tests/test_plane_game.lua` | Checks the files and flies the finished controller in a pretend game |

**Parked structure check.** After regenerating the JBeam, run `python3 tools/blender/check_jahash.py` with NumPy. The intact, unsupported frame should have exactly six free motions. Any more indicate an unrestrained joint. With vertical axle supports, the check estimates deck settlement and tip deflection under gravity and spring preload. It uses the fuel nodes and places the combined cargo weight at the centre of the three boxes.

For the build 506 frame, predicted deck settlement ranges from 1 mm dry to 45 mm with 390 kg of fuel and 920 kg of cargo. Each tip drops about 12–14 mm relative to the deck. The 50 mm tip, 2 mm asymmetry and 150 mm deck limits are regression thresholds. The calculation omits tyre flex, bump stops, contact, damage and dynamic loads. Verify parking and taxi in BeamNG.

Where it differs from the plan below, and why:

- **One rigid push a frame, not a force on each strip each step.** Every node gets its share by weight, as on the Waler, so the air never bends or shakes the frame. The forces are still worked out every 5 ms inside the frame, so it is steady at 20 frames a second. The wings do not flex in flight. This has to change when wings can break.
- **The pilot’s 90 kg is in the frame.** With a pilot and nothing else it weighs 1,490 kg.
- **Freight is three L boxes**, 1,200 kg, in one row on the deck with their middle at +0.216 m. They are the game’s own parts, strapped to the frame. With all three full there is room for 110 kg of fuel (about 130 L) at 2,800 kg.
- **Stiffer legs.** Nose 90 kN/m with 0.13 m of travel, mains 110 kN/m with 0.20 m, because the propeller has only 0.25 m to spare. Parked at full weight it keeps about 0.19 m. A 3 m/s landing at full weight stays within the stops.
- **Steering is limited by the turn, not only by speed.** At 40 km/h, 17° of steering tipped it over in the simulator. The nose wheel now never asks for more than 0.28 g.
- **Assists ask for a climb angle, not a nose angle.** Stick centred holds level flight. Full stick is a 50° bank or a 14° climb. Two modes for now: on and off.
- **The start takes 12 seconds**, not 25.

| In the pretend game, half flap | 1,690 kg | 2,800 kg |
| --- | ---: | ---: |
| Take-off run, assists on, m | 96 | 216 |
| Hands off at 70% power, km/h | 237 | 200 and rising |

The nodes give 12,200 / 9,400 / 17,400 kg·m² (pitch / roll / yaw) at 2,800 kg with full tanks. Pitch is 12% over the target.

Still to do: moving yokes and levers, weather wind, Easy mode, autopilot, and everything in the career. It has not been flown in BeamNG yet, so its feel, tyres and springs need the [checklist](#first-flight-checklist-in-the-game).

## The aircraft

The EF-3 Jahash is a single-turbine bush freighter that lifts about 900 kg out of a 500 m strip and cruises at 240 km/h. It fills the gap between a van and the EF-2 Waler: faster than either, cheaper to run than the helicopter, but it needs somewhere to land.

It is our own design. The shape is a high, strut-braced wing on a rounded freight cabin with a raised cockpit, a nose wheel, and a tail boom swept up over a compact lift-up belly hatch. It shares the Waler’s orange and charcoal paint. Jahash is Lebanese Arabic for donkey: a small, stubborn load carrier to go with the Waler.

| Item | Value |
| --- | --- |
| Wing span, chord, area | 14.6 m, 1.9 m, 27.7 m² |
| Length, height | 12.5 m, 3.6 m |
| Empty weight | 1,400 kg |
| Maximum take-off weight | 2,800 kg |
| Pilot, full fuel, cargo at maximum weight | 90 kg, 390 kg (about 460 L), 920 kg |
| Engine | One turbine, 500 kW for take-off, 375 kW for cruise |
| Propeller | Three blades, 2.7 m, constant speed, with feather and reverse |
| Landing gear | Steering nose wheel, two sprung main legs, low-pressure tyres |
| Crew | One pilot, one passenger seat |

### What it must do

1. **Feel like an aeroplane.** Speed, angle of attack and power all matter, and they affect each other.
2. **Be flyable in ten minutes** on a keyboard or gamepad with assists on, and be worth learning on a joystick with them off.
3. **Fly the trucking jobs.** Same contracts, same cargo boxes, same pay rules, with a Pilot licence.
4. **Stay solid.** No shaking, no exploding, no wobbling skin at 2,000 physics steps a second.
5. **Break believably.** A wing that hits a pole stops lifting, and the aircraft rolls towards it.

## Design rules

The core decision: **Lua works out the air forces on 32 strips of wing and tail, and pushes them into a stiff jbeam airframe.** BeamNG supplies the metal, wheels, ground and crashes. Our code supplies the air.

### Why not the game’s own aerodynamics

BeamNG can put lift and drag on jbeam triangles. That is quick to set up, but it is the wrong base for this aircraft.

|  | Game’s triangle lift | Our strip model |
| --- | --- | --- |
| Finding the numbers | By trial, flight after flight | From real aircraft data, checked outside the game |
| Top and bottom skins | Both make lift, so a boxed wing counts twice | One strip, one force |
| Induced drag | Not modelled as a wing, so slow flight costs too little | Follows from the lift |
| Stall | One angle for each triangle, no memory | Gradual, with a delay and a slower recovery |
| Propeller wash | None: each triangle sees only clean air | Tail and inner wing feel it |
| A wobbling skin | Changes the lift, which wobbles it more | Lift follows the frame, not the skin |
| Automatic tests | Need the game | Run on every pull request |

### Rules for the build

- **One source of lift.** Every aero triangle has lift and drag set to zero. Triangles are for collisions only.
- **Push every physics step.** A force pushed once a frame arrives as one hard kick, about 33 times too strong for 1/2000 s. A rigid helicopter hides that; a wing with weight and springs shakes. Work out and apply the forces in the controller’s `update(dt)`, which runs every physics step.
- **Brace every node in three directions.** A node held only by beams in one plane is free to slide. Our Waler’s skin wobbled for exactly this reason, and its test now carries over to this aircraft.
- **Real control rates.** Surfaces move at real speeds (60° a second), and their effect falls when they are deflected far or stalled.
- **Trim is separate from the stick.** Trim shifts the neutral point; it never eats the stick’s travel.
- **No fake shake.** Turbulence and stall buffet come from the air model, so they stop when the aircraft is parked.
- **An axis is an axis.** Zero throttle on a lever means idle, not “go back to the keys”.
- **Keep the maths apart from the game.** The flight files make no game calls, so tests fly the same code the player does.

## How it fits together

![The flight maths sits between two thin layers that touch the game](plane-flight-loop.png)

*The flight loop, from controls to metal and back*

The flight core never talks to BeamNG. It takes numbers and gives numbers, so the tests can fly it on their own.

| File | Job |
| --- | --- |
| `lua/vehicle/earthFreightPlane/air.lua` | Density, wind, gusts, ground effect |
| `earthFreightPlane/strips.lua` | Lift, drag and stall for one strip; the wing, tail and fin lists |
| `earthFreightPlane/propeller.lua` | Thrust, slipstream and side effects |
| `earthFreightPlane/flight.lua` | Adds everything up; the one entry point |
| `earthFreightPlane/assists.lua` | Easy and Assisted modes, autopilot, stall protection |
| `earthFreightPlane/damage.lua` | Bent and torn wings and tail, the chipped propeller, the engine and the glass |
| `vehicles/ef_jahash/lua/controller/efPlaneFlight.lua` | The only file that calls the game |
| `vehicles/ef_jahash/ef_jahash.jbeam` | Written by a script, never by hand |
| `tools/blender/make_jahash_jbeam.py` | Writes the jbeam and checks its weight and bracing |
| `tests/test_plane_flight.lua` | Flies the core and the finished controller |

The turbine and sound files start from the Waler’s, so a fix to one should be checked against the other.

## Airframe, weight and balance

The airframe is a stiff truss of about 140 nodes that carries the loads, with light skin nodes on top for denting. The flight model reads the truss, never the skin.

### Structure

| Part | Nodes | How it is held |
| --- | --- | --- |
| Cabin | 5 rings of 6 along the freight cabin | Every node to every node of the next ring |
| Wing, each side | Front and rear spar, 6 stations, top and bottom | Box truss, plus a strut from the third station to the cabin floor |
| Tail boom | 4 rings of 4, narrowing | As the cabin |
| Tailplane and fin | Front and rear spar, 3 stations each | Braced to the last boom ring |
| Engine and propeller | 8 for the engine, 1 hub | Four-point mount that can break |
| Gear | See the landing gear section |  |
| Belly hatch, cabin doors | 6 each | Own break groups, so they tear off alone |
| Skin | About 30 light nodes | Weak beams to at least two rings |

Control surfaces are props turned by the flight code. They have no nodes, because light hinged nodes are what flutter first.

**Strength.** The wing must carry 3.8 times the aircraft’s weight without bending for good: 104 kN across both wings at full weight. It should fail at 5.7 times. Set `beamDeform` from those two loads in a bending test, not by eye.

**Stiffness.** The slowest wing bend should be near 5 Hz, with damping near 5% of critical. Slower looks rubbery; undamped rings after every bump.

### Weight budget, empty

| Part | kg |
| --- | --- |
| Fuselage and boom | 380 |
| Wings and struts | 290 |
| Engine and gearbox | 190 |
| Landing gear | 165 |
| Cockpit, systems, wiring | 155 |
| Tailplane and fin | 75 |
| Propeller and hub | 65 |
| Belly hatch | 40 |
| Paint, seats, trim | 40 |
| **Total** | **1,400** |

### Inertia targets at 2,800 kg

| Axis | Target | What it controls |
| --- | --- | --- |
| Roll | 9,300 kg·m² | How quickly a roll starts |
| Pitch | 10,900 kg·m² | Response to the elevator |
| Yaw | 17,500 kg·m² | Response to the rudder |
| Roll-yaw product | 700 kg·m² | A small tie between the two |

The jbeam’s node weights must give these within 10%. A test adds them up from the file, as the Waler’s does.

### Balance

The centre of gravity sits at 28% of the wing chord with a normal load, and must stay **between 23% and 38%**.

| Centre of gravity | What happened in the simulator |
| --- | --- |
| 23% | Full back stick can no longer reach the stall |
| 28% | Normal; a held stall turns into a gentle spiral |
| 38% | Still stable; a held stall with full rudder rolls at 74° a second |
| 49% | Still flies, but a held stall rolls at 111° a second |

- **Fuel** sits in the wing roots, right over the centre of gravity, so burning it barely moves the balance.
- **Cargo** goes in one row of three L boxes, with its middle just behind the centre of gravity. The loading screen shows a balance bar and warns outside the range.
- **Loads change mid-flight only by fuel.** Weigh the nodes again once a second, and move the strips’ distances to the new centre.

## Air, axes and the force loop

Every physics step the code finds how each strip moves through the air, works out its force, and shares that force between the spar nodes that carry it.

### Axes

The maths uses the usual aircraft axes; the game glue converts once, at the edge.

|  | Flight code | BeamNG vehicle |
| --- | --- | --- |
| Forward | +x | -Y |
| Right | +y | -X |
| Down | +z | -Z |
| Roll right, nose up, nose right | +p, +q, +r | Converted by the glue |

Angle of attack α is how far the air comes from below. Sideslip β is positive when it comes from the right.

### Air density

Use the game’s own value, `obj:getRelativeAirDensity()`, times 1.225 kg/m³. Real-world maps have real mountains, so hot and high strips then need longer runs without extra code. Outside the game, tests use the standard atmosphere:

```math
\rho = 1.225 \left(1 - 2.2558\times10^{-5}\, h\right)^{4.256}
```

The cockpit shows **indicated** airspeed, which is what the wing feels: true airspeed times the square root of the density ratio.

### Wind and turbulence

Air velocity is the aircraft’s velocity minus the wind. Our own wind has three parts:

1. **Steady wind**, set by the job or the weather, weaker near the ground: `wind(h) = wind10 × (h / 10)^0.15`.
2. **Turbulence**, smooth random gusts in three directions. Size is about 10% of the wind, and the gusts get shorter near the ground. The Dryden model used in flight simulators is the pattern to follow.
3. **Rolling gusts**: a small difference between the left and right wing, so rough air rocks the wings.

Check early whether BeamNG’s own wind can be read as a direction. It gives an airflow speed; if it gives no direction, our wind is separate and must be off when the game’s is on.

### Speed of each strip

```math
\mathbf{v}_i = \mathbf{v}_{cg} - \mathbf{v}_{wind} + \boldsymbol{\omega}\times\mathbf{r}_i + \mathbf{v}_{slip,i}
```

ω × r is where roll, pitch and yaw damping come from. The down-going wing meets the air at a higher angle and pushes back. No separate damping numbers are needed for the wing or tail.

### Which velocity to use

- **Whole aircraft:** v and ω come from a mass-weighted fit to the cabin’s stiff nodes, smoothed over 5 ms. This keeps node jitter out of the lift.
- **Broken aircraft:** each large piece (centre, left outer wing, right outer wing, tail) gets its own fit. A wing that comes off keeps flying by itself for a moment, then tumbles.

### Putting the force into the metal

Each strip has two nodes on the front spar and two on the rear. Split its force by the lever rule, so the push and the twist both come out right:

```math
F_{rear} = \frac{F\, (x_{front} - x_{ac}) - M_{ac}}{x_{front} - x_{rear}}, \qquad F_{front} = F - F_{rear}
```

x is measured forward and M is positive nose-up. The wing then bends up in flight, a hard pull loads the struts, and an overload breaks the right beam.

### The loop

1. **Every frame:** read the controls, run assists, engine governor, gauges and sound, and weigh the nodes if due.
2. **Every 1/100 s** (`updateFixedStep`): autopilot, wind gusts and damage checks.
3. **Every physics step** (`update`): fit velocity, run 32 strips, propeller and fuselage, push the nodes.

All lists are made once and reused. Creating tables 2,000 times a second would make the game stutter.

## Wing model

Each wing half is cut into 10 strips from root to tip. Every strip has its own speed, angle, flap or aileron, and its own state of stall, so one wing can stall before the other.

### Angle of each strip

```math
\alpha_i = \operatorname{atan2}(w_i, u_i) + i_{wing} - washout_i - \alpha_{induced}
```

The wing is set 1.5° nose-up on the cabin and twisted 2.5° down towards the tips, so the roots stall first and the ailerons keep working. A dihedral of 1.5° adds the sideways air speed to w, which levels the wings after a slip.

### Lift while the air is attached

```math
c_l = 5.9\,(\alpha - \alpha_0 + \Delta_{flap} + \Delta_{aileron}), \qquad \alpha_0 = -3^\circ
```

| Surface | Strips | Travel | Effect |
| --- | --- | --- | --- |
| Slotted flap | 10% to 60% of the half span | 0 to 40° | Δ = 0.62 × 40° × (0.90 f - 0.25 f²), f from 0 to 1 |
| Aileron | 60% to 100% | ±20° | Δ = 0.48 × deflection |

The flap term flattens near full travel, because air leaves a steep flap. Full flap also stalls the strip 2.5° earlier and adds 0.06 to its drag. A lowered aileron stalls its strip earlier too (0.30° for each degree), which is what drops a wing when a pilot uses aileron at the stall.

### Lift after the stall

Each strip holds an attached share *f*, from 1 (smooth air) to 0 (fully stalled). It heads for:

```math
f_{target} = \frac{1}{1 + e^{(|\alpha| - \alpha_{stall})/1.3^\circ}}, \qquad \alpha_{stall} = 17.5^\circ
```

It gets there with a delay of 3.5 chord lengths of travel when stalling and 7 when recovering. A quick pull can overshoot the stall for a moment, and a stalled wing needs the nose lower than you would think. The strip then blends the two states:

```math
c_l = f\,c_{l,attached} + (1-f)\,1.1\sin 2\alpha
```

```math
c_d = f\,(0.0095 + 0.010\,c_{l,attached}^2) + (1-f)\,(0.03 + 1.75\sin^2\alpha)
```

These work at any angle, including backwards and falling flat, so nothing blows up in a tumble.

![Full flap lifts a third more, then both stall to the same level](plane-lift-curve.png)

*Worked out with this document's strip model, propeller stopped, steady air*

The flapped wing stalls more sharply. That is the warning to put in the training notes: full flap gives a slower approach but a quicker drop.

### Induced drag

A wing that lifts also pushes air down, which tilts its lift backwards. Work out one angle for each half from its average lift, smoothed over 1.5 chord lengths:

```math
\alpha_{induced} = \frac{\bar C_L + 2\,(C_{L,half} - \bar C_L)}{\pi\, AR\, e}\; k_{ground}, \qquad AR = 7.7,\; e = 0.80
```

The strip uses the lowered angle, and its lift acts at a right angle to that lowered air. Induced drag then appears by itself; never add it a second time.

### Twist

Each strip also has a nose-down twist, c\_m = -0.05, or -0.37 with full flap. As it stalls, the lift moves back towards mid-chord. That is why the nose drops at the stall.

## Tail, fuselage and control surfaces

The tail uses the same strip method as the wing: 8 strips across the tailplane and 4 up the fin. It works in air the wing and propeller have already changed.

|  | Tailplane | Fin |
| --- | --- | --- |
| Area | 6.6 m² (4.9 m span) | 3.3 m² (2.0 m high) |
| Distance behind the centre of gravity | 6.2 m | 6.0 m |
| Volume ratio | 0.78 | 0.049 |
| Lift slope for each radian | 3.9 | 3.2 |
| Stall angle | 17° | 20° |
| Moving part | Elevator, 25° up and 20° down | Rudder, ±25° |
| Effect of 1° of movement | 0.62°, falling at large angles | 0.60° |

### Downwash

The wing’s downwash reaches the tail and pushes it down. It arrives late, by the time the air takes to travel 6 m, and that delay damps quick pitching.

```math
\varepsilon = \frac{1.7\,\bar C_L}{\pi\, AR}\,(0.4 + 0.6\,k_{ground})
```

The tailplane is set 1.5° nose-down. In cruise the elevator then sits within 3° of neutral.

### Fuselage

| Effect | Starting value |
| --- | --- |
| Drag area, with gear and struts | 0.95 m² |
| Side force | 2.5 m² × airspeed × side speed, plus 9 m² × side speed squared |
| Pitch moment, turns the nose away from the air | 13 m³ × q × sin α cos α |
| Yaw moment, turns the nose away from the air | 22 m³ × q × sin β cos β |
| High wing’s levelling effect | 16 m³ × q × sin β cos β |

Here q is half the density times airspeed squared. The two “away” moments are why a tail is needed at all; leave them out and the aircraft feels as if it runs on rails.

### Control surfaces

- **Speed of movement:** 60° a second, flaps 8° a second.
- **Heavy controls at speed.** The air resists a surface in proportion to q. Above 200 km/h the most a pilot can move the elevator shrinks; at 300 km/h it is about 40%. This stops a keyboard player folding the wings.
- **Trim:** pitch, roll and yaw trims shift the neutral point, each up to 30% of travel. Pitch trim moves at 4% a second while held.
- **Damage:** a surface can jam where it is, go slack, or tear off.

## Propeller, slipstream and engine

Thrust comes from engine power and airspeed by one equation, so there are no propeller tables to tune. At take-off power it gives 11.5 kN standing still and 6.4 kN at 216 km/h.

### Thrust

The propeller speeds up the air by *v* at the disc. With disc area A = 5.73 m², find v from the power, then the thrust:

```math
\eta P = 2 \rho A\,(V + v)^2\, v, \qquad T = 2 \rho A\,(V + v)\, v
```

η is what the blades lose to drag: 0.66 standing still, rising to 0.86 at 160 km/h. Eight steps of Newton’s method solve it, and last step’s answer is a good first guess, so two are enough in the game.

| Airspeed (km/h) | 0 | 72 | 144 | 216 | 288 |
| --- | --- | --- | --- | --- | --- |
| Thrust at 500 kW (kN) | 11.5 | 9.8 | 8.2 | 6.4 | 5.1 |

### Slipstream

The wash is why the rudder works before the aircraft is moving.

- The air ends up 2v faster behind the propeller: 57 m/s extra at take-off power, 14 m/s in a fast cruise.
- Inner wing strips get 1.1 v, the middle of the tailplane 1.6 v, the lower half of the fin 1.6 v and the upper half 0.5 v.
- Power on, the wing stalls later and the elevator bites harder. Close the throttle in the flare and both fade.

### Side effects of the propeller

The propeller turns clockwise seen from the cockpit. Each effect is small; together they are what the rudder pedals are for.

| Effect | When | What the pilot feels | Model |
| --- | --- | --- | --- |
| Torque | High power | Rolls left | Power ÷ shaft speed, 60% of it (the wing gets some back from the swirl) |
| Swirling wash | High power, low speed | Yaws left | Side speed on the fin, from the torque |
| Uneven blades (P-factor) | High power, nose high | Yaws left | 0.35 × thrust × radius × α |
| Gyroscope | Quick pitching | Nose up yaws right | Blade inertia 6.5 kg·m² × shaft speed × pitch rate |

With full power and no rudder at all, the simulator swung 21° left and 5 m off the centreline in 4.9 s. That is lively but catchable.

### Engine

A single free turbine, built from the Waler’s `turbine.lua`: 500 kW at sea level for five minutes, 375 kW all day.

- **Start:** about 12 s from the starter to idle. Needs fuel and battery.
- **Lag:** 2.5 s from idle to full power, 0.6 s for small changes. Pilots carry some power on the approach for this reason.
- **Thin air:** power falls with density to the power 0.8.
- **Fuel:** 0.35 kg for each kWh plus 25 kg/h to stay alight. At 375 kW that is 156 kg/h, about 2.5 hours on full tanks.
- **Heat:** more than five minutes at take-off power, or a hot start, wears the engine.

### Propeller control

| Lever | Blade angle | Use |
| --- | --- | --- |
| Power, forward half | Governor holds 2,000 rpm | Flight |
| Power, ground range | Flat, then negative | Taxi, slow down, back up. Up to 6 kN of reverse |
| Feather | Edge-on to the air | Engine failure |

Reverse is locked out unless both main wheels are on the ground. A dead engine with the blades left flat drags like an open parachute: about 0.75 m² of drag area, against 0.09 m² feathered.

## Stall, spin and ground effect

The stall is not a special case in the code. It happens when enough strips lose their smooth air, and everything a pilot feels follows from that.

### What a stall should feel like

1. **Warning.** A horn sounds 5% to 10% above the stalling speed, when the inner strips reach 14°.
2. **Buffet.** As the attached share of the inner strips falls below 0.9, shake the tail with small random forces, scaled by the share lost. Real force on real nodes, so the camera and the stick feel it too.
3. **Break.** Lift falls, the centre of lift moves back and the nose drops.
4. **Recovery.** Ease the stick forward and the air re-attaches, a little later than it left.

With the stick held fully back and wings level, the simulator mushes down at about 4 m/s with flaps up and 6 m/s with full flap. It does not drop out of the sky, which suits a bush plane.

### Wing drop and spin

One wing stalls first when there is yaw, roll or a lowered aileron. That wing loses lift and gains drag, which rolls and yaws the aircraft towards it. The strips produce this without extra code.

**What the simulator showed.** At normal balance, full back stick with full rudder gives a steep spiral, not a true spin. With the load far back it rolls off at 74° to 111° a second. Every case recovered in under a second, with the standard inputs or with hands off.

**What it did not show.** I could not produce a steady, developed spin, so the model has not been proven there. Two likely reasons: the tail strips do not lose air behind the stalled wing, and the fuselage damping is generous. For the first build this is a good fault to have. If you later want real spins, blank the fin and tailplane when α passes 25° and test again.

### Ground effect

Close to the ground the wing cannot push air down as freely, so induced drag falls. Multiply the induced angle by:

```math
k_{ground} = \frac{(16 h/b)^2}{1 + (16 h/b)^2}
```

h is the height of the **wing** above the ground, not the wheels.

| Wing height (m) | 2.5 (wheels on the ground) | 4 | 7 | 14 |
| --- | --- | --- | --- | --- |
| Induced drag left | 88% | 95% | 98% | 100% |

A high wing gets only a small float. The tail feels it more: less downwash means the nose wants to drop in the flare, so the pilot keeps pulling.

Find the height with one ray straight down from the wing’s middle, 20 times a second. Do not use the map’s terrain height, which misses bridges and buildings.

## Landing gear and ground handling

The gear is ordinary BeamNG suspension: real wheels, springs and dampers. The flight code adds nothing on the ground except steering and brakes.

### Layout

Positions are from the centre of gravity, with the gear hanging free.

|  | Nose wheel | Each main wheel |
| --- | --- | --- |
| Forward or back | 3.61 m ahead of origin | 1.25 m behind origin |
| Left or right | Centre | 1.50 m |
| Down to the ground | Measure loaded | Measure loaded |
| Share of the weight | 18% | 41% |
| Spring | 32 kN/m | 75 kN/m |
| Damper | 3.0 kN·s/m | 6.5 kN·s/m |
| Travel | 0.35 m | 0.40 m |
| Tyre | 0.55 m across, soft | 0.75 m across, soft |

- **Damping** is about 35% of critical, so it settles in one bounce.
- **Static sag** is 0.15 m. A 3 m/s arrival with the wing still carrying the weight uses about 0.27 m.
- **Harder than that** the leg reaches a stiff stop. Aim for the leg to bend for good above 4 m/s and fold above 6 m/s.
- **Main legs** are springy and lean out, so they spread as they load. Allow for the tyres scrubbing sideways.

### Clearances to check in the model

- **Propeller.** The parked hub is 1.605 m above ground. The swept radius of about 1.35 m leaves approximately 0.255 m. Check nose compression and pitch together because the propeller sits 1.09 m ahead of the nose axle.
- **Tail.** The boom must clear the ground at 14° nose-up, because a full-flap landing needs about 10°.
- **Tipping.** The aircraft tips over a front corner at 0.79 g sideways. Soft tyres on dirt slide first; watch for it on tarmac.

### Steering and brakes

- **Nose wheel:** ±35° from the rudder pedals below 15 km/h, fading to ±5° by 60 km/h. Off the ground it centres.
- **Brakes:** about 0.45 g at full weight, main wheels only, with separate left and right brakes for tight turns.
- **Parking brake:** on when spawned and when the pilot leaves.
- **Weight on wheels:** a wheel counts as down after 0.1 s of load. It unlocks reverse and switches the assists to ground rules.

### Surfaces

Use BeamNG’s own ground types for grip and drag. In the simulator, soft grass at full weight added 31 m to the take-off run. Mud, sand and snow should each be tried once in the game, since soft ground is the point of this aircraft.

## Controls, assists and force feedback

Every control is a named action in our own Controls group, listed together and each marked **Axis** or **Button**. The Waler taught us that players cannot find them otherwise.

### Actions

| Action | Kind | Keyboard | Gamepad |
| --- | --- | --- | --- |
| Elevator | Axis | Up, Down | Left stick |
| Aileron | Axis | Left, Right | Left stick |
| Rudder and nose wheel | Axis | A, D | Right stick |
| Power | Axis, also up and down keys | W, S | Triggers |
| Flaps down, up | Button | F, G | D-pad |
| Elevator trim | Button, also an axis | Page Up, Page Down | None |
| Rudder and aileron trim | Button | Unbound | None |
| Wheel brakes | Axis | Space | Button |
| Left brake, right brake | Axis | Unbound | None |
| Parking brake | By itself, when stopped with the power closed | None | None |
| Engine start and stop | Button | I | Button |
| Reverse | Less power, held with the lever closed on the ground | S | Left trigger |
| Feather | Button | Unbound | None |
| Assisted / Simulation | Button | N | None |
| Realistic | Button | Shift+N | None |
| Autopilot | Button | J | None |
| Cargo hatch | Button | O | None |

The test aircraft has these, except rudder and aileron trim, separate brakes, feather and autopilot. The keys it shares with the Waler are the same.

### Input shaping

- **Joystick axes** go straight through. The player’s own curve in BeamNG’s Controls is the only one. No smoothing.
- **Keys** move the stick at a limited rate: full travel in 0.5 s, back to centre in 0.35 s, slower at high speed.
- **Two inputs on one control.** The last device moved wins. They must never add together, which made the helicopter choppy.
- **Power lever.** It stays where it is put. Keys and a self-centring axis nudge it; a throttle axis sets it.
- **Joysticks bound from the start.** `inputmaps/<vendor and product id>.json` binds a known joystick: the Moza AB6 is the stick, and a Thrustmaster A320 stick is the power and rudder. There is no file for joysticks in general, because the game adds it to a known one's and two sticks would then fight over one control.

### Three modes

| Mode | Stick means | Extra help | For |
| --- | --- | --- | --- |
| Assisted (default) | Bank up to 50°, flight path angle | Self-levelling, rudder coordination, stall protection, auto trim | Keyboard |
| Realistic | Surface positions | Angular rate damping, manual trim | Gamepad |
| Simulation | Surface positions | Manual trim, partial local spar loads | Joystick |

See [shared flight modes](FLIGHT_MODES.md) for bindings, wind sampling, structural load limits and validation.

### Assist loops

Angles are in radians and rates in radians a second. Positive elevator is nose-up here. Every output is multiplied by (45 ÷ airspeed)², at most 2, because the surfaces bite harder with speed.

```math
\delta_{ail} = 0.9\,(\phi_{want} - \phi) - 0.12\,p
```

```math
\delta_{ele} = 1.2\,(\theta_{want} - \theta) - 0.5\,q + 0.8\int(\theta_{want} - \theta)\,dt
```

```math
\delta_{rud} = 0.6\,\beta - 0.4\,\left(r - \frac{g}{V}\sin\phi\right)
```

I flew these in the simulator with a 30° bank command. It reached the bank in 1.5 s with no overshoot worth noting, held height within 5 m at 180 km/h, and within 9 m at 137 km/h. Slip stayed under 7°. The gains are a tested start, not a finished feel.

- **Stall protection** lowers the wanted nose angle as α passes 12°, and won’t ask for more than 15°. It is off below 3 m so the flare works.
- **Integrals** freeze on the ground and when a surface is at its limit.
- **Changing mode** in flight starts from the present stick and trim, so nothing jumps.

### Autopilot

Height hold, heading hold, and “fly to the job marker”, with bank kept to 25°. Moving the stick more than 10% switches it off with a sound.

### Force feedback joystick

The wanted force is simple: the centre moves with trim, and the stick gets stiffer with airspeed.

```math
F_{stick} = K\,\frac{q}{q_{cruise}}\,(s - s_{trim}) + F_{buffet}
```

**The catch.** From reading the game’s `hydros.lua`, force feedback is tied to the steering, accelerate and brake actions only, and it takes one force. A two-axis joystick such as the Moza AB6 needs pitch and roll. So:

1. Ship the plane with normal axes. The AB6’s own centring spring from its software works from day one.
2. Publish airspeed, trim, buffet and G on the vehicle’s electrics.
3. Later, a small helper program on the player’s PC could read those and drive the joystick. That is a separate job and needs a real AB6 to test.

## Performance check

I wrote a small simulator with these formulas and flew it outside the game. The design meets its targets on paper: 120 km/h clean stall, 238 km/h cruise and about 450 m to clear a 15 m obstacle at full weight.

All figures are for sea level, still air and a perfect pilot. **None of it has flown in BeamNG yet.**

### Speeds

| Weight | Stall, flaps up | Half flap | Full flap | Cruise at 375 kW | Level at 500 kW |
| --- | --- | --- | --- | --- | --- |
| 1,900 kg | 98 km/h | 88 | 84 | 247 km/h | 274 km/h |
| 2,300 kg | 108 km/h | 97 | 92 |  |  |
| 2,800 kg | 120 km/h | 107 | 101 | 238 km/h | 268 km/h |

Stall speeds are with the engine idling. Power lowers them further, because the wash blows over the inner wing.

| Limit | Speed |
| --- | --- |
| Approach, full flap, full weight | 131 km/h |
| Flaps down, highest | 160 km/h |
| Full control movement, highest (3.8 g) | 233 km/h |
| Never exceed | 300 km/h |

### Power needed for level flight

| Speed (km/h) | 122 | 137 | 151 | 180 | 216 | 252 | 270 |
| --- | --- | --- | --- | --- | --- | --- | --- |
| 1,900 kg (kW) | 106 | 114 | 127 | 172 | 265 | 398 | 482 |
| 2,800 kg (kW) | 190 | 181 | 184 | 217 | 301 | 429 | 510 |

At full weight, flying slower than about 140 km/h needs **more** power, not less. This is the back of the power curve, and it is the clearest proof that induced drag is right.

### Climb and glide

|  | 1,900 kg | 2,800 kg |
| --- | --- | --- |
| Best climb, flaps up | 12.0 m/s at 158 km/h | 6.8 m/s at 166 km/h |
| Best climb, half flap | 10.7 m/s | 5.8 m/s |
| Glide, blades feathered |  | 9.2 to 1 at about 150 km/h |

### Take-off and landing

|  | Ground run | Over a 15 m obstacle |
| --- | --- | --- |
| Take-off, 1,900 kg, half flap, tarmac | 94 m | 233 m |
| Take-off, 2,800 kg, half flap, tarmac | 223 m | 450 m |
| Take-off, 2,800 kg, half flap, soft grass | 254 m | 481 m |
| Take-off, 2,800 kg, no flap, tarmac | 307 m | 623 m |
| Landing, 1,900 kg, brakes | 125 m | 381 m |
| Landing, 1,900 kg, brakes and reverse | 63 m | 319 m |
| Landing, 2,800 kg, brakes | 235 m | 385 m |
| Landing, 2,800 kg, brakes and reverse | 136 m | 286 m |

Players are not perfect, so plan jobs for a **600 m strip** at full weight and 400 m when empty.

### Handling

| Motion, 2,800 kg | At 137 km/h | At 216 km/h | Good? |
| --- | --- | --- | --- |
| Roll starts in (time constant) | 0.18 s | 0.11 s | Crisp |
| Nose bob after a pull (short period) | 1.9 s a cycle, 50% damped | 1.4 s, 54% | Well damped |
| Tail wag (Dutch roll) | 3.8 s, 29% | 2.7 s, 24% | Yes; automatic rudder calms it |
| Slow rise and fall (phugoid) | 21 s, 8% | 32 s, 14% | Normal; the pilot never notices |
| Slow drift into a turn (spiral) | Doubles in 23 s | Fades away | Easy to hold |

Full aileron rolls at 40° a second at 122 km/h and 72° a second at 216 km/h.

### Crosswind

| Steady crosswind on approach | Rudder needed | Aileron needed |
| --- | --- | --- |
| 23 km/h | 8° | 3° |
| 34 km/h | 12° | 4° |
| 41 km/h | 16° | 4° |

The rudder has 25°, so 40 km/h is a fair limit with some left for gusts.

### Cost to the computer

One full force calculation took about 4 millionths of a second in LuaJIT here. At 2,000 a second that is about 1% of one processor core, before the game’s own cost of pushing the nodes.

## Damage, cockpit, sound and cameras

### Damage

The rule: a part stops working because its metal broke, not because a health number ran out.

| What breaks | How we know | What happens |
| --- | --- | --- |
| Wing strip | Its spar beams broke, or its nodes bent out of place | Its lift fades with the damage; drag stays |
| Outer wing | Joining beams broke | That piece flies by itself; the aircraft rolls towards it |
| Strut | Beam broke | The wing bends up and usually fails under load |
| Tailplane or fin | As the wing | Nose drops, or the tail swings |
| Control surface | Hit or bent nearby | Jams, goes slack, or tears off |
| Propeller | Hub hits something, or tip height is below zero | Blades shorten in steps; it shakes and loses thrust; a hard hit stops the engine |
| Engine | Mount bent, overheated, or no fuel | Loses power, smokes, burns |
| Fuel tank | Wing root broken | Leaks, and can burn |
| Gear leg | Beam broke | Folds; the propeller or wing hits the ground |

Three lessons from the Waler:

- **Sense a strike by contact and depth, not by one hard jolt.** A clipped pole should cost performance, not the whole propeller.
- **Never let one event destroy the aircraft** unless the metal itself failed.
- **Repair resets everything:** strips, jams, blade length, leaks and gauges.

**Built, 26 Dec** (`earthFreightPlane/damage.lua`, `efPlaneFlight.lua`, the joints in the jbeam):

- The beams bend by themselves. Each frame the controller compares where the wing, tip, tail, nose and window nodes are with where they belong, seen from the cabin floor. Health falls as a part bends, and past a set distance its joint, a break group, is broken and the piece falls away. No single beam can tear a wing off.
- Each wing can lose its outer part at 4.75 m, between the flap and the aileron, or the whole wing. Flaps, ailerons, elevator and rudders hang on nodes of their own piece, so they leave with it. Torn nodes are no longer pushed.
- The game's nodes are far apart, so a thin pole could slip between them. A ray along each wing feels for one. Below 13 m/s it does nothing, and one knock never tears anything off.
- The propeller is felt with three rays a frame and uses the Waler's blade rules. Contact with other vehicles is not felt by the rays, only by bent metal.
- Without a tip the aircraft holds level with about two thirds of full opposite stick. Without the tail or a wing it can't be flown.
- A torn wing leaks its half of the fuel at 2 litres a second. In the frame calculation a 3 m/s touchdown with a full load only flattens the bump stops a little and it stands as before. From about 4 m/s the legs stay bent and lower, and at 8 m/s they collapse and the propeller hits the ground.
- **What ends a hire.** The career calls it a crash at 15,000 new damage within 2 s (`heli.crashed`), so knocks over a flight don't add up to one. A lost wing or tail is enough by itself; a dead engine or propeller is not. On its wheels, the ground touching only the last tenth of a blade does nothing.
- Not built: jammed surfaces, fire and smoke, and overheating.

### Cockpit

Two seats, a stick each, and big side windows with slim pillars. The gauges are round dials with moving needles:

- Airspeed with coloured arcs, artificial horizon, altimeter, climb rate, heading, slip ball.
- Turbine power, propeller rpm, exhaust heat, fuel, battery.
- Flap position, trim position, cargo door light, stall light.

Levers, switches, pedals and both sticks move with the controls. The clickable ones are the engine switch, battery, flaps, trim wheel, cargo doors and lights.

**Built, 26 Dec** (`tools/blender/jahash_gauges.py` lists every dial, `jahash_dash.py` builds the dash, `make_jahash_dials.py` draws the faces):

- Six big dials for the pilot, nine engine and system gauges in the middle, and speed, height and a clock for the passenger. Every needle is a prop turned by an electrics value, so other players and the passenger see the same.
- The slip ball hangs where a weight on a string would: gravity less the aircraft's own acceleration, smoothed over 0.35 s.
- `earthFreightPlane/gauges.lua` works out exhaust heat, oil and volts with the Waler's maths.
- Lights: stall, engine, oil, fuel low, hatch, brake.
- The model's cowling ran back over the pilots' laps as a closed lid. `jahash_dash.py` opens it behind the firewall and lines the sides.
- The gauge needles, the cabin lining and some stripes faced the wrong way, and the game does not draw a face from behind. Blender's pictures hide this, so `tests/test_model_faces.py` checks it.
- The power lever (`efj_power_lever`) leans 26° back at idle and 26° forward at full, and behind idle in reverse, by the electrics value `efj_lever`. A scale beside it marks each quarter, red at full and yellow for reverse.
- The propeller blur has three layers of disc and yellow tip ring: the first comes in at 500 rpm, the second at 35% power and the third at 75% (`efj_blur`, `efj_blur_mid`, `efj_blur_full`).
- The career HUD shows the lever in percent with a bar, and the engine's own power as a mark on it (`power` and `engine` in `EarthFreightFlightMode`).
- Two yokes slide 6 cm either way with the elevator and turn 45° either way with the ailerons. A part can only be moved by one value, so each yoke is drawn in 13 places along its travel, each turning with `efj_aileron`; only the place nearest `efj_elevator` is seen, by swapping in real materials while `efj_yoke_k` is 1.
- The flap lever (`efj_flap_lever`) goes to the chosen notch at once, 0, 0.5 or 1, and leans 44° from up to full. The flaps follow at their own speed.
- Not built: moving pedals, a battery switch, a trim gauge and clickable switches.

### Sound

Our own recordings, made by script like the Waler’s.

| Sound | Follows |
| --- | --- |
| Propeller | Shaft speed and blade load; sharper in ground range |
| Propeller at full power | A rasping saw at the blade beat with cracking tips; fades in from 30% power |
| Propeller at idle | A hollow, airy whup; gone by half power |
| Wind-down | A breath and whistle off the turbine while the power is falling |
| Turbine whine | Engine core speed, rising well above idle pitch with power |
| Wind | Airspeed squared, plus slip and open doors |
| Buffet and stall horn | Attached share of the inner strips |
| Flap motor, door motor, door latch | Their movement |
| Tyres, gear creak, touchdown | The game’s own |

### Cameras

- **Outside:** the game’s orbit camera, with a lazy follow that shows the bank.
- **Pilot and passenger seats:** the driving camera, with the normal small head movement and look into the turn.
- **Cargo bay, wing tip, tail:** fixed cameras for watching a load and for landing.

## In the trucking career

The Jahash is the light, fast freighter: small urgent loads over long distances, where a strip exists at both ends.

### Where it sits

|  | EF-3 Jahash | EF-2 Waler |
| --- | --- | --- |
| Cargo weight | 920 kg with full tanks | 7,500 kg |
| Cargo boxes | 3 L (48 slots, 1,200 kg) | 3 XL (384 slots) |
| Landing | 400 to 600 m strip | Anywhere flat |
| Price | **Proposal: $900,000** | $2,400,000 |
| Licence | Pilot, $50,000 | Pilot, $50,000 |
| Range | About 500 km with a reserve |  |

Three full boxes weigh more than full tanks leave room for. The cargo screen must show both limits. Fewer litres means more freight, at 0.85 kg for each litre left out.

### Hooking it in

1. Add it to the Aircraft yard list in `carYard.lua` and to the aircraft list in `licence.lua`. Buying, trade-in and the licence check then work as they do for the Waler.
2. Done in the test aircraft: the game’s own L cargo boxes, each in its own slot.
3. Add a parts list from day one: doors, seats, long-range tanks, big tyres, wheel fairings, paint.
4. **Strips.** Give jobs a landing place: real airports and airfields from the map where they exist, otherwise a long straight clear stretch. Load and unload within 150 m of it.
5. **Pay.** Same rules as trucks. Measure distance by road, so flying saves time instead of losing pay.
6. Add a “Flying the Jahash” section to the help page.

### Multiplayer

- The flight code runs only on the pilot’s machine. Everyone else sees BeamMP’s node positions.
- Send what others should see through electrics: propeller speed, surface positions, flaps, doors, lights, smoke.
- On other players’ machines the controller must apply no forces, or the two will fight.
- At 240 km/h the plane moves 67 m each second, so check how smooth it looks from another truck.

### Keeping it fast

- Target: under 2% of one processor core for the flight code, node pushes included.
- No new tables, strings or closures inside `update(dt)`.
- Parked with the engine off and the wind light, run the strips once a frame instead of every step.
- Aircraft in the distance that nobody flies should not run the flight code at all.

## Tuning tables

These are the starting values, each a one-line setting at the start of its file. The simulator used the same ones.

### Shape and position

Concept 05 stations use Blender coordinates. Subtract each aft station from the loaded CG station for its forward arm.

| Part | Aft (m) | Height (m) |
| --- | --- | --- |
| Wing quarter chord | -0.06 | 2.856 at root |
| Tailplane lift line | 6.54 | 2.49 |
| Fin lift line, middle | 6.64 | 2.90 |
| Propeller hub | -4.70 | 1.605 |

### Wing strips, each side

| Strip | Middle, from the centreline (m) | Twist from the root | Moving part | Propeller wash |
| --- | --- | --- | --- | --- |
| 1 | 0.37 | -0.1° | None | Yes |
| 2 | 1.10 | -0.4° | Flap | Yes |
| 3 | 1.83 | -0.6° | Flap | No |
| 4 | 2.56 | -0.9° | Flap | No |
| 5 | 3.29 | -1.1° | Flap | No |
| 6 | 4.02 | -1.4° | Flap | No |
| 7 | 4.75 | -1.6° | Aileron | No |
| 8 | 5.48 | -1.9° | Aileron | No |
| 9 | 6.21 | -2.1° | Aileron | No |
| 10 | 6.94 | -2.4° | Aileron | No |

Each strip is 0.73 m wide and 1.39 m².

### Other values the sections above do not list

| Setting | Value |
| --- | --- |
| Aileron drag at the strip | 0.012 for each radian |
| Tail and fin smooth drag | 0.011 |
| Tail stall response | 0.05 s |
| Fuselage yaw damping | 37 × airspeed × yaw rate, plus 101 × yaw rate squared (N·m) |
| Fuselage pitch damping | 28 × airspeed × pitch rate (N·m) |
| Fuselage vertical drag area | 7 m² |
| Swirl reaching the fin | 35% of the full swirl speed |
| Propeller side force when nose-high | 0.25 × thrust × α |
| Elevator effect lost at full travel | about 33% |

### If it feels wrong

| What you feel | Change first | Not this |
| --- | --- | --- |
| Nose too twitchy | Centre of gravity forward 3% | Slower elevator |
| Won’t flare | Elevator effect, then balance | More wing lift |
| Floats forever | Flap drag, then idle thrust | Extra drag on everything |
| Rolls too slowly | Aileron effect | Less roll inertia |
| Tail wags | Automatic rudder, then fin area | Extra yaw damping |
| Swings hard on take-off | Swirl share | Turning torque off |
| Drops too suddenly at the stall | Stall width 1.3° to 2° | Higher stall angle |
| Too fast in cruise | Fuselage drag area | Less power |
| Shakes when parked | Check forces are pushed every step | Heavier nodes |
| Wing wobbles | Bracing, then damping | More stiffness alone |

## Tests, build order and risks

Build the flight code and its tests first, then a plain grey test airframe, and the good-looking model last. Fixing the physics is cheap while the model is still boxes.

### Automatic tests

| Test | Passes when |
| --- | --- |
| Force direction | Right aileron rolls right, back stick lifts the nose, right pedal swings right |
| Mirror | A mirrored state gives exactly mirrored forces |
| Stall speeds | Within 3% of the performance table |
| Cruise, climb, glide | Within 5% |
| Take-off and landing | Within 10% |
| Motions | Each stays stable or slow, as in the handling table |
| Any attitude | 10,000 random states give no error and no silly force |
| Stall and recovery | Lets go and flies again within 100 m of height |
| Energy | Engine off in still air, total energy never grows |
| Force split | Spar forces add back to the strip’s force and twist |
| Broken wing | Rolls towards the missing side |
| Weight, balance, inertia | Read from the jbeam, within the limits |
| Bracing | Every node held in three directions |
| Controller | Flies the finished file against a pretend game, zero forces for other players |
| Speed | Time per call stays under the limit |

### Build order

1. **Flight core and tests.** Done when every performance test passes outside the game.
2. **Test airframe.** Grey boxes, real nodes, gear and wings. Done when it taxis, flies a circuit, and sits still when parked for ten minutes.
3. **Controls and assists.** Done when a new player takes off and lands on a keyboard in ten minutes.
4. **Damage.** Done when a wing can come off without the game stuttering.
5. **Blender model.** Outside, doors, cockpit, textures, gauges.
6. **Sound, cameras, effects.**
7. **Career.** Yard, licence, cargo, strips, help page.
8. **Online trial**, then release.

Each step is its own pull request. The plane stays out of the Aircraft yard until step 7, so players never buy a half-finished one.

### First flight checklist in the game

- [ ] Parked, engine off: no creep, no shake.
- [ ] Taxi and turn both ways, brake to a stop, reverse.
- [ ] Take off, and compare the run with the table.
- [ ] Cruise at 375 kW, and compare the speed.
- [ ] Stall with flaps up and full; note the speed and which wing drops.
- [ ] Pull hard at 230 km/h: the wings flex and hold.
- [ ] Land on tarmac, grass and dirt.
- [ ] Clip a pole with a wing tip.
- [ ] Change assist mode in a turn.
- [ ] A second player watches from the ground.

### Risks

| Risk | Sign | Answer |
| --- | --- | --- |
| Wing flex and lift feed each other (flutter) | Tips buzz as speed rises | Lift follows the frame fit, not single nodes; add damping |
| Pushing about 60 nodes every step is slow | Frame rate drops | Fewer nodes per strip; run far strips every second step |
| Gravity or density read wrongly on real-world maps | Sinks or floats | Read both from the game; test at a high strip |
| Too hard on a keyboard | Players crash on landing | Easy mode does the flare |
| Not enough strips on some maps | Jobs can’t start | Offer it only where two landing places exist |
| No true spin | Pilots ask for one | Blank the tail in deep stall, later |
| No two-axis force feedback in the game | AB6 owners notice | Its own spring first, a helper later |

### Choices for you

- **Name:** settled as EF-3 Jahash.
- **Price:** $900,000 is a proposal.
- **Real spins:** the plan leaves them out of the first version.

## Sources

I read these as search summaries, not in full, because this workspace cannot open outside web pages. Open the originals before copying any number from them.

- **Whole-envelope wing and tail model:** [Selig, full-envelope aerodynamics in real time (2010)](https://m-selig.web.engr.illinois.edu/pubs/Selig-2010-AIAA-2010-7635-FullEnvelopeAeroSim.pdf).
- **Propeller and slipstream:** [Selig, propeller and slipstream effects in real time (2010)](https://m-selig.web.engr.illinois.edu/pubs/Selig-2010-AIAA-2010-7638-PropAeroSim.pdf) and [Khan and Nahon, slipstream model (2015)](https://bvbvf1.bib-bvb.de/vufind/PrimoRecord/cdi_aiaa_journals_10_2514_1_C033118).
- **Wing section past the stall:** [NACA TN 3361, 0° to 180° (1955)](https://ntrs.nasa.gov/citations/19930084501). It reports a second lift peak near 45° and a drag coefficient near 2.0 at 90°.
- **Turbulence:** [Dryden wind turbulence model](https://www.mathworks.com/help/aeroblks/drydenwindturbulencemodelcontinuous.html).
- **Flying technique, stalls and ground effect:** [FAA Airplane Flying Handbook](https://www.faa.gov/sites/faa.gov/files/regulations_policies/handbooks_manuals/aviation/airplane_handbook/01_afh_front.pdf).
- **Size check against a real utility turboprop:** [Pilatus PC-6 fact sheet](https://pc-6.com/vPilatus-Fact%20Sheet.pdf). At the same 2,800 kg it lists 30.15 m² of wing, stalls of 107 and 96 km/h, and 440 m over a 15 m obstacle. Ours, with a slightly smaller wing, comes out at 120, 101 and 450.
- **BeamNG’s triangle aerodynamics:** [BeamNG documentation, triangles](https://documentation.beamng.com/modding/vehicle/sections/triangles/).

The update rates, force calls and force feedback limits come from reading the game’s own Lua files. The tuning values are my own engineering estimates, checked with the simulator.
