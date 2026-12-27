"""The materials of MadMerick's EF-2 Waler, shared by the Blender model and the game's main.materials.json."""
from lifter_gauges import LAMPS
from lifter_layout import CYCLIC_PLACES, PAINTED, TILE_OF

# key: (material name in the game, linear colour, roughness, metallic, alpha, glow strength)
MATERIALS = {
    'paint': ('efp_paint_orange', (0.80, 0.13, 0.012), 0.42, 0, 1, 0),          # paint zone 1
    'stripe': ('efp_paint_charcoal', (0.03, 0.032, 0.035), 0.5, 0, 1, 0),       # paint zone 2
    'tower': ('efp_paint_tower', (0.80, 0.13, 0.012), 0.42, 0, 1, 0),           # paint zone 3
    'pod': ('efp_paint_pod', (0.05, 0.055, 0.06), 0.5, 0, 1, 0),
    # The cab's glass and each door's have their own names, so each can crack by itself.
    'glass': ('efp_glass', (0.03, 0.045, 0.05), 0.03, 0, 0.22, 0),
    'glass_l': ('efp_glass_left', (0.03, 0.045, 0.05), 0.03, 0, 0.22, 0),
    'glass_r': ('efp_glass_right', (0.03, 0.045, 0.05), 0.03, 0, 0.22, 0),
    'visor': ('efp_visor', (0.03, 0.045, 0.05), 0.03, 0, 0.22, 0),
    'metal': ('efp_metal', (0.35, 0.36, 0.37), 0.35, 0.9, 1, 0),
    'chrome': ('efp_chrome', (0.7, 0.7, 0.72), 0.12, 1, 1, 0),
    'dark': ('efp_dark_metal', (0.06, 0.06, 0.065), 0.4, 0.6, 1, 0),
    'soot': ('efp_soot', (0.012, 0.011, 0.01), 0.9, 0, 1, 0),
    'rubber': ('efp_tyre', (0.018, 0.018, 0.018), 0.85, 0, 1, 0),
    'seal': ('efp_seal', (0.012, 0.012, 0.013), 0.7, 0, 1, 0),
    'white': ('efp_lettering', (0.85, 0.85, 0.85), 0.4, 0, 1, 0),
    'yellow': ('efp_hazard_yellow', (0.90, 0.52, 0.01), 0.5, 0, 1, 0),
    'blade': ('efp_blade', (0.028, 0.029, 0.031), 0.55, 0, 1, 0),
    'ramp': ('efp_ramp_deck', (0.10, 0.105, 0.11), 0.6, 0.3, 1, 0),
    'blur_f': ('efp_blur_front', (0.05, 0.05, 0.05), 0.6, 0, 0.18, 0),          # unseen in the game until the rotor is up to speed
    'blur_r': ('efp_blur_rear', (0.05, 0.05, 0.05), 0.6, 0, 0.18, 0),
    'lamp': ('efp_lamp', (0.95, 0.93, 0.85), 0.15, 0, 1, 0.6),
    'amber': ('efp_lamp_amber', (0.9, 0.3, 0.01), 0.2, 0, 1, 0.2),
    'nav_red': ('efp_nav_red', (0.8, 0.01, 0.01), 0.2, 0, 1, 1.0),
    'nav_green': ('efp_nav_green', (0.01, 0.6, 0.08), 0.2, 0, 1, 1.0),
    # Inside.
    'cabin': ('efp_cabin_grey', (0.42, 0.42, 0.38), 0.6, 0.1, 1, 0),
    'cabin2': ('efp_cabin_frame', (0.52, 0.52, 0.47), 0.55, 0.2, 1, 0),
    'floor': ('efp_floor', (0.13, 0.135, 0.14), 0.7, 0.2, 1, 0),
    'trim': ('efp_cockpit_trim', (0.05, 0.053, 0.057), 0.7, 0, 1, 0),
    'panel': ('efp_cockpit_panel', (0.085, 0.09, 0.095), 0.6, 0, 1, 0),
    'fabric': ('efp_seat_fabric', (0.07, 0.072, 0.08), 0.95, 0, 1, 0),
    'belt': ('efp_seat_belt', (0.10, 0.10, 0.095), 0.9, 0, 1, 0),
    'dial': ('efp_dials', (0.5, 0.5, 0.5), 0.35, 0, 1, 0),                      # every instrument face, screen and label
    'instr': ('efp_instrument_panel', (0.15, 0.165, 0.18), 0.6, 0.1, 1, 0),
    'face': ('efp_gauge_face', (0.006, 0.006, 0.007), 0.5, 0, 1, 0),
    'mark': ('efp_gauge_mark', (0.85, 0.85, 0.80), 0.5, 0, 1, 0.5),
    'orange': ('efp_gauge_needle', (0.95, 0.25, 0.02), 0.5, 0, 1, 0.6),
    'red': ('efp_red', (0.55, 0.012, 0.01), 0.4, 0, 1, 0),
    'sky': ('efp_gauge_sky', (0.05, 0.25, 0.65), 0.5, 0, 1, 0.5),
    'earth': ('efp_gauge_earth', (0.28, 0.12, 0.03), 0.5, 0, 1, 0.4),
    'screen': ('efp_screen', (0.004, 0.012, 0.008), 0.15, 0, 1, 0.2),
    'map': ('efp_screen_map', (0.03, 0.13, 0.035), 0.2, 0, 1, 0.8),
    'glow': ('efp_screen_green', (0.10, 0.9, 0.25), 0.3, 0, 1, 1.5),
    # Each warning light's lit picture, unseen until the game swaps in the dials' own material.
    **{f'lamp{i}': (f'efp_warning_{i}', (0, 0, 0), 0.6, 0, 0, 0) for i, value in enumerate(LAMPS) if value},
    'light': ('efp_cabin_light', (1.0, 0.86, 0.66), 0.4, 0, 1, 30),
    # Each of the cyclic's places has its own shaft, grip, red and white buttons, unseen until the game swaps in the real
    # ones for the one place that is shown (CYCLICS in make_packhorse_jbeam.py).
    **{f'cyc{k}_{part}': (f'efp_cyclic{k}_{part}', rgb, 0.5, 0, 0, 0) for k in range(CYCLIC_PLACES)
       for part, rgb in (('dark', (0.06, 0.06, 0.065)), ('grip', (0.018, 0.018, 0.018)), ('red', (0.55, 0.012, 0.01)), ('mark', (0.85, 0.85, 0.80)))},
}
# The real material each part of a cyclic place wears while it is shown.
CYCLIC_REAL = {'dark': 'dark', 'grip': 'rubber', 'red': 'red', 'mark': 'mark'}


def textures(key):
    """The pictures a material wears: (colour, normal, roughness, whether the material's colour tints it), or None."""
    if key == 'dial':
        return 'efp_dials.color.png', None, None, False
    if key in PAINTED:
        return ('efp_orange' if key in ('paint', 'tower') else 'efp_charcoal') + '.color.png', None, 'efp_paint_rough.data.png', False
    if key in TILE_OF:
        return f'efp_{TILE_OF[key]}.color.png', f'efp_{TILE_OF[key]}.normal.png', None, True
    return None
