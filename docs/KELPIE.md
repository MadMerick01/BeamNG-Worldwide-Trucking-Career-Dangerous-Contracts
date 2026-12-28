# EF-5 Kelpie tug barge

28 December 2026 · MadMerick

A first drivable version of our own tug barge: a ferry's flared bow that opens on two doors, a folding ramp a truck drives
up, an open well deck, a tug's house and wheelhouse aft, twin diesels under twin stacks and two water jets. It is in the
game's own vehicle selector (Earth Freight, EF-5, a Boat), and the career's Hire EF-5 Kelpie tab hires it beside the
player's truck (see [The hire](#the-hire)). It can't be bought or given jobs yet.

| What | Where |
| --- | --- |
| Sizes, hull shape and the bow's hinges, shared by the model and the frame | [kelpie_layout.py](../tools/blender/kelpie_layout.py) |
| Model and concept pictures (Blender 4.5 for the model: Blender 5 has no Collada exporter) | `blender -b --factory-startup -P tools/blender/build_kelpie.py -- export mod/earth_freight/vehicles/ef_kelpie/ef_kelpie.dae` |
| Editable Blender file of the boat as the game has it, walk-in decks included, screens packed in: [EF-5 Kelpie.blend](../tools/blender/EF-5%20Kelpie.blend) | `blender -b --factory-startup -P tools/blender/build_kelpie.py -- blend "tools/blender/EF-5 Kelpie.blend"` (build_kelpie.py stays the source: rebuild it after changing the script) |
| Frame, materials and configuration | `python tools/blender/make_kelpie_jbeam.py`, colours in [kelpie_materials.py](../tools/blender/kelpie_materials.py) |
| Bridge screen pictures (radar, chart, engines, conning, alarms, and the controls card over the helm), drawn in plain Python into `vehicles/ef_kelpie/textures/` | `python tools/blender/kelpie_screens.py` (the model export runs it too) |
| Selector pictures, and a check that the moving parts swing right | `blender -b --factory-startup -P tools/blender/kelpie_preview.py -- ef_kelpie.dae default.jpg [open] [front/stern/bow/bridge]` |
| Driving maths, with every setting at the top | [drive.lua](../mod/earth_freight/lua/vehicle/earthFreightKelpie/drive.lua) |
| Where the doors and ramp are as the bow opens | [bow.lua](../mod/earth_freight/lua/vehicle/earthFreightKelpie/bow.lua) |
| Game glue: controls, water, pushing the nodes, the bow, sounds | [efKelpieDrive.lua](../mod/earth_freight/vehicles/ef_kelpie/lua/controller/efKelpieDrive.lua) |
| Tests | [test_kelpie_drive.lua](../tests/test_kelpie_drive.lua), [test_kelpie_game.lua](../tests/test_kelpie_game.lua) |

## How it floats

- The hull is 20 stations of eight nodes each: the deck's edges and middle, the sides at the bow doors' split height
  (0.72 m), the bilges and the keel. Its skin is one closed set of triangles in the pressure group `efk_hull`, facing out,
  and the game floats it by itself. The top of that skin is the deck a truck stands on.
- `make_kelpie_jbeam.py` works out how much hull is under the drawn waterline (585 m³) and makes the empty boat weigh
  115% of that in fresh water, 673 t. The game's water holds a hull up harder than real water: at 90% (527 t) it rode
  0.4 m high, the antifouling and the jets out of the water. Under way `drive.RISE` lifts it about 0.6 m at full speed
  and the bow lifts 1.5°, so the stern doesn't squat. The weight is low, and leaned along the boat so its
  middle sits over the middle of the hull under water: it floats level.
- Bulwarks and the engine-room casing are collision triangles on frame nodes, so a truck can't drive off the side or
  through the house. The frame's beams are very stiff and take a beaching at speed before they bend.

## How it drives

- W, S and the steering are the game's own throttle, brake and steering. Every node gets the same push for its weight,
  like the aircraft, and nothing pushes unless the bottom is in water (`obj:inWater`), so beached or airborne it just sits.
- The jets push 2.3 m/s² from a standstill, loaded or not. The water's drag grows with the square of the speed and matches
  the jets at `TOP`, 200 km/h: about 20 s to 100 km/h and 45 s to the top. The brake reverses the jets: it stops, then goes
  astern up to 22 km/h. With the bow open it can't go faster than 12 km/h.
- The hull grips sideways like a keel. The jets turn it at up to 0.22 rad/s slowly and 0.7 g sideways fast, about 900 m
  across at full speed, and some even standing still. Astern it steers like a car in reverse.
- It leans into its turns (half a banked turn's angle, up to 10°), lifts its bow 3° at full speed, and the water damps
  bobbing, rolling and pitching. The hull triangles have no drag of their own: all of the water's drag is in `drive.lua`.

## The bow

- O (X on a gamepad) opens or closes it, in 12 s: the doors swing out 108° first, then the ramp's first piece tips down
  from standing while the second swings up over its top and lies in line with it, 6° downhill, ending past the forefoot.
  It only opens below 11 km/h.
- `efk_open` (0 to 1) is the only value: `bow.lua` turns it into the props' angles (`efk_door`, `efk_ramp1`, `efk_ramp2`)
  with the same sums as `kelpie_layout.py`. The second piece's prop hangs on three nodes of the first piece, so it follows.
- The ramp's solid nodes (`r1..`, `r2..`) are held by struts to the bow's fixed nodes; the controller sets each strut's
  length to where its node goes, the way the Waler holds its ramp, so a truck can drive up it. Another player's copy
  follows the value BeamMP brings in.

## The hire

[kelpie.lua](../mod/earth_freight/lua/ge/extensions/earthFreight/kelpie.lua), tested in
[test_kelpie_hire.lua](../tests/test_kelpie_hire.lua).

- Unlike the other hires it doesn't take the car's place: the truck stays parked and the Kelpie is a second vehicle.
  Take the Kelpie's wheel and Back in my truck switch between them (within `SWITCH_METRES`, 1.5 km), and Back to my car
  puts the player in the truck and takes the Kelpie away, but not with the truck on board.
- Where it comes out: the earth adapter's `waterProbe` reads BeamNG.Earth's water near the truck. Earth's sea and lake
  tiles are WaterBlocks kilometres across, over land too: a block's surface is at its position (tilted to the local
  vertical at its middle), and there is water where the ground, which Earth's server carves under the sea, is below it.
  A ray down from the surface finds piers and other objects on the bottom. Rivers come with their own width and depth.
- `kelpie.find` looks at a 5 m grid within `SEARCH_METRES` (300 m) of the truck, and takes the nearest point where all
  of a 48 m by 16 m patch, lined up with its bow pointing at the truck, is at least `MIN_DEPTH` (3 m) deep.
- It is spawned with the game's safe spawn off (that drops a vehicle onto whatever is under it, here the sea floor),
  the middle of its box `CENTRE_HEIGHT` above the water so it floats where it lands.
- Only a test in the game can show how deep Earth's sea really is near the shore, whether the boat comes out level and
  the right way round, and whether a second vehicle works on every server (each one counts against its car limit).

## Not done yet

- Buying it in the career, and jobs by sea.
- The procedural rust, grime and deck-plate patterns of the concept pictures: the game model is in plain colours.
- The ramp's hydraulic rams and the jets' turning nozzles don't move, so they are left out or fixed for now.
- Its own engine sound: two big diesels, made from scratch by `tools/make_kelpie_sounds.py` (numpy and ffmpeg) into `vehicles/ef_kelpie/sounds/diesel.ogg`. The game raises its pitch with the throttle.
- Not yet driven in the game: every setting is a starting value to tune.

## Small moving parts

Besides the bow, the radar scanner `efk_radar` turns by a prop on the hull's frame nodes (electrics `efk_radar`, 24 rpm
all the time), on its own post at the front of the wheelhouse roof. Its origin sits on its spindle, so it turns in place.
The jets are inside the hull: MadMerick liked the transom better without nozzles (29 Dec), and the wheelhouse has no
glass, for a clear view from the wheel.

## Lessons from the first drives

- The hull's triangles keep the game's default `dragCoef`. The game's water forces go through triangle drag, and with
  `dragCoef: 0` the Kelpie sat on the sea floor in 3 m of water, with or without pressure. The flat_top_barge, which floats,
  leaves both alone. (BeamNG's pressurePSI is over the outside air, PSItoPascal in `lua/vehicle/ve_utils.lua`, so 2 psi
  was never a vacuum; it stays gone, as on the barge.)
- Every node must be held in all three directions. The ramp's nodes lie in one face, so the trio that carries piece two
  also needs struts to the bow, or it swings across that face and the ramp flops.
- Nodes must carry their beams in one 1/2000 s step: 40 kg nodes on thirty stiff beams blew the boat apart on spawn.
  `test_kelpie_game.lua` checks all three.

## Autopilot and walking the deck

K (`efk_hold`, gamepad Y) hands the helm to `drive.holdStick`: the jets' power as it is (not the throttle key, which is
often let go right after), and the helm steering back onto the course it had (`drive.course`, clockwise from north). A
firm touch of the stick (`drive.letsGo`) by a seated driver takes it back, but only once the stick has been let go after
K, so holding W through K doesn't switch it straight off. With nobody seated it keeps sailing. U (`efk_walk`) turns the autopilot on and asks the
game for walking mode on the open deck ahead of the engine casing, to port of where a truck parks (`DECK_SPOT`: put
inside the casing, the walker fell through the hull). The game sets a new walker down clear of every vehicle's
bounding box (`spawn.safeTeleport`), which holds the whole deck, so for 2.5 s after U the controller puts it back on the
deck spot with `setPosRot` whenever it is more than 1.5 m away (`gameplay_walk.setWalkingMode`, or BeamMP's `requestWalkingMode`, forced
past the game's stopped-only rule). The game's walker measures its speed against what it stands on, so it can walk a
moving deck. The game's own get-in key still only works once the boat is slow, so the hire tab's Take the Kelpie's
wheel is the way back under way. Cameras: `driver` in the captain's chair and `flybridge` on the wheelhouse roof.

The windows are a light tint like the Jahash's, one-sided: the first, pale and two-sided, looked milky from inside, since
each pane is a thin box and you looked through four faces. The keys are on a card over the helm (`efk_screen_5`, the
overhead panel tilted to face the chair) and on the dash banner while at the wheel; `kelpie_preview.py ... bridge` and
`... controls` render the view from the chair.

## The swell

MadMerick wants the Kelpie to go up and over real rolling waves (29 Dec). While a Kelpie is hired,
[swell.lua](../mod/earth_freight/lua/ge/extensions/earthFreight/swell.lua) turns on the game's own vertex waves in
every WaterBlock and WaterPlane (the water shader lifts a point by the sum of `waveMagnitude * sin(time * waveSpeed +
x * waveDir.x + y * waveDir.y)`): a 70 m swell 1.1 m high, a 46 m cross swell and a 24 m sea. They stand still
(`waveSpeed` 0), so the Kelpie and the picture agree without the shader's clock. The hire (`c:kelpieSwell`) puts them
back on every 2 s, as BeamNG.Earth makes new sea tiles, tells the Kelpie the same waves (`efKelpieDrive.swell`), and
puts each water object's own waves back when the hire ends. The Kelpie lifts each node by `drive.SWELL_STIFF` (0.6 g)
per metre the swell's surface is above the still water there, about what the game's water gives, so it rides up the
crests and drops into the troughs.

If the game makes the waves' directions one long (6.3 m crest to crest, too short to ride), it is noticed by reading
them back, logged as `kelpie_swell_off`, and the water goes back to how it was. `kelpie_swell` logs how many water
objects took it and how finely they are drawn (`gridElementSize`): waves much shorter than a few grid steps don't show.
Only the Kelpie feels the swell; other vehicles still feel flat water.

The Waves slider on the hired card (`c:kelpieWaves`, MadMerick, 29 Dec, for testing) scales every wave from 0 (calm) to `swell.MOST` (4) times the heights above, at once on the sea and the Kelpie.

Rolling waves (MadMerick, 29 Dec, "do they roll through like real waves?"): by default the waves now move. Each has a
`waveSpeed` of `beats * 2π / swell.ROLL_PERIOD` (13.4 s; the 70 m swell passes every 6.7 s, like a real one), so all
three repeat every 13.4 s. A wave with speed runs from its bearing. The shader runs them on its own clock (`elapsedTime`,
which Lua can't read; it does use world coordinates, `mul(modelMat, undulateData)`, so the frozen pattern lines up across
tiles). The Kelpie uses `obj:getSimTime()` plus a sync from the hired card's Sync slider (0 to 13.4 s), which the
player slides until the boat rises as each crest reaches it. The Rolling box switches back to standing waves, which
need no clock. Whether the two clocks keep step (pausing, slow motion) is to be seen in game.

Riding the waves (MadMerick, 29 Dec, "less damping may let the boat ride the waves better"): heave was already
following the swell (its natural period is about 2.6 s, the waves' 6.7 s), but the trim and the roll and pitch damping
worked against the horizon, so the boat only tilted about three quarters as much as the waves, and late.
`drive.sea` now works out the surface's tilt along and across the boat under its centre, how fast that tilt changes
as the waves pass and the boat sails through them, and how fast the surface rises. `update()` aims for that tilt (plus
the bow lift and the lean into turns) and damps only against moving differently from the water, heave included. On flat
water it behaves as before.

A 0.6 m rolling swell, calm for loading (MadMerick, 29 Dec): in game, rolling waves drift out of step with the boat as
the shader's clock and the Kelpie's sim time run at slightly different rates, and a sync can't hold it; at 0.6 m crest
to trough (`swell.DEFAULT`, a quarter of `WAVES`' heights) it doesn't show. So the swell always rolls at that size, and
the Sync slider and the Rolling box are gone (the Waves slider stays, for testing). When the bow starts to open the
Kelpie tells the hire (`earthFreight_core.kelpieBow(id, true)`), and the swell fades to calm over `swell.FADE` (5 s),
about the time the ramp takes; once it is shut again (`false`) the swell fades back in.

## Walking inside

MadMerick wants to walk into the decks below and up stairs to the bridge, with open doorways and no doors (29 Dec). The
walker stands only on collision triangles, so the walk is in the frame (`make_kelpie_jbeam.py`'s `inside()`, light
nodes named `i…`, sizes in `kelpie_layout.py`) as well as the model:

- The engine-room casing has an open doorway in its front wall and one in each side wall (`FRONT_DOOR_X`,
  `SIDE_DOOR_Y`, 2.1 m high). The engine room is now in the game model too.
- Stair one (about 33°) runs from just inside the front doorway, aft between the two engines, up through a well in the
  boat deck (`HOLE1`) into the crew house. The side doorways lead to the engine room's side aisles.
- The crew house is a room now: walls, a ceiling with lights, and open doorways in both sides onto the boat deck. Stair
  two (about 32°) runs across its back, up through a well (`HOLE2`) onto its roof behind the wheelhouse, which has a
  rail round it.
- The wheelhouse has an open back doorway (`BACK_DOOR_X`) from that roof, a collision floor, and a wall up to the
  window sills. The extinguisher moved and the roof vents moved into the corners to keep the way clear.

The decks under the main deck are below the waterline, and the game draws its sea through a hull (and floats a walker
there), so the walk stays above the main deck. The crew house walls have no collision yet, so a walker can pass
through them.
