# Tandem-rotor heavy-lift helicopter: design document

25 December 2026 · MadMerick

The living copy of this document, with its diagram and chart, is the Claude Doc [here](https://claude.ai/artifact/TMQB92HMDwrnzYUqRgssip). This file is a snapshot of it.

## EF-2 Waler Lifter

![Orange and charcoal Earth Freight Lifter with the rear ramp lowered, cargo bay and twin-seat cockpit](ef-2-lifter.png)

*AI-generated concept artwork. Use it for the shape, colours and materials. The dimensions and hub coordinates below govern the Blender model.*

## Overview and goals

We will build our own tandem-rotor heavy-lift helicopter, shipped inside the trucking mod, so the Heli tab no longer depends on a third-party mod offline or on the Hover Rhino online. Its name: **EF-2 Waler** (an original design; no Boeing or Chinook names, badges or exact shapes).

What it is for in the game:

- **Scouting and hire**: replaces the hired helicopter on the Heli tab, for the same hire fee and the same Back to my car flow.
- **Heli beacons**: picking up the signal of a “don’t ask questions” job while flying, as today.
- **Sling-load freight (new)**: lift a container, crate or small vehicle on a hook and fly it to places trucks cannot reach. This is the reason to pick a heavy lifter over a light helicopter.
- **Online**: one vehicle for single player and BeamMP, so the Hover Rhino can retire or stay as a joke option.

Design goals, in priority order:

1. **Flies well on a keyboard and a gamepad**, with assists on by default. Most players have no joystick.
2. **Believable physics**: real rotor thrust, torque, inertia, ground effect, translational lift and autorotation, simplified where the game cannot afford the real thing.
3. **Stable in BeamNG**: no exploding jbeam, no rotor blades colliding, no shaking at 2,000 physics steps a second.
4. **Testable outside the game**: all flight maths in plain Lua with no game calls, tested like `earthFreightHover.lua` is today.
5. **Our own art**: our own model, textures and sounds, nothing copied from any other mod.

The core decision this document makes: **the rotors are simulated in Lua as rotor discs that push on the airframe, not as spinning jbeam blades**. Section 2 explains why physical spinning blades do not work for two overlapping rotors, and section 7 gives the replacement.

## Ways to make a helicopter fly in BeamNG

There are two ways to make a helicopter fly in BeamNG, and we pick the second: **physical blades** that the game’s own aerodynamics lifts, or **scripted rotor discs** whose forces Lua works out and pushes into the airframe.

### Physical blades

The blades are jbeam nodes on a `rotators` entry (a wheel with no tyre), spun by a powertrain shaft. Each blade is a few nodes and two or three aero triangles, and BeamNG’s triangle aerodynamics makes the lift. Blade pitch is changed by hydros pushing a “swashplate” node, which pulls on each blade’s trailing edge.

| Good | Bad |
| --- | --- |
| Real torque, rpm and blade loss come for free | Coarse blades need lift and drag multipliers of 50 or more, so numbers are found by trial, not designed |
| Real blade pitch: more collective really adds drag and slows the rotor | Blades need soft flap and lead-lag beams or they shake the airframe |
| A blade really breaks off in a strike | Two overlapping rotors drift out of phase and their blades hit each other |
|  | Hard to test outside the game |

### Scripted rotor discs (our choice)

Lua works out each rotor’s thrust, drag and torque from proper rotor theory and pushes them into a stiff rotor head on the airframe. The blades are a visual mesh spun by Lua.

| Good | Bad |
| --- | --- |
| Two rotors can overlap: there are no blades to collide | Torque, rpm and blade strikes must be written by us |
| Every number means something physical, so tuning follows real data | More code to write up front |
| Steady at 2,000 physics steps a second: the jbeam never moves for control |  |
| The maths is plain Lua, tested outside the game like the Hover Rhino |  |
| Same behaviour online and offline |  |

### Lessons to keep from any BeamNG helicopter

- **A small Lua mixer** between the player and the rotors turns stick and collective into rotor commands. Keep that shape.
- **Assist modes as a selectable part** (off, rate hold, attitude hold) work well; switch them off on the ground.
- **Vehicle-specific input actions** give named Collective, Cyclic and Pedal bindings instead of borrowing throttle and steering.
- **A car engine fakes a turboshaft badly**: with no governor, rotor rpm sags under load. Write a turbine with a governor.
- **Instruments are just electrics values** driving props on the dash.
- **BeamNG couplers work as a cargo hook.**
- **Parts and slots** keep the assemblies modular within one vehicle configuration.

## The EF-2 Waler concept

The Waler is a tandem-rotor heavy lifter in the class of a Chinook, but smaller and with its own look: a freight hauler with a truck-cab nose, built for the Earth Freight world. Two three-blade rotors turn in opposite directions, so their torques cancel and there is no tail rotor.

### How it must look different from a Chinook

- **Truck-cab nose**: a tall, flat-faced cockpit with a two-piece windscreen and a sun visor strip, like a cab-over truck, instead of the rounded bubble nose with chin windows.
- **Square-section fuselage** with ribbed sides and roof rails, not the oval body with long side fairings.
- **Single short sponson per side** holding fuel and the main wheels, not full-length side pods.
- **Front rotor on a short mast over the cab; rear rotor on a tall, swept-back tower** with a large exhaust pair at its base, both engines inside the rear tower.
- **Working rear ramp** on two curved toothed arms, opening cockpit doors, a fixed side freight door and one centre cargo hook.
- **Livery**: Earth Freight safety orange and charcoal by default, three colourable paint zones like our trucks.

### Main dimensions and weights

| Item | Value |
| --- | --- |
| Rotor diameter | 16.0 m each (8.0 m radius), 3 blades |
| Rotor hub spacing | 11.5 m (discs overlap by 4.5 m) |
| Rear hub higher than front | 1.6 m |
| Blade chord | 0.65 m |
| Rotor speed | 240 rpm (25.1 rad/s), tip speed 201 m/s |
| Fuselage length | 14.0 m (27.5 m with rotors turning) |
| Fuselage width and height | 3.4 m wide, 2.7 m tall body (roof 3.3 m above the ground), 5.6 m to the rear hub |
| Cabin | 9.0 m long, 2.3 m wide, 2.0 m high for pallets and small vehicles. Containers travel externally. |
| Empty mass | 9,500 kg |
| Fuel | 3,800 L of jet fuel (about 3,050 kg) |
| Maximum take-off mass | 18,000 kg |
| Maximum hook load | One 8,000 kg centre hook. Keep aircraft, fuel and payload within 18,000 kg total (5,450 kg payload at full fuel before other loads). |
| Engines | Two turboshafts, 2,300 kW (about 3,100 shp) each |
| Cruise and top speed | 260 km/h cruise, 300 km/h never-exceed |
| Range | About 700 km with full fuel and no load |

The numbers are our own, chosen to be believable and to make hover maths work out (section 7 checks the power). They sit at about 85% of a real Chinook’s size so the jbeam stays smaller and the model is clearly not a copy.

### One configuration

Ship **one EF-2 Waler Lifter** for hire, scouting and Lift jobs in single player and BeamMP. Include full assists by default, a cargo floor, a winch camera and a simplified two-seat cockpit with essential instruments. Use fixed landing gear with working suspension.

## Mod file and folder layout

The Waler ships inside the trucking mod’s ZIP, under `mod/earth_freight/`, so nothing extra needs installing. The vehicle folder name is `ef_packhorse`, prefixed so it can never clash with another mod’s helicopter.

```
mod/earth_freight/
  vehicles/ef_packhorse/
    info.json                    model card: name, type Aircraft, default config
    info_lifter.json, lifter.pc, lifter.jpg
    ef_packhorse.jbeam           main part: slots, refNodes, controllers list
    ef_packhorse_body.jbeam      airframe nodes, beams, triangles, cameras
    ef_packhorse_rotors.jbeam    rotor hubs, shafts, visual blades, rotor nodes
    ef_packhorse_drive.jbeam     engines, gearboxes, sync shaft, fuel tanks
    ef_packhorse_gear.jbeam      four wheels, suspension, brakes
    ef_packhorse_hooks.jbeam     one centre hook (coupler nodes)
    ef_packhorse_cabin.jbeam     seats, interior, ramp, fixed side panel
    ef_packhorse_assists.jbeam   assist-mode parts (off, rate, attitude, hover hold)
    ef_packhorse_lights.jbeam    nav lights, strobes, landing and search lights
    ef_packhorse_skins.jbeam     paint designs
    ef_packhorse.dae             all meshes, one file, our own model
    main.materials.json          materials (PBR, colourable zones)
    textures/                    our own textures (.dds or .png)
    sounds/*.ogg                 our own sounds, made by tools/make_packhorse_sounds.py
    input_actions_ef_packhorse.json   named controls
    inputmaps/keyboard.json, xidevice.json   default bindings
    lua/controller/efHeliFlight.lua    game glue: reads input, calls the model, applies forces
    lua/controller/efHeliElectrics.lua dash values, lights, warnings
  lua/vehicle/earthFreightHeli/
    rotor.lua       rotor disc physics (pure maths)
    mixer.lua       control mixing for two rotors (pure maths)
    turbine.lua     engines and governor (pure maths)
    assists.lua     stability and hover hold (pure maths)
    air.lua         air density, wind, fuselage drag (pure maths)
tests/
  test_heli_rotor.lua, test_heli_mixer.lua, test_heli_turbine.lua, test_heli_assists.lua
```

The rule from `earthFreightHover.lua` carries over: **the maths files make no game calls**, so the tests can fly the model in a pretend world with plain numbers. Only the two controller files talk to BeamNG (`obj`, `electrics`, `input`, `sensors`).

## JBeam structure

The airframe is a stiff box truss of about 120 nodes with two rotor heads on it; the blades are a visual mesh only, and the thrust is pushed into the rotor heads by Lua. Fewer, well-braced nodes beat a dense mesh: the Waler must survive 18 tonnes of lift pulling on two points. For the assembled aircraft, budget roughly 200–350 nodes and 800–1,500 beams including gear and ramp. Use simplified collision surfaces and scripted rotor forces. Profile in BeamNG.Earth before increasing complexity.

### Axes and reference nodes

BeamNG axes: **forward is minus Y, left is plus X, up is plus Z**, in metres, origin on the ground under the middle of the vehicle. `refNodes` names four nodes in the cabin floor near the centre of mass: `ref` (centre), `back`, `left` and `up`. Every force and angle in Lua is worked out in the frame these define.

| Point | X | Y | Z |
| --- | --- | --- | --- |
| Nose tip | 0 | -7.0 | 1.6 |
| Front rotor hub | 0 | -4.3 | 4.0 |
| Centre of mass, empty (target) | 0 | +1.2 | 1.7 |
| Centre hook | 0 | +1.45 | 0.35 |
| Rear rotor hub | 0 | +7.2 | 5.6 |
| Tail end | 0 | +7.0 | 1.2 |
| Front wheels | ±1.3 | -4.5 | 0.45 |
| Rear wheels | ±1.6 | +4.6 | 0.45 |

### Node groups

| Group | Nodes (about) | Weight per node | Notes |
| --- | --- | --- | --- |
| Cabin floor and keel | 24 | 60 to 90 kg | Heaviest, low down: keeps the centre of mass under the hook |
| Fuselage sides and roof | 40 | 20 to 40 kg | Box frame with diagonal bracing on every face |
| Cockpit cab | 16 | 15 to 25 kg | Crumple zone in a nose impact |
| Front pylon | 8 | 40 kg | Short tower, braced to the cab and the first floor frame |
| Rear tower | 12 | 80 to 120 kg | Holds both engines (2 x 450 kg) and the rear gearbox |
| Rotor heads | 2 x 7 | 60 kg | Hub, mast base, and a ring of 5 at 0.9 m radius |
| Sponsons and fuel | 2 x 6 | 50 to 250 kg | Fuel mass is added to these nodes as it is burnt (see section 6) |
| Wheels and gear | 4 x (hub + tyre ring) | as BeamNG wheels | Proper `pressureWheels` with brakes |
| Centre hook | 2 | 10 kg | Coupler nodes under the belly |

### Rotor heads

Each rotor head is a small rigid cluster: a **hub node** at the rotor centre, a **mast base node** 1.2 m below it inside the pylon, and **a ring of 5 nodes** 0.9 m around the hub in the disc plane. Lua spreads each rotor’s thrust and in-plane forces evenly over the 6 top nodes, so no single node carries 9 tonnes. The ring is tied to the pylon by 4 or more beams per node, spring about 10,000,000 N/m and damping about 1,500, with high deform and strength values so normal flight never bends it.

The disc plane is defined by the ring: its normal is the rotor’s thrust direction. Tilting the disc for cyclic is done in Lua, not by moving nodes, so the jbeam stays static and stable.

### Visual rotors

Each rotor’s blades are flexbody or prop meshes on the hub, turned by a `props` entry driven by an electrics value holding the rotor angle (0 to 360, worked out in Lua from rotor rpm). A second mesh, a semi-transparent blur disc, fades in above about 60% rpm, and the solid blades fade out (the `glowMap` on/off switch works for this). Blade droop at rest is modelled into the still mesh; coning under load is a small extra prop rotation tied to thrust.

### Blade strike detection

Because the blades have no nodes, a strike is detected in Lua: 6 short rays per rotor, cast from the hub out to the tip circle at 10 times a second, plus a ray down from each tip position. A hit within 0.3 m of a turning disc is a **blade strike**: it breaks that rotor (section 13). Rotor-to-rotor contact cannot happen, which removes the tandem problem completely.

### Beams and triangles

- Main frame beams: spring 3,000,000 to 8,000,000 N/m, damping 300 to 800, deform 150,000 to 400,000, strength 300,000 to 1,000,000. Start soft and stiffen only where the airframe sags under thrust in testing.
- Use `beamPrecompression` only for parts that must preload (gear legs); never on the rotor heads.
- Breakgroups: `front_rotor`, `rear_rotor`, `sync_shaft`, `engine_l`, `engine_r`, `ramp`, `gear_fl` and so on; Lua watches breakgroup beams to know what broke.
- Fuselage triangles: closed skin on all faces for collision and for drag. Give them a modest `dragCoef` (about 10) and no `liftCoef`; fuselage lift and pitching moment are in Lua (section 11), so the triangles must not add a second, untuned copy.

### A starting snippet (our own numbers)

```json
"ef_packhorse_rotors": {
  "information": { "authors": "MadMerick", "name": "Tandem rotor heads" },
  "slotType": "ef_packhorse_rotors",
  "nodes": [
    ["id", "posX", "posY", "posZ"],
    {"nodeWeight": 60}, {"collision": false}, {"group": "rotor_f"},
    ["rfh",  0.0,  -4.3,  4.0],
    ["rfm",  0.0,  -4.3,  2.8],
    ["rfr1", 0.0,  -5.2,  4.0], ["rfr2", 0.86, -4.58, 4.0], ["rfr3", 0.53, -3.57, 4.0],
    ["rfr4", -0.53, -3.57, 4.0], ["rfr5", -0.86, -4.58, 4.0],
    {"group": ""}
  ]
}
```

## Mass, balance and inertia

The centre of mass sits between the two rotors, slightly nearer the front one, so in a hover the front rotor carries about 52% of the weight and the rear 48%. Lua never assumes a mass: it sums the node masses every second, so fuel burn, cargo inside and a load on the hook all change how it flies.

### Weight budget (empty, 9,500 kg)

| Item | Mass (kg) | Where |
| --- | --- | --- |
| Fuselage structure and floor | 3,900 | Spread over floor, sides, roof |
| Cockpit cab, glass, seats | 700 | Front |
| Two engines | 900 | Rear tower base |
| Gearboxes (front, rear, combining) and sync shaft | 1,300 | Under each hub, shaft along the roof |
| Rotor heads and blades (2 x 3 blades x 120 kg + hubs) | 1,100 | Hubs |
| Landing gear and wheels | 650 | Sponsons and nose |
| Ramp, doors, hook, winch | 500 | Rear, belly |
| Systems, wiring, interior | 450 | Spread |
| **Total** | **9,500** | Centre of mass at Y +1.2 m, Z 1.7 m |

### Hover balance

In a steady hover the two thrusts must cancel the weight and their moments about the centre of mass must cancel each other:

```latex
T_f + T_r = W \qquad T_f \, d_f = T_r \, d_r
```

With the front hub 5.5 m ahead of the centre of mass and the rear hub 6.0 m behind it, the front rotor carries 6.0 / 11.5 = 52% and the rear 48%. Lua finds this split itself through the pitch trim (section 8), so a load placed off-centre just shifts the split.

**Centre of mass limits**: from Y -0.5 m to Y +3.0 m. Outside that, one rotor needs more than 70% of total thrust and runs out of pitch range. The game warns the player (“Load too far forward”) and limits collective rather than letting the helicopter tip over.

### Fuel

Fuel lives in two sponson tanks of 1,900 L each (about 1,525 kg each at 0.8 kg/L). As fuel burns, the controller lowers the mass of the sponson nodes in step, so the helicopter gets lighter and climbs better over a long flight. Both tanks feed both engines; if one tank is holed, it leaks and the balance shifts sideways a little.

### Inertia targets

Inertia comes from where the node weights sit, so these are targets to check with the in-game node debug, not settings:

| Axis | Target at 18,000 kg (kg·m²) | Why |
| --- | --- | --- |
| Roll | about 45,000 | Narrow body: rolls quickest |
| Pitch | about 220,000 | Long body: pitches slowly, as a tandem should |
| Yaw | about 210,000 | Long body: yaws slowly |

### Rotor inertia

The blades have no nodes, so their inertia lives in Lua as a number: three 120 kg blades on an 8 m radius give about **7,700 kg·m² per rotor** (treating each blade as a rod: one third of mass times radius squared). At 25.1 rad/s that stores about 2.4 MJ per rotor, 4.8 MJ in all. This is the energy the player spends in an autorotation flare (section 13), so it must be right: too little and every engine failure is a crash, too much and it feels floaty.

The two rotors are tied by the sync shaft, so Lua treats them as **one rotor speed** with the combined inertia of 15,400 kg·m², plus the engines’ and gearboxes’ inertia seen through the gearing (about 5% more).

## Flight model: rotor physics

Each rotor is simulated as a disc with blade-element and momentum theory, the standard engineering model for helicopter flight simulators. From blade pitch, rotor speed, the air flowing through the disc and the height above ground, it gives thrust, its direction, rotor drag, torque and power. Translational lift, ground effect, the climb and descent penalty and autorotation all come out of the same few equations instead of being faked one by one.

### Inputs and outputs per rotor, every step

| In | Meaning |
| --- | --- |
| θ (theta) | Collective blade pitch at 75% radius, from the mixer, in radians |
| A1, B1 | Cyclic: how far the pilot tilts the disc forward and sideways, radians |
| Ω (omega) | Rotor speed, rad/s, shared by both rotors |
| v\_hub | Air velocity at the hub relative to the rotor: vehicle velocity plus rotation (ω × r\_hub) minus wind, in the rotor’s own axes |
| h | Height of the hub above ground along the shaft, by ray, up to 2R |
| ρ (rho) | Air density at the current altitude |

| Out | Meaning |
| --- | --- |
| T | Thrust along the tilted disc normal, N |
| H | Rotor drag in the disc plane, against the in-plane airflow, N |
| M\_hub | Hub moment from disc tilt, N·m |
| Q | Torque the rotor takes from the shaft, N·m; its reaction yaws the airframe |
| P | Power the rotor needs, W (Q × Ω) |

### Rotor constants

Solidity is blade area over disc area; it and the lift slope set how hard the blades bite.

```latex
\sigma = \frac{N_b c}{\pi R} = \frac{3 \times 0.65}{\pi \times 8} = 0.078 \qquad a = 5.7 \ \text{per rad} \qquad C_{d0} = 0.010
```

Non-dimensional speeds use tip speed ΩR: μ (mu) is the airflow along the disc, and λ (lambda) is the total airflow through it, positive downwards.

```latex
\mu = \frac{V_{\parallel}}{\Omega R} \qquad \lambda = \frac{V_{\perp} + v_i}{\Omega R} = \mu_z + \lambda_i
```

### Thrust (blade element)

```latex
C_T = \frac{\sigma a}{2} \left[ \theta \left( \frac{1}{3} + \frac{\mu^2}{2} \right) - \frac{\lambda}{2} \right] \qquad T = C_T \, \rho \, \pi R^2 (\Omega R)^2
```

Clamp C\_T / σ at 0.14: above that the blades stall, thrust stops rising and torque keeps climbing (section 13 adds the buffet).

### Induced inflow (momentum, Glauert)

```latex
\lambda_i = \frac{C_T}{2 \sqrt{\mu^2 + \lambda^2}}
```

Thrust depends on inflow and inflow on thrust, so solve the pair with 3 to 5 Newton iterations per step, starting from last step’s answer. Then lag the result with a time constant of about 0.1 s: this is the short delay between pulling collective and the helicopter rising, and it smooths out solver noise.

**Hover check** at 18,000 kg (each rotor 88.3 kN): C\_T = 0.0089, λ\_i = 0.067, so the air goes down through each disc at 13.4 m/s, and the blades need about 12.6° of collective. That is a realistic heavy-lift figure, so the constants hang together.

### Effects that fall out of these equations

- **Translational lift**: as forward speed μ grows, the square root grows, λ\_i shrinks, and the same pitch gives more thrust. Between about 25 and 45 km/h the Waler lifts and shudders slightly, just as players expect.
- **Climb and descent**: climbing adds to λ (more pitch needed); descending reduces it (rotor gets lift for free, up to a point).
- **Pitch and roll damping**: the airframe’s rotation is in v\_hub, so a nose rising moves the front hub up and that rotor loses thrust, which damps the motion naturally.

### Torque and power

The rotor’s torque is induced drag plus the blades’ own profile drag:

```latex
C_Q = \kappa \, k_{ov} \, C_T \lambda_i + C_T \mu_z + \frac{\sigma C_{d0}}{8} \left( 1 + 4.65 \mu^2 \right) \qquad Q = C_Q \, \rho \, \pi R^2 (\Omega R)^2 R
```

κ = 1.15 (real inflow is uneven) and k\_ov = 1.08 (the overlapping discs share air). In hover this asks about 1.7 MW per rotor, 3.5 MW in all with gearbox losses, against 4.6 MW from both engines: a 30% margin at full weight. When air flows up through the disc (μ\_z very negative in a descent), C\_Q turns negative: the air drives the rotor. That is autorotation, with no special code.

### Rotor drag (H-force)

```latex
C_H = \frac{\sigma C_{d0}}{4} \mu \qquad H = C_H \, \rho \, \pi R^2 (\Omega R)^2
```

It acts in the disc plane against the in-plane airflow. Small, but it is what makes the helicopter slow down when the disc is level.

### Disc tilt and flapping

The thrust direction is the shaft axis tilted by three things:

1. **Pilot cyclic** A1 (forward and back) and B1 (sideways), up to ±8°, from the mixer.
2. **Blowback**: in forward flight the advancing blade lifts more, so the disc tips back by a1. This is why the cyclic must be held forward to keep speed, and why a gust pitches the nose up.
3. **Lag**: the disc follows the commanded tilt with a first-order lag of about 0.08 s (16 / (γΩ) with a Lock number γ of 8).

```latex
a_1 = \frac{\mu \left( \tfrac{8}{3} \theta - 2 \lambda \right)}{1 + \tfrac{3}{2} \mu^2}
```

The hub moment from tilt is small on an articulated head: about **2,500 N·m per degree** of tilt per rotor (hinge offset 4% of radius). Most of the control power on a tandem comes from the long distance between the rotors instead (section 8).

### Ground effect

Near the ground the air under the disc cannot get away, so less power gives the same thrust. Scale induced inflow by the Cheeseman and Bennett factor, which gives up to 33% more thrust at half a rotor radius off the ground and fades by two radii:

```latex
k_{ge} = 1 - \left( \frac{R}{4h} \right)^2 \frac{1}{1 + (V / v_h)^2} \qquad \lambda_i \leftarrow k_{ge} \lambda_i \quad (h \ge R/2)
```

The second fraction fades the effect with forward speed V, since the cushion blows away. Each rotor measures its own height, so landing nose-high on a slope gives the rear rotor more cushion than the front, as it should.

### Vortex ring state (settling with power)

In a steep, slow descent the rotor sits in its own wake and momentum theory breaks down. When vertical descent is between 0.3 and 1.5 times the hover inflow v\_h (13.4 m/s) and forward speed is under 30 km/h, replace the induced inflow with Johnson’s curve fit, where x is the descent rate over v\_h (negative going down):

```latex
\frac{v_i}{v_h} = 1.15 - 1.125x - 1.372x^2 - 1.718x^3 - 0.655x^4
```

Add a random 10 to 20% thrust wobble per rotor and a heavy shake. More collective makes it worse; the cure is forward cyclic to fly out. The HUD shows a “Settling with power” warning. This is the one trap a good pilot learns to avoid, and it costs only a few lines.

### Turbulent and windmill states

Below -2 v\_h (fast descent, autorotation), momentum theory works again with the other root: the air flows up through the disc.

### Tandem overlap and wake

The rear rotor flies in the front rotor’s downwash. Add part of the front rotor’s inflow to the rear rotor’s inflow:

```latex
\lambda_{i,rear} \leftarrow \lambda_{i,rear} + k_w(\mu) \, \lambda_{i,front}
```

| μ | 0 | 0.05 | 0.10 | 0.20 | 0.30 |
| --- | --- | --- | --- | --- | --- |
| k\_w | 0.17 | 0.45 | 0.40 | 0.25 | 0.15 |

In the hover it equals the overlap area (17% of each disc); it peaks at low speed when the wake sweeps straight back into the rear disc, then fades as the rear rotor’s 1.6 m height lifts it out of the wake. The result is the real tandem trait: the rear rotor needs more collective as speed builds, so the mixer trims it automatically (section 8).

### Air density

```latex
\rho = 1.225 \left( 1 - 2.2558 \times 10^{-5} \, z \right)^{4.2559}
```

z is altitude above sea level in metres. BeamNG.Earth places the world at real heights, so high towns really are harder: at 3,000 m the air is 26% thinner and the full-weight hover margin is gone. The Heli tab should warn the player before a heavy lift up a mountain.

### Turning forces into node pushes

The total force F = T n + H acts at the hub. It is shared equally over the hub node and its 5 ring nodes. The hub moment and the torque reaction M are turned into a set of pushes on the 5 ring nodes (offsets r\_i from the hub, radius r = 0.9 m) that add up to zero force and exactly M:

```latex
\mathbf{f}_i = \frac{\mathbf{M}_n \times \mathbf{r}_i}{5 r^2} + \frac{\mathbf{M}_p \times \mathbf{r}_i}{2.5 r^2}
```

M\_n is the part of M along the shaft (the torque) and M\_p the part in the disc plane (the hub moment). The front rotor turns anticlockwise seen from above and the rear clockwise, so their torques and their gyroscopic effects cancel when the rotors share the load equally.

## Tandem control mixing and flight dynamics

A tandem has no tail rotor, so the mixer makes all four controls from just two rotors: **pitch comes from moving thrust between the rotors, yaw from tilting them opposite ways, roll from tilting them the same way**. The mixer lives in `mixer.lua` and turns the pilot’s four inputs (each -1 to 1, collective 0 to 1) into collective and two cyclic angles for each rotor.

### What each control does

| Pilot control | Front rotor | Rear rotor | What happens |
| --- | --- | --- | --- |
| Collective up | More pitch | More pitch | Both lift more: climb |
| Cyclic forward | Less pitch | More pitch | Rear lifts more, nose drops (differential collective) |
| Cyclic right | Tilt right | Tilt right | Both pull right and roll the airframe right |
| Pedal right | Tilt right | Tilt left | The ends pull opposite ways: nose turns right |

### Mixer equations

With collective c (0 to 1), cyclic pitch p, cyclic roll r and pedal y (each -1 to 1):

```latex
\theta_f = \theta_{min} + c(\theta_{max} - \theta_{min}) - K_{dcp} \, p - \Delta_{trim}(V) \qquad \theta_r = \theta_{min} + c(\theta_{max} - \theta_{min}) + K_{dcp} \, p + \Delta_{trim}(V)
```

```latex
B_{1f} = K_{lat} \, r + K_{yaw} \, y + K_{q}(Q_f - Q_r) \qquad B_{1r} = K_{lat} \, r - K_{yaw} \, y - K_{q}(Q_f - Q_r)
```

```latex
A_{1f} = A_{1r} = A_{lct}(V)
```

| Setting | Value | Meaning |
| --- | --- | --- |
| θ\_min, θ\_max | -2°, 16° | Collective range at 75% radius |
| K\_dcp | 4° | Differential collective at full cyclic forward or back |
| K\_lat | 7° | Lateral disc tilt at full cyclic sideways |
| K\_yaw | 6° | Opposite lateral tilt at full pedal |
| K\_q | tuned | Cancels the yaw that comes from unequal rotor torques when the pilot pitches |
| Δ\_trim(V) | 0° at hover, +1.5° at 150 km/h | Speed-scheduled extra collective on the rear rotor, to beat its front-wake penalty and keep the cabin level |
| A\_lct(V) | 0° to 4° forward from 40 to 150 km/h | Both discs tip forward with speed, so the cabin floor stays near level in cruise instead of nose-down |

### Control power (checks for tuning)

Worked from section 7’s numbers at 18,000 kg in a hover:

| Axis | Per degree of input | Angular acceleration per degree | Full input |
| --- | --- | --- | --- |
| Pitch | about 80 kN·m (7 kN shift per rotor x 5.75 m x 2) | 0.36 rad/s² | 4°: very strong, so the pitch assist must be gentle |
| Roll | about 15 kN·m (side force times hub height above the centre of mass, plus hub moment) | 0.33 rad/s² | 7° |
| Yaw | about 18 kN·m (1.5 kN per rotor x 5.75 m x 2) | 0.08 rad/s² | 6°: yaw is slow on a tandem, by design |

### Flight dynamics the player will feel

| Behaviour | Cause in the model | Handled by |
| --- | --- | --- |
| Speed stability: lets go of the stick and it slows down | Blowback tips the disc back as speed rises | Nothing: it is good behaviour |
| Pitch drifts nose-up in forward flight | Rear rotor in the front wake loses thrust; the fuselage is unstable in pitch | Δ\_trim schedule and the pitch-rate assist |
| Weak heading hold, nose wanders in cruise | No tail fin: only the rear tower’s side area gives weathervane stability | Yaw-rate assist and an automatic turn coordination above 80 km/h |
| Pitch-yaw coupling | Unequal rotor torques when thrust shifts front to back | K\_q feed-forward |
| Sluggish yaw in a hover | Long body, small yaw control power | Accepted: it is how tandems feel |
| Roll-yaw coupling in turns | Tilting both discs leans the thrust, and the long body resists turning | Turn coordination adds pedal in a banked turn |
| Floats on landing, bounces off the cushion | Ground effect up to 33% | Collective lowered by the assist below 3 m if the player lets go |

Real tandem helicopters cannot be flown safely without stability augmentation in pitch and yaw, so the Waler’s assists are part of the design, not a cheat. With all assists off it should still be flyable by a practised pilot with a joystick: unstable, but slowly.

## Controls, input and stability augmentation

The player flies with named helicopter controls, and the assists sit between those controls and the mixer. By default (**Assisted** mode) the stick sets a lean angle, letting go levels the helicopter and holds its height, and a keyboard player can fly the whole game without touching a joystick.

### Named controls

One `input_actions_ef_packhorse.json` file defines these, so they show up under the vehicle’s own section in BeamNG’s Controls menu:

| Control | Keyboard default | Gamepad default | Joystick |
| --- | --- | --- | --- |
| Collective up / down | Shift / Ctrl (or R / F) | Left stick up / down | Throttle lever |
| Cyclic forward / back | W / S | Right stick up / down | Stick |
| Cyclic left / right | A / D | Right stick left / right | Stick |
| Pedal left / right | Q / E | Left stick left / right | Twist or pedals |
| Engines start / stop | Ignition key (I) | Start button | Button |
| Rotor brake | Parking brake | Parking brake | Button |
| Next assist mode | M | D-pad up | Button |
| Hover hold on / off | H | D-pad down | Button |
| Release hook | J | B button | Button |
| Winch down / up | Page Down / Page Up | D-pad left / right | Hat |
| Wheel brakes | Brake | Left trigger | Toe brakes |

Keyboard inputs are smoothed (rise and fall about 3 per second) so a key tap is a gentle push, not a jolt; analogue inputs get light smoothing and a small dead zone of 5%.

**Collective modes**: on keyboard and gamepad, the collective is **spring-centred and sets climb rate** (centre holds height, full up climbs at 8 m/s, full down sinks at 6 m/s). On a joystick throttle lever it is a **real lever** that stays where it is put. The mode is picked automatically from the device and can be changed in the options.

### Assist modes

Picked in game with M, and saved per config as a part (like our other optional parts):

| Mode | Stick sets | Let go of the stick | Collective | For |
| --- | --- | --- | --- | --- |
| Easy | Ground speed and turn rate | Stops and hovers in place | Climb rate | First flight, scouting |
| Assisted (default) | Lean angle (up to 25° pitch, 35° roll) | Levels out | Climb rate | Most players |
| Rate | Turn rate (20°/s pitch, 40°/s roll, 25°/s yaw) | Holds the attitude it has | Lever or climb rate | Experienced pilots |
| Off | Raw disc tilt | Nothing: it drifts and diverges | Lever | Joystick experts |

In every mode except Off, a **yaw damper** and a **pitch damper** stay on, because a tandem needs them (section 8).

### How the assists are built

All loops are PID controllers with anti-windup, written in `assists.lua` with no game calls, nested in two layers:

1. **Outer loop** turns the player’s request into a target turn rate: Easy mode turns a target ground velocity into a target lean, Assisted turns a target lean into a target rate.
2. **Inner loop** turns the target rate into cyclic and pedal, using the measured rates from the airframe.
3. **Height loop** turns the climb-rate request into collective. It starts from a **feed-forward**: the rotor model is run backwards to find the collective that would hold the current weight at the current speed, so the PID only fixes the small error. This is what makes a 10-tonne load on the hook feel steady instead of sending the helicopter up and down.
4. **Turn coordination** above 80 km/h adds pedal in proportion to bank angle, so turns do not slip.
5. **Hover hold** (H): below 10 km/h with the stick centred, it holds position over the ground as well as height, for hooking up a load.

Starting gains, to be tuned in milestone 3 (section 17):

| Loop | P | I | D | Output limit |
| --- | --- | --- | --- | --- |
| Pitch rate to cyclic pitch | 0.8 | 0.3 | 0.05 | ±1 |
| Roll rate to cyclic roll | 0.6 | 0.2 | 0.03 | ±1 |
| Yaw rate to pedal | 1.2 | 0.4 | 0 | ±1 |
| Pitch angle to pitch rate | 2.0 | 0 | 0 | ±20°/s |
| Roll angle to roll rate | 2.5 | 0 | 0 | ±40°/s |
| Climb rate to collective | 0.06 | 0.03 | 0 | ±0.3 around feed-forward |
| Ground velocity to lean (Easy, hover hold) | 0.05 rad per m/s | 0.01 | 0.02 | ±20° |

### On the ground

The assists know the helicopter is on the ground when **at least three wheels carry load**, measured from the wheel nodes, with a down ray as a backup. On the ground, all integrators reset, the attitude loops switch off, and cyclic is limited to 2° so a player cannot tip the helicopter over by holding a key while spooling up. Taxiing uses the pedal for nose-wheel steering below 30 km/h.

### Landing aid

Below 3 m, descending slower than 1.5 m/s, the assist levels the airframe and eases collective so the wheels touch at about 0.5 m/s. Faster than 3 m/s at touchdown counts as a hard landing (section 13).

## Engines, turbine model, drivetrain and rotor speed governor

Two turboshaft engines are simulated in `turbine.lua`, with a governor that holds the rotors at 240 rpm whatever the collective does, as a real engine control unit would. A car engine is not used: it would let rotor speed sag every time the player pulls collective.

### Drivetrain layout

1. Each engine’s power turbine turns at 15,000 rpm at 100%.
2. Both feed a **combining gearbox** in the rear tower.
3. The combining gearbox drives the **rear rotor gearbox** directly and the **sync shaft** along the cabin roof to the **front rotor gearbox**.
4. Overall ratio 62.5 : 1 (15,000 to 240 rpm). Gear and shaft losses take 4% of power.
5. **Freewheel units** let the rotors keep turning if an engine stops, so a failed engine does not drag the rotor down.

The sync shaft is why Lua can treat both rotors as one rotor speed. If it breaks, both rotors are lost (section 13).

### Engine model (each engine)

Each engine has one state, gas generator speed Ng (0 to 105%), which follows the governor’s demand with a lag:

```latex
\frac{dN_g}{dt} = \frac{N_{g,cmd} - N_g}{\tau(N_g)} \qquad \tau = 2.5 \text{ s below 60\%}, \ 1.0 \text{ s above}
```

Power available at the power turbine grows with Ng and falls with thin air:

```latex
P = P_{max} \left( \frac{N_g - 60}{40} \right)^{1.5} \left( \frac{\rho}{1.225} \right)^{0.8} \quad (N_g \ge 60\%)
```

| Setting | Value |
| --- | --- |
| P\_max, both engines working | 2,300 kW each |
| One engine out, emergency rating | 2,650 kW for 150 s, then 2,450 kW |
| Ground idle | 62% Ng |
| Fuel use | 0.30 kg per kWh delivered, plus 60 kg/h each at idle |
| Hover at full weight | about 1,050 kg/h for both |
| Cruise at 260 km/h, 15 t | about 900 kg/h for both |
| Over-temperature limit | above 100% torque for more than 10 s, the engine starts taking damage |

### Rotor speed

Rotor speed Ω is one number for both rotors, updated each step from the torque balance, with I the combined rotor and drivetrain inertia (16,200 kg·m² from section 6):

```latex
I \frac{d\Omega}{dt} = \eta \frac{P_1 + P_2}{\Omega} - Q_f - Q_r - Q_{brake}
```

If the rotors need more power than the engines give, Ω drops. Below 95% the HUD warns “Rotor rpm low”; thrust falls with Ω squared, so the helicopter sinks. Below 80%, blades stall and the rotor cannot recover unless collective is lowered.

### Governor

A PI controller holds Ω at 100% by moving Ng demand, plus a **collective feed-forward**: when collective moves, the demand moves at once by the power the rotor model says the new collective will need. Without the feed-forward, rotor rpm droops 5 to 8% on every hard pull; with it, under 2%.

| Governor setting | Value |
| --- | --- |
| P gain | 4% Ng per 1% rotor rpm error |
| I gain | 1.5% Ng per second per 1% error |
| Feed-forward | Ng for the predicted power, from the inverse of the power formula |
| Load sharing | Both engines get the same demand; a weaker (damaged) engine just gives less |

### Start and shutdown

| Step | What happens | Time |
| --- | --- | --- |
| Ignition on | Battery, lights, instruments come alive | instant |
| Start | Starter spins engine 1 to 20% Ng, light-off, climbs to ground idle; then engine 2 | about 25 s each |
| Rotor run-up | Rotors accelerate from 0 to 100% as the governor takes over | about 30 s |
| Ready | “Rotor rpm 100%” chime; lift-off allowed above 97% |  |
| Shutdown | Engines to idle, then off; rotors coast | rotors take about 90 s to stop |
| Rotor brake | Stops the rotors from below 40% in about 10 s |  |

For the hire on the Heli tab, the helicopter can **spawn already running** (rotors at 100%, on the ground) so a player who just wants to scout is not kept waiting; a full cold start is an option in settings.

### Fuel in the game

Keep a normal BeamNG fuel tank in the jbeam (`energyStorage`, jet fuel, 3,800 L) and drain it from Lua by the fuel the turbines burn. The mod’s existing fuel display and refuelling then keep working, and an empty tank stops both engines. (Check the exact storage call the game offers for this before building; the Hover Rhino shows how the mod already talks to vehicle systems.)

## Fuselage aerodynamics, landing gear and ground handling

The fuselage’s air forces are worked out in Lua from a few areas and coefficients, applied at the floor nodes, so they are tuned in one place and do not double up with BeamNG’s triangle drag. The four wheels are normal BeamNG wheels on proper suspension, so the helicopter taxis, rolls on a run-on landing and bounces believably.

### Fuselage air forces

Airflow relative to the body, with dynamic pressure q = ½ ρ V², split into the body’s axes:

| Force or moment | Model | Value |
| --- | --- | --- |
| Drag, forward | q × f | Flat-plate area f = 5.5 m² (boxy cab, sponsons, hook), 6.3 m² with the hook load hanging free, plus the load’s own drag |
| Drag, sideways | q × side area × 1.0 | 32 m² |
| Drag, vertical | q × plan area × 0.8 | 38 m²: makes a falling helicopter sink at a believable speed |
| Download in hover | Rotor downwash pressing on the cabin roof | 4% of thrust at hover, fading to 0 by 60 km/h |
| Pitching moment | q × K\_m × angle of attack | K\_m = 22 m³, nose-up unstable: a real trait of a big box under two rotors |
| Weathervane | q × side area of rear tower × sideslip, 3 m behind the centre of mass | Tower side area 9 m²: weak heading stability, as tandems have |
| Roll damping in cruise | From side area above and below the centre of mass | Small; mostly the rotors do it |

BeamNG’s own triangle drag still exists on the skin; keep it low (`dragCoef` about 10 on the fuselage triangles) and subtract its measured effect when tuning, or set the triangles’ drag to 0 and let Lua do it all. Pick one in milestone 2 and write it down.

**Top speed check**: at 300 km/h (83 m/s, μ = 0.41) the fuselage drag is about 0.5 × 1.225 × 83² × 5.5 = 23 kN, needing about 1.9 MW. Rotor induced power (about 0.45 MW) and profile power (about 0.7 MW) bring the total to about 3.2 MW, under the 4.6 MW available. So power does not set the top speed: **retreating blade stall** does, as on real helicopters. Above μ = 0.38 (about 275 km/h), the blade on the retreating side runs out of lift: cap C\_T / σ by a line falling from 0.14 at μ = 0.38 to 0.08 at μ = 0.45, add vibration that grows with the overspeed, and add a nose-up, rolling kick. The HUD says “Slow down” past 290 km/h.

### Landing gear

Four wheels on short oleo struts, front pair under the cab, rear pair on the sponsons:

| Setting | Front (each) | Rear (each) |
| --- | --- | --- |
| Share of weight at 18,000 kg | 18.5% (33 kN) | 31.5% (56 kN) |
| Tyre | 0.9 m diameter, 0.30 m wide, 7 bar | same |
| Spring | 220,000 N/m | 370,000 N/m |
| Damping, bump / rebound | 18,000 / 30,000 N·s/m | 30,000 / 50,000 N·s/m |
| Stroke | 0.35 m, hard stop beyond | 0.35 m |
| Steering | Pedal, up to ±35° below 30 km/h, locked above | none |
| Brakes | 6,000 N·m, parking brake | 8,000 N·m, parking brake |

Spring rates give about 0.15 m of static squat at full weight. Damping is set at about 40% of critical so a firm landing settles in one bounce.

### Ground handling

- **Taxi**: a little collective and forward cyclic rolls it forward; the pedal steers the front wheels; wheel brakes stop it. Below 5% collective, the assists treat it as a ground vehicle.
- **Slopes**: up to 8° side slope and 10° nose up or down are safe to land on. Past 12° the HUD warns “Slope too steep”; the helicopter can tip if the player lowers collective fully.
- **Dynamic rollover**: with one side’s wheels stuck and the rotors tilted, the airframe can pivot over a wheel. Our model gets this for free from real wheel contact plus rotor forces. The ground assist’s 2° cyclic limit makes it rare.
- **Rolling take-off and run-on landing**: allowed, and useful when heavy at altitude, since translational lift helps above 30 km/h.
- **Water**: the hull is sealed to the sills; set node volumes so it floats level for about 2 minutes before it fills. A water landing is not a planned feature.

## Sling load and cargo hook

The centre hook carries up to 8,000 kg on a line under the belly, using BeamNG’s own couplers, so a load hangs, swings and pulls on the helicopter with real physics. Loads are small vehicles we ship (crates, a 10 ft container, a generator, a bundle of pipes), each with a lifting point that matches the hook.

### Hook and line in jbeam

- The hook hangs from a **4 m line**: a chain of 4 light nodes (5 kg each), 1 m apart, from a hard point at the centre of mass.
- The line’s beams **resist stretching but not squashing**, like a rope. Use a bounded beam type with a long-bound near 1.0 and a short-bound that lets it fold; check in milestone 4 that it behaves, and fall back to a Lua winch force if it does not.
- The last node is a **coupler** with tag `ef_sling`, coupling radius 0.6 m, strength set to break at about 1.5 times the rated load (12,000 kg pulling), so a jerk can tear a load away.
- **Winch**: Page Up and Page Down shorten or lengthen the line from 2 m to 15 m by changing the line beams’ length over time, at 0.5 m/s.

### Loads

| Load | Mass | Size | Notes |
| --- | --- | --- | --- |
| Supply crate | 800 kg | 1.5 m cube | First sling job: forgiving |
| Generator | 2,500 kg | 3 x 1.5 x 1.8 m | High drag |
| 10 ft container | 6,000 kg | 3.0 x 2.4 x 2.6 m | Tumbles above 150 km/h |
| Small car | 1,200 to 1,800 kg | as the car | Any car fitted with our lifting-eye part |

Each load is its own jbeam vehicle with **lifting-eye nodes** carrying the matching `ef_sling` coupler, plus realistic drag so it trails behind in fast flight and swings in turns.

### Load dynamics

A hanging load is a pendulum. On a 4 m line it swings once every 4 seconds; on 15 m, every 7.8 seconds:

```latex
T_{swing} = 2\pi\sqrt{\frac{L}{g}}
```

The swing pulls the helicopter sideways and back, through the line, without any extra code. A heavy swinging load can roll the Waler if the player chases it with the stick, which is the real skill of sling flying.

**Swing damper** (in Hover hold and Easy mode): the assist measures the swing from the line’s angle under the belly and adds a small velocity command that moves the helicopter with the load, so the swing dies away in about two swings instead of ten.

**Weight**: the controller does not need to know the load’s mass; it feels the extra tension through the airframe and the height loop’s feed-forward reads the total weight from the actual acceleration of the helicopter.

### Hooking and releasing

1. Fly over the load in Hover hold. A **hook camera** looking straight down, with a crosshair and the line length and height above the load, makes this easy.
2. Lower the hook within 0.6 m of the lifting eye: it couples automatically (a clunk and a “Load hooked” message).
3. Lift gently: the HUD shows load weight and how close the helicopter is to its limit.
4. Set the load down within the target circle; once its weight is off the line, press J to release.
5. **Emergency release**: if the airframe rolls past 60° or the rotors are lost, the hook lets go by itself so the load does not drag the wreck.

## Damage, failures and autorotation

Damage comes from two places: BeamNG’s real beam breaks in the airframe, and Lua’s own wear and failure states for the parts that have no nodes (blades, engines, gearboxes). Every failure is survivable by a good pilot except losing a rotor or the sync shaft.

### What can fail

| Failure | How it happens | What the player feels | Survivable? |
| --- | --- | --- | --- |
| One engine out | Over-temperature, fuel starvation on one side, a hit to the rear tower | Rotor rpm droops, “Engine 1 fail”; the other engine goes to emergency power | Yes: fly forward, land rolling if heavy |
| Both engines out | Empty tank, both damaged | Rotor rpm falls fast, warning horn | Yes, with an autorotation |
| Blade strike, light | A blade touches something briefly | Bang, heavy vibration, that rotor loses 20 to 40% thrust | Usually: land at once |
| Blade strike, hard | Disc is flown on into a building or the ground | That rotor is gone: no thrust, debris | No |
| Sync shaft broken | Airframe badly bent between the rotors (shaft breakgroup beams) | Both rotors stop being driven together; the model treats both as lost | No |
| Gearbox damage | Long over-torque, a hard crash | Rising whine, power limited to 60%, chip warning | Yes: land soon |
| Hydraulics (controls) | Cab or roof damage | Controls go heavy and slow: inputs lag 0.5 s, assists off | Yes, carefully |
| Landing gear | Touchdown faster than 3 m/s, or a side load | A strut collapses; the rotor may strike on a hard tilt | Depends |
| Fuel leak | Sponson holed | Fuel drops quickly, a sideways lean grows | Yes, if they land in time |
| Tail end or cab crash | Ordinary beam deformation | Body damage, as for our trucks | Depends |

Damage in Lua is read from named breakgroups and deformation of key beams each second, so the jbeam names in section 5 matter.

### What is built

- **Body**: the frame beams bend past 140 kN and never snap. Lighter skin nodes on the nose and halfway up the sides are held by weaker beams (20 kN), so a knock dents the panel first. Each skin node is braced to the stations on both sides of it as well as its own: a node held only by beams in one plane is loose, and the skin wobbles like jelly. A test checks that every body node is held in all three directions.
- **Doors and ramp**: break groups `efp_door_l`, `efp_door_r` and `efp_ramp` take the beams, collision triangles and mesh together. The flight script then leaves their nodes out.
- **Glass**: the windscreen with the front side panes, and each door's window, crack by themselves. The electrics values `efh_glass_cab`, `efh_glass_l` and `efh_glass_r` swap in the cracked material through the `glowMap`.
- **Rotors and engines**: `earthFreightHeli/damage.lua` holds the health of both rotors and both engines. `efHeliFlight.lua` casts a ray along each turning blade every frame, so blades feel the ground and fixed objects, but not other vehicles. Knocks chip a rotor down to 60% and no further, which still flies; only three knocks in a row deep in the disc (flying on into something) or a bent mast throws the blades. Engines lose health when the rear tower bends or the crash is very hard.
- **Repair**: a reset mends everything. Blade strikes, engines and glass add to the vehicle's damage number, which the career charges by. BeamMP passes the electrics values on, so other players should see lost blades and cracked glass.
- **Not built yet**: the sync shaft, gearbox, hydraulics, fuel leaks and engine over-temperature.

### Autorotation

With no engine power, the rotor still turns if the air flows up through it. The model does this without special code (section 7): lowering collective makes λ negative, C\_Q goes negative, and the air drives the rotor. The player’s job is the real one:

1. **Lower collective at once**, within about 2 seconds, or rotor rpm falls below 80% and cannot be recovered.
2. **Fly at about 150 km/h** (least sink, where the power curve in section 18 bottoms out); sink rate settles near 12 m/s at full weight, 9 m/s light.
3. **Flare** at about 30 m: cyclic back to slow down. The airflow speeds the rotor up and the descent slows.
4. **Cushion** at about 5 m: pull collective, spending the rotor’s stored energy (4.8 MJ, section 6) to stop the descent.
5. Touch down level at under 3 m/s, rolling forward is fine.

In Easy and Assisted modes an **auto-entry** helps: when rotor rpm falls below 92% with no power, the assist lowers collective for the player and holds 150 km/h, and the player only has to flare. This keeps an engine failure a thrilling moment rather than a sudden death.

### Vibration and stress

- A per-rotor **vibration level** (0 to 1) rises with damage, blade stall, vortex ring state and retreating blade stall. It shakes the camera and the cabin nodes with a small force at 3 times rotor speed (12 Hz, the blade passing rate), and adds a buzz to the sound.
- **Over-torque**: above 100% for more than 10 s, gearboxes and engines lose life, shown as a yellow then red gauge.
- **Rotor overspeed** above 110% in a careless autorotation damages the blades.

### Crashes in the game

The Heli tab’s rules already treat a heli crash as a fixed fee and the end of the hire. The Waler sends its damage total the same way, so nothing changes there; a hard blade strike or sync-shaft break counts as a crash at once, even if the body looks fine.

## Sound, lights, cockpit and HUD

The Waler should sound like a heavy twin-rotor: a deep, double “wokka” beat that changes with load, over the whine of two turbines. All sounds are our own recordings or properly licensed, credited in the mod’s credits file.

### Sound layers

The full set. The first four loops and the starter are in, played straight from `efHeliFlight.lua` by `earthFreightHeli/sound.lua`; the rest are to come:

| Layer | Driven by | Notes |
| --- | --- | --- |
| Rotor beat, front and rear | Rotor rpm (pitch), thrust (volume) | Two sources at the two hubs, slightly out of phase, give the tandem’s double beat |
| Blade slap | Thrust change rate and descent rate | Loud in flares, tight turns and vortex ring state |
| Turbine whine, x2 | Each engine’s Ng | At the rear tower exhausts |
| Turbine roar | Engine power | Low rumble under load |
| Starter | Start sequence | In: a clunk and a whine from the frame the Engines key is pressed, fading once both engines run |
| Gearbox whine | Rotor rpm, inside the cabin only | Louder with gearbox damage |
| Wind | Airspeed | Cabin rattle above 200 km/h |
| Warnings | Warning states | Low rotor rpm horn, engine fail tone, hook chime |
| Vibration buzz | Vibration level | From section 13 |

Inside the cockpit, the rotor layers are muffled (low-pass) and the gearbox and warnings are louder.

### Lights

- Navigation lights: red on the left sponson, green on the right, white on the tail.
- Two red anti-collision beacons (top of the rear tower, belly), flashing about once a second, out of step.
- White strobes at the sponson tips, double flash every 1.5 s.
- Two steerable landing lights under the cab, and a search light on the belly that follows the hook camera when it is on.
- Cabin and cockpit lights, dim red at night.

### Cockpit instruments

Instruments are dash props and textures driven by electrics values, like car gauges:

| Gauge | Value |
| --- | --- |
| Rotor rpm (%) and both engines’ Ng (%) | Triple needle |
| Torque (%) | Twin needle, red above 100% |
| Airspeed (km/h or knots, from game units) | Needle |
| Altitude and radar altitude (height over the ground) | Drum and digital |
| Vertical speed | Needle |
| Attitude indicator and heading | Ball and compass rose |
| Fuel (kg) and fuel flow | Digital |
| Hook load (kg), line length | Digital, on the Lifter |
| Caution panel | Lights for each failure in section 13 |

**Built so far:** `earthFreightHeli/gauges.lua` works out exhaust heat, oil pressure and oil heat for each engine, hydraulic pressure, volts and the warning lights from the turbine model, and `efHeliFlight.lua` publishes them as `efh_*` values. Each side of the dash shows its own engine. `tools/blender/lifter_gauges.py` ties needles and lights to those values. A warning light is a clear pane whose material `glowMap` swaps for the dials' picture. The horizon's ball rolls while the small wings in front of it rise and fall with the nose, because one prop follows only one value. The map and systems screens, the radio and the SLING light are still only pictures.

### HUD in the trucking mod

While flying, the trucking HUD shows a small heli panel instead of the truck’s job strip: speed, height over ground, rotor rpm, torque, fuel, assist mode, hook load, and warnings. It reads the same electrics values as the cockpit, so the two always agree. Section 16 covers where it goes.

## 3D model and art pipeline

The model is built in Blender from our own concept sketches, exported as one Collada (`.dae`) file, and skinned to the jbeam by matching mesh names to node groups. Real tandem helicopters can guide proportions, but nothing is traced from photos, blueprints or other models.

### Steps

1. **Concept**: side, front and top sketches of the truck-cab nose, square body, sponsons and rear tower (section 3), plus a colour sheet.
2. **Blockout**: simple boxes at the exact sizes of section 3, exported early and fitted to a first jbeam, so the frame and mesh grow together.
3. **Final mesh**: separate the cab, body, tower, rotor blades and blur discs, gear, centre hook, line and hinged ramp. Keep the side door in the body mesh.
4. **UVs and textures**: one UV set for the body, one for the interior, one shared for small parts.
5. **Materials**: `main.materials.json` with PBR maps and three colourable paint zones.
6. **Export**: Collada, metres, BeamNG axes (forward minus Y, up plus Z), transforms applied.
7. **In game**: check every mesh deforms with its nodes, nothing floats, and the blades spin around the hub exactly.
8. **Thumbnail**: capture one in-game vehicle selector image for the Lifter.

### Budgets

| Part | Triangles | Texture size |
| --- | ---: | --- |
| Exterior | 35,000–45,000 | 4096 × 4096 |
| Cockpit and cargo bay | 15,000–20,000 | 2048 × 2048 |
| Both rotor assemblies including blur discs | 6,000 | shared 1024 |
| Landing gear | 6,000 | shared 2048 |
| Ramp, hook and fittings | 5,000 | shared 2048 |
| **Total** | **67,000–82,000** | |

Aim for 75,000 triangles up close, 35,000 at medium distance and 10,000 far away. Profile these targets with multiple aircraft online.

Use normal maps for rivets and seams, textures for labels and recessed grilles, and geometry for prominent fasteners and hydraulic cylinders. Simplify switches and cabin ribs. Omit hidden engine internals. Switch to blur discs at operating speed.

### Mesh names to node groups

| Mesh | Node group | Moves with |
| --- | --- | --- |
| `efp_body` | `efp_body` | Airframe nodes |
| `efp_cab` | `efp_cab` | Cab nodes (crumples) |
| `efp_tower` | `efp_tower` | Rear tower nodes |
| `efp_rotor_f_blades`, `efp_rotor_f_blur` | prop on `rfh` | Turned by the rotor angle electric |
| `efp_rotor_r_blades`, `efp_rotor_r_blur` | prop on `rrh` | Same, opposite direction, 60° out of phase |
| `efp_ramp` | prop at the floor's rear edge | Rear ramp with its curved arms, turned by `efh_ramp` |
| `efp_door_l`, `efp_door_r` | prop at the door hinge | Cockpit doors, turned by `efh_door_l` and `efh_door_r` |
| `efp_gear_fl` and so on | each wheel’s group | Struts |
| `efp_hook_c`, `efp_line_c` | hook nodes | Line nodes |

The two rotors are drawn 60° out of phase, which is how a real tandem’s three-blade rotors are synchronised so their blades interleave in the overlap.

### Paint

One colourable Earth Freight livery uses three paint zones for the body, stripe and tower/sponsons. Default to safety orange with charcoal accents, white lettering and high-visibility ramp markings.

## Integration with the trucking career mod

The Waler slots into the Heli tab’s existing hire, beacon and Back to my car flow with almost no rule changes; the new part is sling-load freight jobs. Because it ships inside the mod, the Heli tab no longer asks players to install a helicopter from the forum, and the same helicopter flies online.

### What changes in the existing code

| Area | Today | With the Waler |
| --- | --- | --- |
| Hire (`heli.lua`) | Looks for a third-party helicopter in the player’s installed vehicles; online hires the Hover Rhino | Always hires `ef_packhorse` (lifter.pc), offline and online (done, `heli.HIRE`: from the Garage's Shop and beside Relocate); the search and the “install this mod” text go |
| Hire fee, crash fee, crash damage | Rules in `heli.lua` | Unchanged; crash damage threshold re-tuned for an 18 t airframe after testing |
| Back to my car | Swap in place or teleport | Unchanged |
| Heli beacons (`beacons.lua`) | Found while flying above 30 m | Unchanged |
| Hover Rhino (`earthFreightHover.lua`) | Online hire | No longer on hire (MadMerick, 25 Dec); its code stays, and `heli.HIRE` can bring it back |
| HUD | Truck job strip | Heli panel while flying (section 14) |
| Help page (`help.txt`) | Heli section names the forum mod | Rewritten for the Waler: controls, assist modes, hooking a load. Prices stay `{name}` values from `rulesView` |
| Changelog |  | A `changes/` file for each pull request, as the repo’s rules require |

### New: sling-load jobs

A new pure-maths module `heliFreight.lua` (no game calls, tested like the others) offers **Lift jobs** on the Heli tab, for the Lifter config:

1. The board lists 3 to 5 jobs near the player: a load at a pickup spot (a depot, a quarry, a farm) to a drop-off that is hard to drive to (a hilltop, a building site, a cabin, an island).
2. Hiring the Lifter costs the normal hire fee; the job pays on delivery.
3. Pay grows with load mass and straight-line distance, and with a bonus for drop-offs far from any road (the mod already knows road distance, so “no road” can be measured).
4. Delivered = set down inside a 10 m circle, upright, and released. A load dropped from height, or with heavy damage, pays a reduced amount or nothing, like cargo damage on truck jobs.
5. A load dropped in an emergency stays where it fell and can be picked up again within the hour.

All prices and limits are settings in `heliFreight.lua` and appear in the help page through `rulesView`, so they follow the economy’s tuning.

### Online (BeamMP)

- The Waler is an ordinary vehicle to BeamMP: node positions sync as for any car, and the flight Lua runs only on the owner’s machine. Other players see it fly smoothly as long as the sync keeps up; check how it looks at 300 km/h.
- Loads are vehicles too, so a hooked load syncs as a second vehicle. Check that coupling holds across a sync correction; if not, the owner’s client should spawn and own the load.
- Lift jobs online need the server’s job list to carry the new job type, so the trucking server needs a matching change in the same release.

### Career progression (later)

The Lifter is hire-only for the first release. Future ownership can use the same aircraft.

## Build plan, milestones and testing

Build in six milestones, each ending with something that flies and a test that proves it, starting with an ugly box that hovers. Each milestone is its own pull request (or a few), with a changelog file and help-page update where players would notice.

*Diagram: Six milestones, each closed by a flying test (build milestones · 6 stages, each with its gate)*

1\. Flying brick · Box airframe, two rotor heads · Thrust only, fixed rotor rpm · Hover test on a flat map · Gate: hovers 18 t, tests pass\
2\. Full flight model · Inflow, disc tilt, blowback · Ground effect, vortex ring · Fuselage air forces · Gate: cruise and autorotate\
3\. Controls and assists · Mixer and named controls · Easy, Assisted, Rate, Off · Tune the PID gains · Gate: keyboard circuit, land\
4\. Engines, damage, hook · Turbines and governor · Failures and blade strikes · Sling line and loads · Gate: 8 t lift, engine-out\
5\. Art and sound · Our own model and textures · Cockpit gauges and lights · Rotor and turbine sounds · Gate: no borrowed assets\
6\. Into the game · Heli tab hire and Lift jobs · Help page and changelog · Online test with BeamMP · Gate: release build ships

**Milestone 1 status.** The flying brick is in `mod/earth_freight/vehicles/ef_packhorse/` as the Lifter (test flight) configuration: a box truss (50 frame nodes, plus light ones for the latches, doors, ramp and cargo floor) with the engines in the rear tower, so the centre of mass sits near the middle between the rotors, and the model from `tools/blender/build_lifter.py` hung on it. That model now has a cockpit and cargo cabin (`lifter_interior.py`) and about 115,000 triangles, a little over the budget in "3D model and art pipeline". BeamNG has no level-of-detail switch for vehicle meshes that we could find, so the model is split into the outside, the inside and the fine detail, and `earthFreight/packhorseDetail.lua` hides the last two by camera distance with `setMeshAlpha`: about 112,000 triangles close up, 61,000 from 90 m and 44,000 from 250 m. `tools/make_packhorse_textures.py` paints its textures from scratch: one 2048 px picture each for the orange and charcoal outside, laid out by `lifter_layout.py`, and small repeating tiles for everything else. `tools/blender/make_packhorse_jbeam.py` writes the jbeam and materials. The rotor model, mixer, assists and flight maths are in `mod/earth_freight/lua/vehicle/earthFreightHeli/`, and `efHeliFlight.lua` in the vehicle folder is the game glue. The I key starts the engines. `turbine.lua` runs the two engines, the governor and the rotor speed (a full start takes about 18 seconds, quicker than the times in "Start and shutdown" so play is not held up), and the fuel it burns comes out of a normal `mainTank` of diesel: diesel rather than jet fuel so that the game's pumps and the career's Refuel work. There is no hook yet. The blades are `props` turned by `efh_rotor` (degrees), in two meshes each: the head with its blade stubs, and the blades, which `efp_blades_f` and `efp_blades_r` take away. The blur discs switch on with `efh_blur_f` and `efh_blur_r`. Four loops made by `tools/make_packhorse_sounds.py` (rotor, slow rotor, blade slap, turbines) follow rotor speed and power by `earthFreightHeli/sound.lua`. `lifter_gauges.py` lists the moving needles, which are props on the dash. `efHeliDoors.lua` opens the cockpit doors and the ramp, from the click boxes in the jbeam's `triggers` or from keys, and plays their sounds; the meshes are props. The solid doors, ramp and cargo floor are light nodes held to the frame by beams, whose lengths the script sets (`obj:setBeamLength`) as they swing. A vehicle driven in is not tied down, and its weight is not in the flight model. The hold has three slots, each for an XL cargo box (`ef_packhorse_cargo.jbeam`, the start of the parts list). The box is drawn with the game's own `cargo_load_box_xl` mesh, the one trucks and trailers carry, and only the straps are ours. The floor has room for more, but three full boxes are what the 18 t limit allows. The career puts a load's weight on the box's nodes, and `efHeliFlight.lua` weighs the nodes again every second, so a load is flown as well as carried. Each wheel pair hangs on a small stiff carrier that level arms let slide straight up and down, with a wound-up spring and damper to the roof and a bump stop after 0.16 m (`leg_nodes`, `leg_struts`). The tyres are one BeamNG `pressureWheels` wheel a leg, as wide as the pair; the front axles turn about their legs on two `hydros` driven by `efh_steer`. `ground.lua` decides the brakes, steering and taxiing. `tools/make_packhorse_dials.py` draws every dial face, screen and label into one picture. The Garage's Aircraft yard sells it, for a player with the Pilot licence (`carYard.lua`, `licence.lua`). `tests/test_heli_flight.lua` flies the same code in a small simulator built from the jbeam's node masses: it hovers empty and at 18 t, flies forward, climbs, turns on the spot and takes off.

Milestones 1 to 4 can use a plain box mesh; the real model (5) can be built alongside from milestone 2 onwards, since it only needs the node layout to stay fixed.

### Tests outside the game

The maths modules are tested in a pretend world, like the Hover Rhino’s tests: a point mass with the helicopter’s mass and inertia, stepped at 2,000 Hz, with no BeamNG.

- [x] Hover at 18,000 kg needs 11 to 14° collective and 3.3 to 3.7 MW.
- [ ] Thrust rises with forward speed at fixed collective (translational lift), peaking between 60 and 120 km/h.
- [ ] Ground effect gives 25 to 35% more thrust at half a radius, under 3% at two radii.
- [x] Vortex ring state triggers only in its band of descent and forward speed.
- [ ] With engines off and collective down, rotor rpm holds 95 to 105% in a 150 km/h glide.
- [ ] Power required at 260 km/h is under 3 MW; at 300 km/h under 3.5 MW.
- [ ] The mixer’s outputs are pure: full pedal makes no net thrust change, full cyclic forward no net lift change.
- [ ] Node pushes from the force spreader add up to exactly the rotor’s force and moment.
- [ ] Governor holds rotor rpm within 2% on a full collective step at full weight.
- [ ] Each assist mode levels the pretend helicopter from a 20° bank within 3 seconds, overshooting by under 5°.
- [x] Air density at 3,000 m is 0.74 of sea level.

### Tests in the game

- [ ] Spawn, start, hover and land on a flat map, with no jbeam warnings in the console.
- [ ] Lift-off and a circuit on keyboard only, in Assisted mode, by someone who has never flown it.
- [ ] Full-weight hover with a 6 t container, set down inside a 10 m circle.
- [ ] Engine-out landing from 300 m at full weight, with and without the auto-entry.
- [ ] Blade strike against a pole and a building; crash fee charged once.
- [ ] 30 minutes of flight with no slow drift, vibration or frame-rate drop (target: under 0.5 ms of Lua per frame).
- [ ] BeamMP: a second player watches a sling flight and a landing.
- [ ] Heli tab: hire, beacons, Back to my car, and a Lift job paid correctly.

## Reference numbers and tuning tables

The power curve is the one picture to tune against: if the in-game helicopter needs very different power at these speeds, a constant in section 7 or 11 is wrong. At full weight both engines leave a 30% margin in the hover, and the least power is needed between 140 and 160 km/h, which is also the speed to fly on one engine or in an autorotation.

*Chart: Hover at 18 t needs 3.5 of 4.6 MW; on one engine it stays up only from about 60 to 265 km/h (worked from this document's rotor model · 0 to 300 km/h at 18 t and 12 t)*

| Airspeed (km/h) | 0 | 40 | 80 | 120 | 160 | 200 | 240 | 260 | 280 | 300 |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| Power needed at 18 t (MW) | 3.46 | 3.00 | 2.21 | 1.80 | 1.72 | 1.89 | 2.26 | 2.54 | 2.86 | 3.25 |
| Power needed at 12 t (MW) | 2.07 | 1.71 | 1.26 | 1.13 | 1.21 | 1.48 | 1.92 | 2.22 | 2.57 | 2.98 |

Both engines give 4.6 MW; one engine on its emergency rating gives 2.65 MW.

Power the rotors need by airspeed, from the section 7 model, sea level, including 4% gearbox loss\
MW\
Airspeed, km/h

On one engine at 18 t, the Waler cannot hover and must fly faster than about 60 km/h; at 12 t it can hover on one engine. Players feel this as “heavy loads need a running take-off at altitude”.

### Settings in the Lua files

Every number below is a one-line setting at the top of its file, with a comment, as in the mod’s other modules. Starting values; change them only after flying.

| File | Setting | Start value | Section |
| --- | --- | --- | --- |
| rotor.lua | `RADIUS`, `BLADES`, `CHORD` | 8.0 m, 3, 0.65 m | 3 |
| rotor.lua | `LIFT_SLOPE`, `CD0` | 5.7 per rad, 0.010 | 7 |
| rotor.lua | `INDUCED_K`, `OVERLAP_K` | 1.15, 1.08 | 7 |
| rotor.lua | `CT_SIGMA_MAX` | 0.14 | 7 |
| rotor.lua | `INFLOW_LAG`, `FLAP_LAG` | 0.1 s, 0.08 s | 7 |
| rotor.lua | `HUB_MOMENT_PER_DEG` | 2,500 N·m | 7 |
| rotor.lua | `WAKE_K` table | 0.17, 0.45, 0.40, 0.25, 0.15 | 7 |
| rotor.lua | `STALL_MU_START`, `STALL_MU_END` | 0.38, 0.45 | 11 |
| mixer.lua | `PITCH_MIN`, `PITCH_MAX` | -2°, 16° | 8 |
| mixer.lua | `DCP_DEG`, `LAT_DEG`, `YAW_DEG` | 4°, 7°, 6° | 8 |
| mixer.lua | `REAR_TRIM` and `FWD_TILT` schedules | 0 to 1.5°, 0 to 4° | 8 |
| turbine.lua | `POWER_MAX`, `POWER_OEI` | 2,300 kW, 2,650 kW | 10 |
| turbine.lua | `RATIO`, `LOSS` | 62.5, 4% | 10 |
| turbine.lua | `ROTOR_INERTIA` | 16,200 kg·m² | 6, 10 |
| turbine.lua | `GOV_P`, `GOV_I` | 4, 1.5 | 10 |
| turbine.lua | `SFC`, `IDLE_FUEL` | 0.30 kg/kWh, 60 kg/h | 10 |
| air.lua | `DRAG_AREA`, `SIDE_AREA`, `PLAN_AREA` | 5.5, 32, 38 m² | 11 |
| air.lua | `PITCH_K`, `FIN_AREA` | 22 m³, 9 m² | 11 |
| assists.lua | PID gains | see section 9 table | 9 |

### Units and conventions

- SI units everywhere in code: metres, kilograms, seconds, newtons, watts, radians. Convert to km/h, degrees and percent only for the HUD and help page.
- Angles positive by the right-hand rule about BeamNG’s axes (forward minus Y, left plus X, up plus Z).
- Front rotor turns anticlockwise seen from above, rear rotor clockwise.

### Further reading

- Wayne Johnson, *Helicopter Theory* and *Rotorcraft Aeromechanics*: inflow, vortex ring state curve fit, flapping.
- J. Gordon Leishman, *Principles of Helicopter Aerodynamics*: momentum and blade element theory, ground effect, tandem overlap.
- Gareth Padfield, *Helicopter Flight Dynamics*: stability, control and simulation models.
- BeamNG documentation on jbeam, vehicle Lua controllers and couplers: the game’s own reference for sections 4, 5 and 12.

### Waler cockpit interaction

In the driver view, look down at the centre pedestal. Click the paired red engine levers to start or stop both engines. In flight, stopping requires a second press within three seconds. The small switch bank to the left of the levers toggles flight assists. The yellow-backed ramp control stays separate.

Click the right of the two centre screens for a six-second readout of engines, rotor speed, fuel, assists, ground range, vertical speed and brakes. Active engine, fuel, oil, rotor, hydraulic, door and ramp cautions appear underneath. Range uses the vehicle reference point and static terrain within 40 m. It does not measure wheel clearance. The screen artwork and levers themselves remain static. The speed needle shows horizontal ground speed while the climb needle shows vertical speed.
