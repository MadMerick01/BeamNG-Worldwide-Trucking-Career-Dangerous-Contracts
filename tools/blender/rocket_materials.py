"""The EF-4 test rocket's materials, for its Blender model and for the game (make_rocket_jbeam.py writes main.materials.json).

name: rgb (linear), rough, metal, map = its picture in ef_rocket/textures, size = metres one picture covers.
"""
P = {'map': 'efr_paint', 'size': (4, 4)}
# The flames, one shown at a time: its set and its power. Near the ground five lengths, then two that spread in thin air and
# two huge pale ones in space (efRocketFlight.lua, flameFor).
FLAMES = (('low', .1), ('low', .35), ('low', .6), ('low', .8), ('low', 1), ('high', .5), ('high', 1), ('space', .5), ('space', 1))


def _m(rgb, rough, metal=0.0, **more):
    return {'rgb': rgb, 'rough': rough, 'metal': metal, 'size': (4, 4), **more}


MATERIALS = {
    'orange': _m((.72, .13, .015), .36, **P), 'cream': _m((.78, .74, .64), .42, **P), 'charcoal': _m((.022, .028, .038), .45, **P),
    'tiles': _m((.02, .02, .023), .65, map='efr_tiles', size=(3.36, 2.88)),
    'steel': _m((.55, .55, .56), .3, 1.0), 'soot': _m((.06, .055, .05), .45, .9), 'pad': _m((.02, .02, .02), .8),
    'line': _m((.015, .013, .012), .7), 'white': _m((.85, .84, .8), .45), 'yellow': _m((.85, .5, .02), .45),
    'glass': _m((.01, .016, .024), .05), 'window': _m((.05, .07, .08), .05, alpha=.16),
    'lining': _m((.34, .33, .3), .7, **P), 'seat': _m((.09, .06, .04), .8),
    'red': _m((1, .05, .03), .4, glow=True), 'green': _m((.05, 1, .2), .4, glow=True), 'mark': _m((.95, .93, .85), .5, glow=True),
    'dials': _m((1, 1, 1), .5, map='efr_dials', lit=1),
    # The cockpit round the dials: its panels, the words printed on them, the seats and the cabin's lights.
    'panel': _m((.06, .065, .07), .5, .3), 'button': _m((.012, .012, .014), .6), 'labels': _m((1, 1, 1), .55, map='efr_dials'),
    'fabric': _m((.025, .035, .06), .9), 'shell': _m((.62, .62, .6), .35), 'strap': _m((.55, .16, .02), .8),
    'bag': _m((.5, .48, .42), .9), 'redpaint': _m((.5, .03, .02), .4), 'light': _m((1, .95, .85), .4, glow=True),
    **{f'lamp{i}': _m((1, 1, 1), .5, map='efr_dials', lit=.12) for i in range(7)},      # dark until glowMap lights one
    'flame': _m((1, 1, 1), 1, map='efr_flame', burn=True),
    'plasma': _m((1, 1, 1), 1, map='efr_plasma', air=True),
}
