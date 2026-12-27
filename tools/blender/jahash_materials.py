"""The materials of MadMerick's EF-3 Jahash, shared by the game's model and its main.materials.json."""

from jahash_gauges import LAMPS
from jahash_layout import YOKE_PLACES

# key: (material name in the game, linear colour, roughness, metallic, alpha, glow strength)
MATERIALS = {
    'orange': ('efj_paint_orange', (0.80, 0.13, 0.012), 0.38, 0.1, 1, 0),       # as the Waler's
    'graphite': ('efj_paint_graphite', (0.029, 0.041, 0.059), 0.42, 0.1, 1, 0),
    'gasket': ('efj_gasket', (0.007, 0.011, 0.015), 0.7, 0, 1, 0),
    'rubber': ('efj_rubber', (0.022, 0.024, 0.026), 0.85, 0, 1, 0),
    'ivory': ('efj_ivory', (0.90, 0.86, 0.74), 0.4, 0, 1, 0),
    'alloy': ('efj_alloy', (0.48, 0.54, 0.59), 0.3, 0.8, 1, 0),
    'strut': ('efj_strut', (0.42, 0.47, 0.51), 0.38, 0.6, 1, 0),
    'cabin': ('efj_cabin', (0.24, 0.275, 0.29), 0.6, 0.1, 1, 0),
    'inner': ('efj_inner', (0.075, 0.08, 0.088), 0.6, 0.1, 1, 0),                # dark metal and plastic inside
    'deck': ('efj_deck', (0.12, 0.125, 0.13), 0.55, 0.4, 1, 0),
    'seat': ('efj_seat', (0.055, 0.058, 0.066), 0.95, 0, 1, 0),
    'quilt': ('efj_quilt', (0.33, 0.32, 0.28), 0.95, 0, 1, 0),
    'strap': ('efj_strap', (0.42, 0.13, 0.015), 0.9, 0, 1, 0),
    'red': ('efj_red', (0.55, 0.012, 0.01), 0.4, 0, 1, 0),
    'yellow': ('efj_yellow', (0.90, 0.48, 0.02), 0.45, 0, 1, 0),
    'glass': ('efj_glass', (0.03, 0.045, 0.05), 0.03, 0, 0.22, 0),
    'lamp': ('efj_cabin_lamp', (1, 0.83, 0.55), 0.4, 0, 1, 5),
    'display': ('efj_display', (0.01, 0.30, 0.42), 0.2, 0, 1, 1),
    'nav_red': ('efj_nav_red', (1, 0.01, 0.003), 0.2, 0, 1, 3),
    'nav_green': ('efj_nav_green', (0.01, 1, 0.1), 0.2, 0, 1, 3),
    'blade': ('efj_blade', (0.029, 0.031, 0.034), 0.5, 0, 1, 0),
    'blade_tip': ('efj_blade_tip', (0.90, 0.48, 0.02), 0.45, 0, 1, 0),
    'blur': ('efj_prop_still', (0.05, 0.05, 0.05), 0.6, 0, 0.18, 0),            # unseen until the propeller is up to speed
    # The blur's yellow tip ring, and two more layers of disc and ring that come in with power (BLURS in make_jahash_jbeam.py)
    'blur_tip': ('efj_prop_tip_still', (0.90, 0.48, 0.02), 0.6, 0, 0.22, 0),
    'blur_mid': ('efj_prop_mid_still', (0.04, 0.04, 0.045), 0.6, 0, 0.16, 0),
    'blur_mid_tip': ('efj_prop_mid_tip_still', (0.95, 0.55, 0.03), 0.6, 0, 0.3, 0),
    'blur_full': ('efj_prop_full_still', (0.03, 0.03, 0.035), 0.6, 0, 0.2, 0),
    'blur_full_tip': ('efj_prop_full_tip_still', (1.0, 0.62, 0.05), 0.6, 0, 0.45, 0),
    # Each of the yoke's places has its own metal, grip and mark, unseen until the game swaps in the real ones for the one
    # place that is shown (YOKES in make_jahash_jbeam.py).
    **{f'yoke{k}_{part}': (f'efj_yoke{k}_{part}', rgb, 0.5, 0, 0, 0) for k in range(YOKE_PLACES)
       for part, rgb in (('metal', (0.48, 0.54, 0.59)), ('grip', (0.007, 0.011, 0.015)), ('mark', (0.90, 0.86, 0.74)))},
    'dial': ('efj_dials', (0.5, 0.5, 0.5), 0.35, 0, 1, 0),                      # every instrument face and label
    'mark': ('efj_gauge_mark', (0.85, 0.85, 0.80), 0.5, 0, 1, 0.5),
    'needle': ('efj_gauge_needle', (0.95, 0.25, 0.02), 0.5, 0, 1, 0.6),
    # Each warning light's lit picture, unseen until the game swaps in the dials' own material.
    **{f'lamp{i}': (f'efj_warning_{i}', (0, 0, 0), 0.6, 0, 0, 0) for i in range(len(LAMPS))},
}

# The names in 'EF-3 Jahash.blend'. The left wing tip's light is red and the right one's green.
FROM_BLEND = {
    'Safety orange': 'orange', 'Graphite': 'graphite', 'Gaskets': 'gasket', 'Bush rubber': 'rubber', 'Ivory': 'ivory',
    'Satin alloy': 'alloy', 'Cabin': 'cabin', 'Safety yellow': 'yellow', 'Smoked glazing': 'glass', 'Warm lamps': 'lamp',
    'Flight display': 'display', 'Navigation': 'nav_green', 'Navigation.001': 'nav_red',
}
