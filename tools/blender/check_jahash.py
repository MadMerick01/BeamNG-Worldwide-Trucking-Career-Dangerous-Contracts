"""Linearised parked-frame check. Run with Python and NumPy after make_jahash.py.

Wheel contact is idealised as vertical support under each axle. Omit tyres,
camera, damper forces, stops and geometric stiffness. This is a diagnostic
for missing braces or large deflections, not a BeamNG dynamics simulation.
"""

import json
from pathlib import Path
import numpy as np

folder = Path(__file__).resolve().parents[2] / "mod/earth_freight/vehicles/ef_jahash"
part = json.loads((folder / "ef_jahash.jbeam").read_text())["ef_jahash"]
nodes = part["nodes"][2:]
index = {row[0]: i for i, row in enumerate(nodes)}
xyz = np.array([row[1:4] for row in nodes])
force = np.zeros_like(xyz)
force[:, 2] = [-9.81 * row[4]["nodeWeight"] for row in nodes]
stiffness = np.zeros((xyz.size, xyz.size))
for section in ("beams", "hydros"):
    settings = {}
    for row in part[section][1:]:
        if isinstance(row, dict):
            settings.update(row)
            continue
        if settings["beamType"] == "|SUPPORT":
            continue
        i, j = index[row[0]], index[row[1]]
        delta = xyz[i] - xyz[j]
        length = np.linalg.norm(delta)
        assert length > 0
        gradient = np.zeros_like(xyz)
        gradient[i], gradient[j] = delta / length, -delta / length
        spring = settings["beamSpring"]
        stiffness += spring * np.outer(gradient, gradient)
        force += spring * (settings["beamPrecompression"] - 1) * length * gradient

# Exactly the six rigid-body motions should be free before axle support.
modes = np.linalg.eigvalsh(stiffness)
assert (abs(modes) < 1e-5).sum() == 6, modes[:10]
for axle in ("Np", "Lp", "Rp"):
    i = 3 * index[axle] + 2
    stiffness[i, i] += 1e9
movement = np.linalg.lstsq(stiffness, force.flatten(), rcond=1e-12)[0].reshape((-1, 3))
for tip in ("w031", "w231"):
    drop = -movement[index[tip], 2]
    print(f"{tip}: {drop*1000:.1f} mm vertical deflection")
    assert abs(drop) < 0.05
