"""Run with Python and bpy 4.2. Export only the aircraft at frame one."""

from pathlib import Path
import json
import bpy
from mathutils import Matrix, Vector

# Each foil starts as a closed mesh. Split and cap it before moving the
# control's local origin onto its hinge. Keep the original world pose.
import bmesh

pivots = {"prop": (0, -4.7, 1.605)}


def cut(mesh, axis, plane):
    pieces = []
    for keep_low in (True, False):
        bm = bmesh.new()
        bm.from_mesh(mesh)
        normal = Vector((0, 0, 0))
        normal[axis] = 1
        result = bmesh.ops.bisect_plane(
            bm,
            geom=list(bm.verts) + list(bm.edges) + list(bm.faces),
            plane_co=normal * plane,
            plane_no=normal,
            clear_inner=not keep_low,
            clear_outer=keep_low,
            dist=1e-6,
        )
        edges = [
            e
            for e in result["geom_cut"]
            if isinstance(e, bmesh.types.BMEdge) and e.is_boundary
        ]
        assert edges
        bmesh.ops.holes_fill(bm, edges=edges)
        assert all(e.is_manifold for e in bm.edges)
        bmesh.ops.recalc_face_normals(bm, faces=list(bm.faces))
        copy = mesh.copy()
        bm.to_mesh(copy)
        bm.free()
        pieces.append(copy)
    return pieces


def hinge(name, mesh, pivot):
    pivots[name] = pivot
    mesh.transform(Matrix.Translation(-Vector(pivot)))
    parts[name] = [mesh]


root = Path(__file__).resolve().parents[2]
out = root / "mod/earth_freight/vehicles/ef_jahash"
bpy.ops.wm.open_mainfile(filepath=str(Path(__file__).with_name("EF-3 Jahash.blend")))
bpy.context.scene.frame_set(1)
graph = bpy.context.evaluated_depsgraph_get()
parts, materials = {}, {}
for obj in list(bpy.context.scene.objects):
    group = obj.users_collection[0].name[:2]
    if group not in ("01", "02", "03", "04", "05", "06", "07") or obj.type not in (
        "MESH",
        "FONT",
        "CURVE",
    ):
        continue
    mesh = bpy.data.meshes.new_from_object(obj.evaluated_get(graph))
    mesh.transform(obj.matrix_world)
    part = "frame"
    if group == "03":
        part = "prop"
        mesh.transform(Matrix.Translation((0, 4.7, -1.605)))
    if group == "04" and obj.name.split(".")[0] in (
        "Tread",
        "Hub",
        "Low pressure tyre",
        "Stud",
    ):
        x = sum(v.co.x for v in mesh.vertices) / len(mesh.vertices)
        part = "L" if x > 0.9 else "R" if x < -0.9 else "N"
    surface = obj.name.split(".")[0]
    if surface in ("High wing", "Horizontal stabiliser", "Ear fin"):
        sign = 1 if sum(v.co.x for v in mesh.vertices) > 0 else -1
        side = "L" if sign == 1 else "R"
        if surface == "High wing":
            mesh, trailing = cut(mesh, 1, 0.92)
            inner, outer = cut(trailing, 0, sign * 4.75)
            if sign < 0:
                inner, outer = outer, inner
            center, inner = cut(inner, 0, sign)
            if sign < 0:
                center, inner = inner, center
            parts.setdefault("frame", []).append(center)
            hinge("flap" + side, inner, (sign * 2.75, 0.92, 2.906))
            hinge("ail" + side, outer, (sign * 5.88, 0.92, 2.962))
        elif surface == "Horizontal stabiliser":
            mesh, trailing = cut(mesh, 1, 6.98)
            hinge("elev" + side, trailing, (sign * 0.96, 6.98, 2.491))
        else:
            mesh, trailing = cut(mesh, 1, 7.055)
            hinge("rud" + side, trailing, (sign * 1.925, 7.055, 2.9))
    parts.setdefault(part, []).append(mesh)
    for mat in mesh.materials:
        if mat.name.startswith("efj_"):
            continue
        glass = mat.name == "Smoked glazing"
        name = "efj_" + mat.name.lower().replace(" ", "_").replace(".", "_")
        mat.name = name
        p = mat.node_tree.nodes["Principled BSDF"].inputs
        color = list(mat.diffuse_color)
        color[3] = 0.21 if glass else 1
        stage = dict(
            baseColorFactor=color,
            metallicFactor=p["Metallic"].default_value,
            roughnessFactor=p["Roughness"].default_value,
        )
        materials[name] = dict(
            name=name,
            mapTo=name,
            version=1.5,
            activeLayers=1,
            Stages=[stage],
            doubleSided=True,
            **{"class": "Material"}
        )
        if glass:
            # Use the Waler window shader so the driver can see through the pane.
            materials[name].pop("version")
            materials[name].pop("activeLayers")
            materials[name].update(
                Stages=[dict(diffuseColor=color), {}, {}, {}],
                translucent=True,
                translucentZWrite=False,
                translucentBlendOp="LerpAlpha",
            )

for obj in list(bpy.data.objects):
    bpy.data.objects.remove(obj, do_unlink=True)
for name, meshes in parts.items():
    bpy.ops.object.select_all(action="DESELECT")
    for mesh in meshes:
        obj = bpy.data.objects.new("piece", mesh)
        bpy.context.scene.collection.objects.link(obj)
        obj.select_set(True)
    bpy.context.view_layer.objects.active = obj
    if len(meshes) > 1:
        bpy.ops.object.join()
    obj.name = obj.data.name = "efj_" + name
    if name in pivots:
        obj.location = pivots[name]
    print(name, len(obj.data.vertices))
assert set(parts) == {"frame", "L", "R", "N"} | set(pivots)
(out / "main.materials.json").write_text(json.dumps(materials, indent=2) + "\n")
bpy.ops.object.select_all(action="SELECT")
bpy.ops.wm.collada_export(
    filepath=str(out / "ef_jahash.dae"),
    apply_modifiers=True,
    triangulate=True,
    use_object_instantiation=False,
    export_global_forward_selection="Y",
    export_global_up_selection="Z",
)
