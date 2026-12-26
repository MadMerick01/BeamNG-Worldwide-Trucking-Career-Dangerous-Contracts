"""The game does not draw a face from behind, and Blender's pictures hide it when one points the wrong way. These checks look
at MadMerick's aircraft the way the game does: every needle must face the pilots, and the Jahash's cabin must have walls."""
import re
import unittest
from pathlib import Path

VEHICLES = Path(__file__).resolve().parents[1] / 'mod' / 'earth_freight' / 'vehicles'


def meshes(name):
    """Each mesh of a model file as a list of triangles, in the mesh's own coordinates."""
    text = (VEHICLES / name / (name + '.dae')).read_text(encoding='utf-8')
    out = {}
    for mesh, body in re.findall(r'<geometry id="([^"]+)-mesh"(.*?)</geometry>', text, re.S):
        n = [float(v) for v in re.search(r'-positions-array"[^>]*>([^<]*)', body)[1].split()]
        points, out[mesh] = list(zip(n[::3], n[1::3], n[2::3])), []
        for part in re.findall(r'<triangles.*?</triangles>', body, re.S):
            step = len(set(re.findall(r'offset="(\d+)"', part)))
            at = [int(v) for v in re.search(r'<p>([^<]*)', part)[1].split()][::step]
            out[mesh] += [tuple(points[i] for i in at[k:k + 3]) for k in range(0, len(at), 3)]
    return out


def less(a, b):
    return a[0] - b[0], a[1] - b[1], a[2] - b[2]


def cross(a, b):
    return a[1] * b[2] - a[2] * b[1], a[2] * b[0] - a[0] * b[2], a[0] * b[1] - a[1] * b[0]


def dot(a, b):
    return a[0] * b[0] + a[1] * b[1] + a[2] * b[2]


def first_seen(triangles, eye, way):
    """How far off the first face is that can be seen from eye, looking along way, or None."""
    best = None
    for a, b, c in triangles:
        ab, ac = less(b, a), less(c, a)
        h = cross(way, ac)
        facing = dot(ab, h)
        if facing <= 1e-12:
            continue
        s = less(eye, a)
        q = cross(s, ab)
        u, v, t = dot(s, h) / facing, dot(way, q) / facing, dot(ac, q) / facing
        if u >= 0 and v >= 0 and u + v <= 1 and t > 0 and (best is None or t < best):
            best = t
    return best


class Faces(unittest.TestCase):
    def test_needles_face_the_pilots(self):
        for name in ('ef_jahash', 'ef_packhorse', 'ef_rocket'):
            needles = {k: v for k, v in meshes(name).items() if '_needle_' in k}
            self.assertGreater(len(needles), 15)
            for mesh, triangles in needles.items():
                area = sum(max(0, cross(less(b, a), less(c, a))[1]) for a, b, c in triangles)
                self.assertGreater(area, 5e-5, mesh + ' faces the pilots')

    def test_the_jahash_cabin_has_walls(self):
        body = meshes('ef_jahash')['efj_body']
        for y in (-0.4, 0.6, 1.9, 2.6, 3.4):
            for way in ((1, 0, 0), (-1, 0, 0), (0, 0, 1), (0, 0, -1)):
                far = first_seen(body, (0.03, y, 1.71), way)
                self.assertTrue(far is not None and far < 1.2, f'a wall is seen at y {y} looking {way}: {far}')


if __name__ == '__main__':
    unittest.main()
