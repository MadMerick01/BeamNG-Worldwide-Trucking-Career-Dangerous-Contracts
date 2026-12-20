# BeamNG API dumps (0.41, and 0.39 kept for comparison)

Reference only. Nothing in `docs/beamng-api/` ships in the mod ZIP; `tools/package.py`
packages an explicit list of docs, and `tests/test_package.py` checks this folder stays out.

## Files

- `raw/api_dump_0.41.json.gz`: the dump of BeamNG **0.41.0.0.332972** as JSON (`roots` → `_G`, `be`,
  `core_vehicle_manager`, `extensions`, `graphicsOptions`, `scenetree`), max depth 5. Taken by MadMerick on
  20 Dec 2026. Gzipped because it is 10.6 MB unpacked.
- `raw/api_dump_0.41.txt.gz`: the same dump as flat `path : type` lines, one per function, field and
  constant (12.5 MB unpacked). Search it with `tools/api_lookup.py --path`, or `zgrep`.
- `raw/api_dump_0.41_graphics.txt`: graphics settings readable with `getValue`, and the names of
  upscaling and anti-aliasing settings.
- `raw/api_dump_0.39.json`, `raw/api_dump_0.39.txt`: the older 0.39 dump (indented text), copied unchanged
  from `MadMerick01/BolidesTheCutbyAbleMerick` `docs/beamng-api/raw` at commit `d27bd74`.
- SHA-256 of the unpacked 0.41 files: json `f2bac9e1…37e7d9`, txt `6b43ef66…3f3340`.
  0.39: json `6369eea1…f4b47a4`, txt `60a32bb3…ce5cf01`.

## Searching

```
python tools/api_lookup.py --table extensions.core_vehicles   # every function on a table
python tools/api_lookup.py --grep 'repair|spawnNew'           # function names matching a regex
python tools/api_lookup.py --path 'beamngEarth_api\.'         # every dumped path, fields and constants too
python tools/api_lookup.py --version 0.39 --table core_trailerRespawn   # the older dump
```

The tool reads 0.41 unless told `--version 0.39`. Verify each BeamNG symbol here before calling it. If it is
missing, guard the call (`if core_vehicles and core_vehicles.spawnNewVehicle then`) rather than assuming it exists.

## What the 0.41 dump covers, and what it does not

- It was taken **online, in a BeamMP session on BeamNG.Earth**. Earth's extensions (`beamngEarth_*`, including the
  modding API `beamngEarth_api`) and BeamMP's (`MP*`, `UI`, `beammp_multiplayer`) are in it, and so are many base
  game extensions the 0.39 dump never reached. Our own `earthFreight_*` extensions are not, so it was taken
  without the mod running.
- It is **cut short**. The text file stops at 200,000 lines and the JSON says `"truncated": true`. `_G` lists 421
  functions (0.39 listed 640, including `print` and `pairs`) and `package.loaded` is partial. So **a symbol missing
  from this dump has not necessarily gone from the game**: check the 0.39 dump, and guard the call.
- It was taken **outside career mode**. Only `career_career`, `career_saveSystem` and `career_branches` are loaded;
  no `career_modules_*`. Career's own repair, insurance, shops and cargo still cannot be confirmed from it.
- It is **GE Lua only**. Vehicle-side Lua (`obj:`, `beamstate`, `partCondition`, `damageTracker`) is not in it;
  vehicle-context calls go through `be:getPlayerVehicle(0):queueLuaCommand(...)` and need checking in game.
- Fields carry their type, not their value: `beamngEarth_api.MAJOR` is a number, but the dump does not say which.
- Tables the dump had already visited elsewhere appear with no functions; `tools/api_lookup.py` picks the first
  full copy (for example `_G.extensions.core_vehicles` rather than `_G.core_vehicles`).

## Checked against the mod

Every base game, BeamMP and Earth function the mod calls by name (`core_*`, `gameplay_*`, `freeroam_*`, `ui_*`,
`util_*`, `MPCoreNetwork.isMPSession`, `MPVehicleGE.getServerVehicleID`, `MPConfig.getNickname`, and the
`beamngEarth_api` calls) is in the 0.41 dump. Nothing needs changing for 0.41.

Gone since 0.39, in tables both dumps list in full. **None of these are used by the mod**:

| Gone | Notes |
| --- | --- |
| `freeroam_facilities_fuelPrice` (whole extension) | The base game's fuel price table. `freeroam_facilities` and `freeroam_gasStations` remain. |
| `gameplay_vehiclePerformance` (whole extension) | |
| `freeroam_configuratorOptions_mpOptions` (whole extension) | |
| `ui_router.showLoadingScreen`, `hideLoadingScreen`, `isLoadingScreenActive` | Use `ui_fadeScreen` (new: `isBlack`) for curtains. |
| `gameplay_missions_missionScreen.showMissionRules` | |
| `core_modmanager.getPossiblyBrokenMods` | New: `getModFromOriginArchivePath`. |
| `telemetry_core.saveTelemetryData` | |

## BeamNG.Earth's modding API (`beamngEarth_api`)

44 functions in this Earth build. Always ask `has(name)` first, as the adapter does (`earthAdapter.lua`).

| Function | Used by the mod | Notes |
| --- | --- | --- |
| `version`, `has`, `ready` | yes | Version and features. |
| `pose`, `toGeo`, `toGame`, `rebasing` | yes | Where the player is; converting between latitude/longitude and the game world. |
| `gps`, `gpsSet`, `gpsSetRoute`, `gpsRoute`, `gpsClear` | yes | Earth's GPS. |
| `places`, `place`, `buildings` | yes | Nearby named places (fuel stations, businesses) and building outlines. |
| `towns`, `_onTowns` | no | **New since our Earth notes.** Earth's own list of nearby towns. |
| `placeDetails`, `_onPlaceDetails` | no | More about one place (`DETAILS_MAX`, `DETAILS_TIMEOUT_S`). |
| `speedLimit` | no | **New.** The speed limit of the road under the car; `SPEED_ROAD_M` is probably how far it looks for a road. |
| `inTunnel` | no | **New.** Whether the car is in a tunnel. |
| `weather` | no | Earth's current weather. |
| `notify` | no | **New.** Earth's own pop-up message. |
| `on`, `off` | no | Subscribe to Earth's events instead of polling. The mod already uses the `onBeamNGEarthRebased` and `onBeamNGEarthTeleported` hooks. |
| `groundHeight`, `collisionReady`, `loadedBuildings`, `inWorld`, `connected`, `position`, `teleport`, `earthVersion`, `addonOptions`, `fromOldFrame`, `fromOldFrameDir` | no | Ground and loading checks, teleporting, and converting positions across a rebase. |

Arguments and return values are not in the dump: read Earth's `api.lua` before using a new one.

## Ideas for the trucking mod

Things in 0.41 (or in the Earth and BeamMP builds it was taken with) that the mod does not use yet. Each needs a
check in game before it is relied on.

| Idea | Symbols |
| --- | --- |
| **Speed limits on real roads**: a fine or a lost bonus for speeding with dangerous goods, and the limit shown at the top of the screen. | `beamngEarth_api.speedLimit`; `ui_appContainers_topCenter.setSpeedTarget`, `getSpeedTarget`, `clearSpeedTarget` (new in 0.41) |
| **Tunnel rules for dangerous goods**: real hazmat loads are banned from many tunnels; a fine, or a GPS warning. | `beamngEarth_api.inTunnel` |
| **Weather pay**: extra pay for rain, snow, fog or night driving, and a slippery road warning. | `beamngEarth_api.weather`; `beamngEarth_weather.current`, `precipPct`, `darkness`, `describe`, `serverWetGrip` |
| **Earth's own towns** to feed town boards, instead of or alongside the mod's own lists. | `beamngEarth_api.towns` |
| **Customer details** (business name, type) for depots and drop-offs. | `beamngEarth_api.placeDetails` |
| **Big centre messages** for deliveries and payouts. | `ui_appContainers_topCenter.showFlashMessage` (new), `getActiveFlashMessage`; `beamngEarth_api.notify` |
| **Road trains as one chain**: the whole train from the truck, without tracking couplers ourselves. | `core_trailerRespawn.getVehicleTrain`, `getVehicleTrainHead`, `isVehicleCoupledToTrailer`, `getTrailerData` (also in 0.39, unused) |
| **Trailers across a rebase**: Earth re-couples trailers itself when it moves the world, so trailer code should let it finish. | `package.loaded["beamngEarth/rebase"]`: `couplings`, `recoupleStart`, `recoupleTick`, `recoupleCommand` |
| **Crash penalties on cargo**: notice a crash with a trailer attached. | `gameplay_util_crashDetection`: `addTrackedVehicleById`, `isVehCrashing`, `removeTrackedVehicleById` |
| **Paid refuelling and nearest fuel station**. | `freeroam_gasStations.refuelCar`; `beamngEarth_finder.nearest`, `lowFuelStep`; `beamngEarth_core.requestStations` |
| **Passengers for VIP runs**: a dummy passenger in the seat. | `gameplay_seatOccupants`: `setDummyOccupant`, `clearDummyOccupant`, `getSeats` |
| **Online**: a company tag or licence next to player names, and a marker to a player who calls Mayday. | `MPVehicleGE.setPlayerNickPrefix`, `setPlayerNickSuffix`, `groundmarkerToPlayer`, `getDistanceMap` |
| **Delivery bays**: check the trailer is parked in the bay. | `gameplay_parking.findParkingSpots`, `checkParkingSpot`; `freeroam_facilities.getParkingSpotsForFacility` |
| **Units the player chose** for distances and weights. | `core_locales.withUnit`, `getUnitSeparator` (new) |
| **Hot days for refrigerated loads**, and the game's day length for timed jobs. | `core_environment.getTemperatureK`; new `getDayCycleSeconds`, `setTemperatureProfile` |
| **Loading curtain**: know when the screen has gone black. | `ui_fadeScreen.isBlack` (new) |
| **Game time from BeamNG's servers**, for daily contracts that can't be gamed by changing the PC clock. | `SecureComm.getServerTime`, `getServerTimeOffsetSeconds` (new) |

## Where the HUD's next features live

Checked again in 0.41. Symbols marked † are not in the 0.41 dump, which is cut short (see above); they were in 0.39.

### Repair vehicle

| Symbol | Notes |
| --- | --- |
| `extensions.core_vehicle_manager.reloadVehicle` | Respawns physics for a vehicle, which restores it undamaged. |
| `extensions.core_vehicles.reloadVehicle` | Same idea via the vehicles extension. |
| `package.loaded["vehicle/recovery"]` †: `recoverInPlace`, `startRecovering`, `stopRecovering`, `saveHome`, `loadHome` | Recovery/rewind helpers. |
| `extensions.core_recoveryPrompt`: `addButton`, `removeButtonById`, `setButtonEnabledById`, `setButtonLimits`, `handleCurrRecoveryOption`, `setDefaultsForFreeroam` | The game's recovery menu; a place to hang a paid "repair" option. |
| `extensions.gameplay_util_damageAssessment`: `getOverallDamageLevel`, `getSectionsDamageInfoRaw`, `calculateDamageVariation`, `getTextualBeamDamageLocations` | Read damage to price a repair. |
| `extensions.gameplay_missions_missionScreen.getRepairCostForStartingRepairType` | The game's own repair pricing for missions. |
| `_G.vehicleReset` †, `_G.resetGameplay` † | Global reset hooks. |

### Purchase / spawn vehicle

| Symbol | Notes |
| --- | --- |
| `extensions.core_vehicles.spawnNewVehicle`, `replaceVehicle`, `spawnDefault`, `cloneCurrent` | Spawn a new vehicle or swap the player's current one. |
| `extensions.core_vehicles.getModelList`, `getModel`, `getConfigList`, `getConfig`, `getVehicleDetails`, `getCurrentVehicleDetails` | Build the "for sale" list; config data carries values such as price. |
| `extensions.core_vehicles.removeCurrent`, `removeAll`, `removeAllExceptCurrent` | Remove vehicles. |
| `package.loaded.spawn` †: `spawnVehicle`, `spawnPlayer`, `pickSpawnPoint`, `safeTeleport`, `placeTrailer` | Lower-level spawn placement. |
| `extensions.core_multiSpawn`: `spawnGroup`, `setVehicleSpawnData`, `createSpawnPositions` (new) | Groups of vehicles. |
| `_G`: `canSpawnAnotherVehicle`, `fillVehicleSpawnOptionDefaults`, `sanitizeVehicleSpawnOptions` †, `getPlayerVehicle` | Spawn option helpers. |
| `extensions.core_vehicle_manager`: `getPlayerVehicleData`, `getVehicleData` | Read a spawned vehicle's config. |

### Purchase / fit parts

| Symbol | Notes |
| --- | --- |
| `core_vehicle_partmgmt`: `getConfig`, `setConfig`, `setPartsConfig`, `setPartsTreeConfig`, `setNewParts`, `selectParts`, `hasAvailablePart`, `getConfigOfVehicle`, `setConfigOfVehicle` | Read and change fitted parts. |
| `core_vehicle_partmgmt`: `resetPartsToLoadedConfig`, `resetAllToLoadedConfig`, `setConfigVars`, `setConfigPaints` | Revert parts, tuning vars and paint. |
| `extensions.core_vehicles.openPartsSelectorUI` | Opens the game's own parts UI. |
| `core_inventory`: `addItem`, `getItem`, `getItemList`, `removeItem` (field `itemsTable`) | Generic item inventory; a candidate store for owned parts. |
| `extensions.util_richPresence`: `onPartShoppingStarted`, `onPartShoppingTransactionComplete`, `onPartShoppingCancelled` | Hook names show a part-shopping flow exists in career, even though its module is not in this dump. |
