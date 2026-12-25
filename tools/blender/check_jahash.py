"""Linearised parked-frame check. Run with Python and NumPy after make_jahash_jbeam.py.

Wheel contact is idealised as vertical support under each axle. Omit tyres,
camera, damper forces, stops and geometric stiffness. This is a diagnostic
for missing braces or large deflections, not a BeamNG dynamics simulation.
"""

import json
from pathlib import Path
import numpy as np

folder = Path(__file__).resolve().parents[2] / "mod/earth_freight/vehicles/ef_jahash"
part = json.loads((folder / "ef_jahash.jbeam").read_text())["ef_jahash"]
nodes = [row for row in part["nodes"][1:] if isinstance(row, list)]
index = {row[0]: i for i, row in enumerate(nodes)}
xyz = np.array([row[1:4] for row in nodes])
force = np.zeros_like(xyz)
force[:, 2] = [-9.81 * row[4]["nodeWeight"] for row in nodes]
stiffness = np.zeros((xyz.size, xyz.size))
for section in ("beams", "hydros"):
    settings = dict(beamType="|NORMAL", beamPrecompression=1)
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
for axle in ("gn_p", "gl_p", "gr_p"):
    i = 3 * index[axle] + 2
    stiffness[i, i] += 1e9

# Fuel follows the JBeam tank nodes. Condense equal cargo loads onto the
# c1 floor at their combined centroid. This preserves the pitch moment.
fuel_nodes = [i for i, n in enumerate(nodes) if n[4].get("engineGroup") == "fuel"]
deck = [index["c1fl"], index["c1fr"]]
assert fuel_nodes and abs(xyz[deck, 1].mean() - 0.216) < 1e-5
for fuel, cargo in [(0, 0), (390, 0), (390, 920), (10, 920)]:
    rhs = force.copy()
    rhs[fuel_nodes, 2] -= 9.81 * fuel / len(fuel_nodes)
    rhs[deck, 2] -= 9.81 * cargo / 2
    movement = np.linalg.lstsq(stiffness, rhs.flatten(), rcond=1e-12)[0].reshape(
        (-1, 3)
    )
    roots = movement[deck, 2].mean()
    tips = movement[[index["wl3ft"], index["wr3ft"]], 2]
    drop = roots - tips
    print(
        f"{fuel} kg fuel, {cargo} kg cargo: deck settles {-roots*1000:.1f} mm, "
        f"tips relative to deck {drop[0]*1000:.1f} / {drop[1]*1000:.1f} mm down"
    )
    assert abs(drop[0] - drop[1]) < 0.002
    assert max(abs(drop)) < 0.05
    assert abs(roots) < 0.15
