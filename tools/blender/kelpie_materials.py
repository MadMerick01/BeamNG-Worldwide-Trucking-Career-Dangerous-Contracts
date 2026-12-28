"""The EF-5 Kelpie's game materials, for make_kelpie_jbeam.py's main.materials.json. Their names are the ones the model
(build_kelpie.py) puts on its faces.
"""
# Each game material: (colour 0 to 1 in linear light, roughness, metallic, see-through 0 to 1,
# lit). The procedural grime and plate patterns of the pictures are left out of this first version.
# Painted Manly-ferry green over red antifouling (MadMerick, 27 Dec: "we have a lot of orange vehicles now").
# The bridge screens show pictures (kelpie_screens.py): make_kelpie_jbeam.py writes their materials apart.
SCREENS = ('radar', 'chart', 'engines', 'conning', 'alarms', 'keys')
COLOURS = {
    'efk_hull_red': ((0.30, 0.035, 0.025), 0.6, 0.0, 1, 0), 'efk_hull_boot': ((0.03, 0.032, 0.035), 0.5, 0.0, 1, 0),
    'efk_hull_green': ((0.012, 0.13, 0.05), 0.45, 0.0, 1, 0), 'efk_hull_sheer': ((0.03, 0.032, 0.035), 0.5, 0.0, 1, 0),
    'efk_green': ((0.012, 0.13, 0.05), 0.42, 0.0, 1, 0), 'efk_charcoal': ((0.03, 0.032, 0.035), 0.5, 0.0, 1, 0),
    'efk_white': ((0.82, 0.82, 0.8), 0.45, 0.0, 1, 0), 'efk_roofgrey': ((0.42, 0.43, 0.43), 0.55, 0.0, 1, 0),
    'efk_deck': ((0.13, 0.135, 0.14), 0.75, 0.3, 1, 0), 'efk_grate': ((0.09, 0.09, 0.095), 0.7, 0.4, 1, 0),
    'efk_steel': ((0.32, 0.33, 0.34), 0.38, 0.85, 1, 0), 'efk_dark': ((0.05, 0.05, 0.055), 0.45, 0.6, 1, 0),
    'efk_chrome': ((0.75, 0.75, 0.77), 0.1, 1.0, 1, 0), 'efk_rubber': ((0.016, 0.016, 0.016), 0.88, 0.0, 1, 0),
    'efk_soot': ((0.01, 0.009, 0.008), 0.95, 0.0, 1, 0), 'efk_yellow': ((0.85, 0.52, 0.01), 0.5, 0.0, 1, 0),
    'efk_letters': ((0.88, 0.88, 0.86), 0.4, 0.0, 1, 0), 'efk_hazard': ((0.85, 0.5, 0.01), 0.5, 0.0, 1, 0),
    # The windows: a light grey-blue tint like the Jahash's and the Waler's (MadMerick, 28 Dec: the pale glass looked
    # milky from the wheel). One-sided, so through a pane you look through one face of it, not four.
    'efk_glass': ((0.03, 0.045, 0.05), 0.02, 0.0, 0.22, 0), 'efk_darkglass': ((0.008, 0.012, 0.014), 0.04, 0.0, 1, 0),
    'efk_nav_red': ((0.9, 0.02, 0.01), 0.2, 0.0, 1, 1), 'efk_nav_green': ((0.02, 0.8, 0.1), 0.2, 0.0, 1, 1),
    'efk_lamp': ((1.0, 0.95, 0.85), 0.2, 0.0, 1, 1), 'efk_lamp_off': ((0.85, 0.85, 0.8), 0.1, 0.3, 1, 0),
    'efk_red': ((0.5, 0.01, 0.01), 0.4, 0.0, 1, 0), 'efk_interior': ((0.55, 0.56, 0.54), 0.6, 0.0, 1, 0),
    'efk_panel': ((0.11, 0.115, 0.12), 0.55, 0.0, 1, 0), 'efk_fabric': ((0.06, 0.062, 0.07), 0.95, 0.0, 1, 0),
    'efk_screen_glow': ((1.0, 0.55, 0.1), 0.3, 0.0, 1, 1),
    'efk_ceiling_light': ((1.0, 0.93, 0.8), 0.3, 0.0, 1, 1), 'efk_wood': ((0.25, 0.14, 0.06), 0.8, 0.0, 1, 0),
    'efk_engine': ((0.06, 0.085, 0.085), 0.45, 0.3, 1, 0),
    'efk_seam': ((0.018, 0.055, 0.028), 0.72, 0.15, 1, 0), 'efk_hose': ((0.16, 0.018, 0.012), 0.78, 0.0, 1, 0),
}
