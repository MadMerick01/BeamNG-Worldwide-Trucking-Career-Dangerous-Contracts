# Physical Depots v0.1 | Review guide

This single-player candidate builds on upstream Build 382 (`d4402a8`). Players keep their existing base and territory. Buying a physical yard inside that territory is optional. The branch also brings in business freight, which is absent from that baseline.

## What to review first

1. Review business pickups and deliveries (`0d1a004`), catalogue performance (`d93ddc3`) and seeded offers (`74f2527`) together or in sequence. These commits precede physical depots. The 702 catalogue tiles account for most of the diff. [Data attribution](mod/earth_freight/freight-catalog/NOTICE.txt) accompanies the tiles.
2. Check the road fit, foundation collision, home arrival and scene reconstruction. Try a flat site and a raised yard near a sloping road. Cancel a placement, then confirm one and check the debit.
3. Check ownership across save and reload. Park an empty trailer inside a bay, disconnect and drive clear. Verify automatic storage, retrieval, road train coupling, gate movement and Dispatch pickup at the marked freight point.
4. Test a bulk delivery, refuel and compare balances before and after relocation and redevelopment.

## Installing a review copy

Use a backed-up or disposable single-player profile with BeamNG.Earth 1.11 or later and its companion app running. From the branch root run `python tools/package.py`. Put `dist/worldwide-trucking-dangerous-contracts.zip` in the BeamNG user mods folder, still zipped. Disable other copies of the mod. Add **Worldwide Trucking HUD**, start a career or load a test save, and buy a base if needed.

## Yard choices

| Layout | Size | Width x length (m) | Bays | Price |
| --- | --- | ---: | ---: | ---: |
| Micro Depot | Micro | 34 x 52 | 2 | $300,000 |
| Compact Workshop | Small | 72 x 108 | 5 | $600,000 |
| Transport Depot | Medium | 100 x 150 | 10 | $1,200,000 |
| Warehouse Depot | Medium | 112 x 160 | 10 | $1,500,000 |
| Road Train Depot | Large | 192 x 280 | 20 | $2,300,000 |
| Distribution Centre | Large | 200 x 300 | 20 | $2,600,000 |

Park near open ground and choose **Place depot**. Use the aerial camera and coarse or fine controls to position and rotate the yard. The planner prefers road elevation, fits a driveway and adapts the foundation and stone retaining walls to terrain. Green indicates road access, amber permits an off-road ramp, blue waits for data or construction and red blocks placement. Confirmation rechecks the site. Return to the vehicle and stop to save.

Moving the same layout inside the base territory is free. Redevelopment costs the full new price. Complete deliveries and clear active vehicles first. Upgrades, fuel and fleet carry over. Excess units stay stored. Up to eight parked units are displayed. Five older layouts remain available to the save loader.

Paid home travel looks for a roadside position clear of construction. Unloaded terrain cannot be collision-tested remotely. An unsurveyed site may initially use geometric clearance until Earth streams in and the controller rechecks. A larger vehicle may need a new survey. Moving or hitched vehicles are never forcibly realigned. Drive clear if reconstruction is waiting for an occupied yard.

## Fuel and freight

The $100,000 station holds 200,000 L combined. Diesel and gasoline are tracked separately. The first purchase grants 500 L of each once. Buy bulk fuel at a 25% discount, haul it back in suitable equipment, unload at the station and refuel from the matching reserve.

Local discovery, compass guidance and regional searches run independently. Open Dispatch to request offers. Compare repeated visits at the same pickup and job count, try the distance filters and check pay against the native rules. The seeded board retains the original distance bands and reward calculations. Regional searches can still pause on cold data. Performance diagnostics default to off.

Try taking a business job at the door and from the cab. Verify the destination in the existing STICKMAN GPS. Check BeamNG custom distance, mass, volume and consumption settings and disable automatic HUD opening to test manual Dispatch access.

## Evidence and limits

Run `python -m pip install -r tests/requirements.txt` and `python tests/run.py` with Node.js on PATH. The review run covered 68 Lua suites, 135 Node tests and 38 Python tests. Initial failures in payment and HUD fixtures passed on targeted reruns after the tests were updated for the payment callback and panel lifecycle. The standalone ZIP passed CRC, duplicate-name and LuaJIT compilation checks.

Prior single-player reports confirm driveway regeneration and relocation, smooth driveway crossing and an elevated Micro yard with stone walls and driveway at Oberkrimml. Release 8.5 placement and arrival checks included simulated road profiles and read-only saved-site checks. Remote arrivals still need live review. No new live session was conducted for this branch.

## Multiplayer work before deployment

Physical depot gameplay remains single-player. The authority example under tests is only a simulation. Merick should compare against the current live server before planning private server tests. Server work includes corporate roles and ownership checks, authoritative purchases and debits, shared fuel accounting, fleet ownership and asset synchronisation. Exercise simultaneous purchases, withdrawals and retrievals, late joins, scene streaming, reconstruction, reconnects and persistence across restarts before enabling multiplayer use.
