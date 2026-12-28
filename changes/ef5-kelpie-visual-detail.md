# EF-5 Kelpie visual detail

**Added fine welded plate seams along the ferry's green hull sides, following the existing flare and paint bands.** The seams are subtle at normal distance and help the hull read as built steel up close.

- **Sharper hull finish.** Added hull plate seams, engine-room service runs, fastened access plates, clear deck stencils, and towing-winch cable grooves.

Added service conduits and clamps above the engine-room side openings, small access plates with visible fasteners, and restrained `KEEP CLEAR` and `TOW LINE` deck stencils. The aft winch now has cable grooves and fairlead rollers. These details stay clear of the existing doorways, stairs, wheelhouse sightlines, and deck routes. No shared dimensions or collision geometry changed.

New seam and hose finishes are defined in `tools/blender/kelpie_materials.py`. The editable Blender scene was rebuilt from `tools/blender/build_kelpie.py`.

The installed system Blender is 4.3.2 and does not provide `bpy.ops.wm.collada_export`. The requested Blender 4.5 download endpoint returned HTTP 403, so the existing game `.dae` could not be regenerated here. The new Blender scene built successfully, but the game model and DAE-based preview renders still need a run on a machine with the project's Collada-enabled Blender 4.5 setup. Python tests were run separately.
