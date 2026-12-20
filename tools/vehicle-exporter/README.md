# BeamNG Vehicle Catalogue Exporter

This optional developer tool collects local vehicle data for choosing entry-level dealership stock. The career ZIP does not include it. It needs no career save and makes no vehicle changes.

## Run in BeamNG.drive

1. Use the launcher to open the active user folder. For the cleanest factory list, disable other vehicle mods first.
2. Put the standalone ZIP in `mods/` and enable it. Alternatively copy this folder's `lua` directory to `mods/unpacked/vehicleExporter/lua`. Use just one installation.
3. In single-player Freeroam, wait for the vehicle selector to populate, close it, open the console and choose **GE Lua**. Run this single line.

```lua
extensions.load("earthFreight_vehicleExporter"); extensions.earthFreight_vehicleExporter.export()
```

4. The scan reads the mounted JBeam files synchronously. The game may pause briefly. Look for the **vehicleExporter** summary in the console or beamng.log.
5. Find `earth_freight_vehicle_catalogue.json` at the root of the active user folder. A repeat scan replaces this file. Check the counts and review the contents before sharing. Disable the exporter when finished.

To build the ZIP from source, run `zip -r ../../vehicleExporter.zip lua` from this directory. The first directory inside the ZIP must be `lua/`.

## Reading the report

- `models` groups entries by model key. Each model's `configs` lists price-sorted configurations with unpriced entries last. The cheapest entry may be a special variant. Review body style, config type, drivetrain and equipment before selecting a work vehicle.
- Each configuration pairs a virtual PC path with its preview path and explicit parts. Empty slot values indicate removed parts. Default parts may be implicit. The report does not resolve a fully assembled vehicle or guess axle counts. Missing fields mean the game supplied no usable value.
- `availableParts` lists JBeam definitions by model directory. `commonParts` lists shared definitions once. Match part IDs against these dictionaries to find names and values. Directory membership does not establish compatibility. Prices are raw game data.
- The scanner uses file origins and BeamNG source labels. It skips recognised custom and external configurations and Earth Freight presets. Unlabelled candidates with companion info files are marked unknown when provenance cannot be determined. Check these manually. Missing origin information can also affect part listings.
- Inspect `stats` for unreadable configs, missing explicit parts, empty directory scans and unreadable JBeam files. If counts look wrong, include the console summary and game version when reporting the issue. The tool exports metadata only and does not generate pictures or choose stock.
