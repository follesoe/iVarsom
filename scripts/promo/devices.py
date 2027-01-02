"""Generic device models for the promo video, built from scratch in Blender.

Sizes are in centimeters. A device faces +Z with its top towards +Y, and its origin is the middle
of its screen. Every model returns an empty to move, and its screens by name.
"""
import math

import bmesh
import bpy
import numpy as np


def rounded(width, height, radius, steps=32, power=2.35):
    """The outline of a rectangle with round corners, from the top right, counterclockwise.

    `radius` is one number, or one per corner in that order. With power 2 the corners are circles; Apple's are a
    little squarer.
    """
    radii = radius if isinstance(radius, tuple) else (radius,) * 4
    points = []
    for (cx, cy, start), r in zip(((1, 1, 0), (-1, 1, 90), (-1, -1, 180), (1, -1, 270)), radii):
        r = max(r, 0.004)
        for step in range(steps + 1):
            angle = math.radians(start + 90 * step / steps)
            c, s = math.cos(angle), math.sin(angle)
            k = 1 / (abs(c) ** power + abs(s) ** power) ** (1 / power)
            points.append((cx * (width / 2 - r) + r * c * k, cy * (height / 2 - r) + r * s * k))
    return points


def material(name, color, metallic=0.0, roughness=0.4, shine=0.5):
    found = bpy.data.materials.get(name)
    if found:
        return found
    made = bpy.data.materials.new(name)
    made.use_nodes = True
    shader = made.node_tree.nodes["Principled BSDF"]
    shader.inputs["Base Color"].default_value = (*color, 1)
    shader.inputs["Metallic"].default_value = metallic
    shader.inputs["Roughness"].default_value = roughness
    shader.inputs["Specular IOR Level"].default_value = shine
    return made


def add(name, data, parent, location=(0, 0, 0), rotation=(0, 0, 0), look=None):
    item = bpy.data.objects.new(name, data)
    bpy.context.scene.collection.objects.link(item)
    item.parent, item.location, item.rotation_euler = parent, location, rotation
    if look:
        data.materials.append(look)
    return item


def slab(name, parent, outline, depth, bevel, look, location=(0, 0, 0), rotation=(0, 0, 0)):
    """A plate with the given outline and soft edges. Its middle is at z = 0."""
    curve = bpy.data.curves.new(name, "CURVE")
    curve.dimensions, curve.fill_mode = "2D", "BOTH"
    curve.bevel_depth, curve.bevel_resolution, curve.offset = bevel, 5, -bevel
    curve.extrude = max(depth / 2 - bevel, 0)
    line = curve.splines.new("POLY")
    line.points.add(len(outline) - 1)
    for point, (x, y) in zip(line.points, outline):
        point.co = (x, y, 0, 1)
    line.use_cyclic_u = True
    item = add(name, curve, parent, location, rotation, look)
    return item


class Screen:
    """A lit picture. `show` takes one file, or two and how much of the second one to mix in."""

    def __init__(self, name, parent, width, height, radius, z, part=(0, 1), x=0, y=0, cut=None):
        outline = rounded(width, height, radius)
        if cut == "right":  # the left half of a folding display: straight where the halves meet
            outline = [(width / 2, height / 2)] + [p for p in outline if p[0] < width / 2 - radius] + [(width / 2, -height / 2)]
        elif cut == "left":
            right = [p for p in outline if p[0] > -width / 2 + radius]
            turn = len([p for p in right if p[1] > 0])
            outline = right[turn:] + right[:turn] + [(-width / 2, height / 2), (-width / 2, -height / 2)]
        mesh = bpy.data.meshes.new(name)
        mesh.from_pydata([(a, b, 0) for a, b in outline], [], [list(range(len(outline)))])
        uv = mesh.uv_layers.new()
        for loop in mesh.loops:
            a, b = outline[loop.vertex_index]
            uv.data[loop.index].uv = (part[0] + (a / width + 0.5) * (part[1] - part[0]), b / height + 0.5)
        look = bpy.data.materials.new(name)
        look.use_nodes = True
        nodes, links = look.node_tree.nodes, look.node_tree.links
        nodes.clear()
        self.images = [nodes.new("ShaderNodeTexImage") for _ in range(2)]
        self.mix = nodes.new("ShaderNodeMix")
        self.mix.data_type = "RGBA"
        light, output = nodes.new("ShaderNodeEmission"), nodes.new("ShaderNodeOutputMaterial")
        for image, socket in zip(self.images, (6, 7)):
            image.extension = "EXTEND"
            links.new(image.outputs["Color"], self.mix.inputs[socket])
        links.new(self.mix.outputs[2], light.inputs["Color"])
        links.new(light.outputs[0], output.inputs["Surface"])
        self.files = [None, None]
        self.item = add(name, mesh, parent, (x, y, z), look=look)

    def show(self, first, second=None, amount=0.0):
        for index, file in enumerate((first, second or first)):
            if self.files[index] != file:
                old = self.images[index].image
                self.images[index].image = bpy.data.images.load(str(file), check_existing=False)
                self.files[index] = file
                if old and old.users == 0:
                    bpy.data.images.remove(old)
        self.mix.inputs[0].default_value = amount


def empty(name, parent=None):
    item = bpy.data.objects.new(name, None)
    bpy.context.scene.collection.objects.link(item)
    item.parent = parent
    return item


def titanium(name, color, roughness=0.40):
    """Blasted metal: a fine grain breaks up the reflections."""
    found = bpy.data.materials.get(name)
    if found:
        return found
    look = material(name, color, metallic=1.0, roughness=roughness)
    nodes, links = look.node_tree.nodes, look.node_tree.links
    where, grain, bump = nodes.new("ShaderNodeTexCoord"), nodes.new("ShaderNodeTexNoise"), nodes.new("ShaderNodeBump")
    grain.inputs["Scale"].default_value, grain.inputs["Detail"].default_value = 55, 3
    bump.inputs["Strength"].default_value, bump.inputs["Distance"].default_value = 0.10, 0.01
    links.new(where.outputs["Object"], grain.inputs["Vector"])
    links.new(grain.outputs["Fac"], bump.inputs["Height"])
    links.new(bump.outputs["Normal"], nodes["Principled BSDF"].inputs["Normal"])
    return look


def loft(name, parent, rings, look, closed=False, caps=True, sharp=35, location=(0, 0, 0), rotation=(0, 0, 0)):
    """A surface through rings with the same number of points each."""
    count = len(rings[0])
    vertices = [tuple(point) for ring in rings for point in ring]
    faces = []
    for r in range(len(rings) if closed else len(rings) - 1):
        for c in range(count):
            here, there = r * count, (r + 1) % len(rings) * count
            faces.append([here + c, here + (c + 1) % count, there + (c + 1) % count, there + c])
    if caps and not closed:
        faces += [list(range(count))[::-1], [(len(rings) - 1) * count + c for c in range(count)]]
    mesh = bpy.data.meshes.new(name)
    mesh.from_pydata(vertices, [], faces)
    work = bmesh.new()
    work.from_mesh(mesh)
    bmesh.ops.recalc_face_normals(work, faces=work.faces)
    for face in work.faces:
        face.smooth = True
    for edge in work.edges:
        edge.smooth = len(edge.link_faces) == 2 and edge.calc_face_angle() < math.radians(sharp)
    work.to_mesh(mesh)
    work.free()
    return add(name, mesh, parent, location, rotation, look)


def through(points, steps=14):
    """A soft curve through points (Catmull-Rom), with its ends left out."""
    points, curve = [np.array(p, float) for p in points], []
    for a, b, c, d in zip(points, points[1:], points[2:], points[3:]):
        for step in range(steps):
            t = step / steps
            curve.append(0.5 * (2 * b + (c - a) * t + (2 * a - 5 * b + 4 * c - d) * t ** 2 + (3 * b - a - 3 * c + d) * t ** 3))
    return curve + [points[-2]]


def glass_look():
    """Black glass. It hardly reflects, so that the picture and its edge look like one surface."""
    return material("glass", (0, 0, 0), roughness=0.06, shine=0.08)


def gap_look():
    return material("gap", (0.003, 0.003, 0.004), roughness=0.8, shine=0.1)


def side(depth, inset, power=4.0, steps=20):
    """The side of a flat device from back to front, as (inset, z): straight in the middle and round at both edges."""
    shape = []
    for a in np.linspace(-math.pi / 2, math.pi / 2, steps):
        s, c = math.sin(a), max(math.cos(a), 0)
        shape.append((inset * (1 - c ** (2 / power)), -depth / 2 + depth / 2 * math.copysign(abs(s) ** (2 / power), s)))
    return shape


def body(name, parent, width, height, radius, shape, look, x=0, y=0, caps=True, sharp=40):
    """A device of this size. `shape` tells how far in the surface is at each depth."""
    def corners(inset):
        return tuple(max(r - inset, 0.01) for r in radius) if isinstance(radius, tuple) else radius - inset
    rings = [[(a + x, b + y, z) for a, b in rounded(width - 2 * inset, height - 2 * inset, corners(inset))] for inset, z in shape]
    return loft(name, parent, rings, look, caps=caps, sharp=sharp)


def front(name, parent, width, height, radius, inset, x=0, y=0, top=0.014):
    """The glass, a hair above the frame and with a soft edge, in a thin dark joint."""
    body(f"{name} joint", parent, width, height, radius, [(inset - 0.012, -0.05), (inset - 0.012, 0.003), (inset + 0.02, 0.003)], gap_look(), x, y)
    shape = [(inset, -0.05), (inset, top - 0.014), (inset + 0.006, top - 0.005), (inset + 0.018, top - 0.001), (inset + 0.04, top)]
    body(f"{name} glass", parent, width, height, radius, shape, glass_look(), x, y)


def button(name, parent, look, at, face, length, wide, out=0.035):
    """A pill on the side of a device, in a dark joint. `at` is the point on the surface."""
    flat = face == "top"
    for part, more, reach, finish in (("joint", 0.05, 0.002, gap_look()), ("button", 0, out, look)):
        long, thin = length + more, wide + more
        outline = rounded(long, thin, min(long, thin) / 2 - 0.001, 10, 2) if flat else rounded(thin, long, min(long, thin) / 2 - 0.001, 10, 2)
        way = {"right": (1, 0), "left": (-1, 0), "top": (0, 1)}[face]
        place = (at[0] + way[0] * (reach - 0.1), at[1] + way[1] * (reach - 0.1), at[2])
        slab(f"{name} {part}", parent, outline, 0.2, min(0.018, reach / 2) if reach > 0.01 else 0.0, finish, place,
             (math.pi / 2, 0, 0) if flat else (0, math.pi / 2, 0))


def disc(name, parent, x, y, z, radius, look):
    return slab(name, parent, rounded(radius * 2, radius * 2, radius - 0.0005, 24, 2), 0.004, 0.0, look, (x, y, z))


def camera(name, parent, x, y, z, radius):
    """A small front camera: dark glass with a lens in it."""
    disc(f"{name} lens", parent, x, y, z, radius, material("lens", (0.005, 0.005, 0.010), roughness=0.2, shine=0.1))
    disc(f"{name} pupil", parent, x, y, z + 0.004, radius * 0.42, material("pupil", (0.008, 0.012, 0.045), roughness=0.1, shine=0.2))


def antenna(name, parent, x, y, shape, upright=True):
    """A plastic strip across the frame, as round as its side. x and y are the outermost point."""
    vertices = []
    for inset, z in shape[2:-2]:
        for along in (-0.055, 0.055):
            at = (x - math.copysign(inset - 0.008, x), y + along) if upright else (x + along, y - math.copysign(inset - 0.008, y))
            vertices.append((*at, z))
    mesh = bpy.data.meshes.new(name)
    mesh.from_pydata(vertices, [], [[i, i + 1, i + 3, i + 2] for i in range(0, len(vertices) - 2, 2)])
    for face in mesh.polygons:
        face.use_smooth = True
    add(name, mesh, parent, look=material("plastic", (0.38, 0.38, 0.38), roughness=0.5))


def iphone(name):
    root = empty(name)
    metal = titanium("iphone metal", (0.70, 0.71, 0.73), 0.30)
    width, height, depth = 7.78, 16.34, 0.87
    edge = side(depth, 0.125, 3.4)
    body(f"{name} frame", root, width, height, 1.57, edge, metal)
    front(name, root, width, height, 1.57, 0.125)
    screen = Screen(f"{name} screen", root, 7.27, 15.80, 1.30, 0.045)
    black = material("black", (0, 0, 0), roughness=1, shine=0)
    slab(f"{name} island", root, rounded(1.62, 0.60, 0.299, 24, 2), 0.004, 0.0, black, (0, 7.90 - 0.535, 0.060))
    camera(f"{name} camera", root, 0.50, 7.90 - 0.535, 0.066, 0.115)
    slab(f"{name} speaker", root, rounded(1.9, 0.045, 0.02, 6), 0.004, 0.0, material("mesh", (0.035, 0.035, 0.04), roughness=0.8), (0, height / 2 - 0.185, 0.018))
    for face, y, length in (("left", 4.42, 0.72), ("left", 2.89, 1.20), ("left", 1.34, 1.20), ("right", 2.12, 1.90)):
        button(f"{name} {face} {y}", root, metal, (width / 2 * (1 if face == "right" else -1), y, -depth / 2), face, length, 0.34)
    button(f"{name} shutter", root, metal, (width / 2, -2.95, -depth / 2), "right", 1.75, 0.38, 0.004)
    for x in (-1, 1):
        for y in (6.45, -6.45):
            antenna(f"{name} antenna", root, x * width / 2, y, edge)
    return root, {"main": screen}


def ipad(name):
    root = empty(name)
    metal = titanium("ipad metal", (0.74, 0.75, 0.77), 0.36)
    width, height, depth = 28.16, 21.55, 0.51
    body(f"{name} frame", root, width, height, 1.85, side(depth, 0.075, 6.0), metal)
    front(name, root, width, height, 1.85, 0.075)
    camera(f"{name} camera", root, 0, height / 2 - 0.43, 0.018, 0.13)
    for x, length in ((-11.35, 1.25), (-9.95, 1.25)):
        button(f"{name} volume {x}", root, metal, (x, height / 2, -depth / 2), "top", length, 0.24)
    button(f"{name} power", root, metal, (-width / 2, 8.5, -depth / 2), "left", 1.35, 0.26)
    return root, {"main": Screen(f"{name} screen", root, 26.48, 19.86, 0.72, 0.05)}


def duo(name):
    """A phone that opens like a book. `fold` turns its halves. The outer display is on the left half.

    The back of the right half is plain: the video never shows it.
    """
    root, screens = empty(name), {}
    metal = titanium("duo metal", (0.80, 0.775, 0.725), 0.26)
    half, height, depth, pivot, large, small = 8.23, 11.78, 0.52, 0.03, 1.55, 0.14
    edge = side(depth, 0.085, 3.6)
    for at, cut, part in ((-1, "right", (0, 0.5)), (1, "left", (0.5, 1))):
        hinge = empty(f"{name} hinge {at}", root)
        hinge.location = (0, 0, pivot)
        plate = empty(f"{name} plate {at}", hinge)
        plate.location = (0, 0, -pivot)
        radii = (large, small, small, large) if at > 0 else (small, large, large, small)
        body(f"{name} frame {at}", plate, half, height, radii, edge, metal, at * half / 2)
        # The inner glass goes all the way to the hinge.
        flat = (large - 0.09, 0.01, 0.01, large - 0.09) if at > 0 else (0.01, large - 0.09, large - 0.09, 0.01)
        body(f"{name} glass {at}", plate, half - 0.09, height - 0.18, flat, [(0, -0.03), (0, 0.006), (0.01, 0.014)], glass_look(), at * (half - 0.09) / 2)
        screens[part] = Screen(f"{name} screen {at}", plate, 7.895, 11.10, 1.0, 0.045, part, at * 7.895 / 2, cut=cut)
        for y in (-1, 1):
            antenna(f"{name} antenna", plate, at * 6.4, y * height / 2, edge, upright=False)
        antenna(f"{name} antenna", plate, at * half, -4.3, edge)
        if at > 0:
            for x in (4.25, 5.6):
                button(f"{name} volume {x}", plate, metal, (x, height / 2, -depth / 2), "top", 1.05, 0.24)
            button(f"{name} power", plate, metal, (half, 1.58, -depth / 2), "right", 1.75, 0.24)
        else:
            cover = empty(f"{name} cover", plate)
            cover.location, cover.rotation_euler = (-half / 2, 0, -depth), (0, math.pi, 0)
            front(f"{name} cover", cover, half, height, (large, small, small, large), 0.085)
            screens["outer"] = Screen(f"{name} outer", cover, 7.71, 11.22, (1.08, 0.085, 0.085, 1.08), 0.045)
            disc(f"{name} hole", cover, 3.075, 4.82, 0.060, 0.30, material("black", (0, 0, 0), roughness=1, shine=0))
            camera(f"{name} camera", cover, 3.075, 4.82, 0.066, 0.155)
    spine = empty(f"{name} spine", root)
    body(f"{name} spine cover", spine, 1.0, height - 0.16, 0.20, side(0.34, 0.15, 2.4), metal)
    fold(name, 6, 6)
    return root, screens


def fold(name, left, right):
    """Turn the halves of a Duo towards the viewer, in degrees. 180 and 0 is closed, with the outer display in front."""
    find = bpy.data.objects
    find[f"{name} hinge -1"].rotation_euler[1] = math.radians(left)
    find[f"{name} hinge 1"].rotation_euler[1] = -math.radians(right)
    # The spine turns half as much, and comes out at the side of a closed phone.
    turn, closed = math.radians(left - right) / 2, min(max((left + right) / 180, 0), 1)
    out = 0.56 + (0.17 - 0.56) * closed
    spine = find[f"{name} spine"]
    spine.rotation_euler[1] = turn
    spine.location = (-math.sin(turn) * out, 0, 0.03 * closed - math.cos(turn) * out)
    for part in spine.children:
        part.location[2] = 0.34


def guard(name, parent, outline, look):
    """The part that protects the crown. Its outer side is rounded from front to back, like the case."""
    half, rings = 0.42, []
    inner = [(x, y) for x, y in outline]
    for angle in np.linspace(-math.pi / 2, math.pi / 2, 17):
        # A flat outer side with large round edges.
        up, soft = math.sin(angle), math.cos(angle) ** 0.5 if math.cos(angle) > 0 else 0
        pull = 0.15 * (1 - soft)
        rings.append([(x - pull * max(min((x - 1.6) / 0.5, 1), 0), y * (1 - 0.03 * (1 - soft)), -0.68 + half * up) for x, y in inner])
    return loft(name, parent, rings, look, sharp=40)


def watch(name):
    """An outdoor watch of 49 mm, in natural titanium with a strap in waves."""
    root = empty(name)
    case = titanium("watch case", (0.64, 0.585, 0.52), 0.42)
    rim = titanium("watch rim", (0.90, 0.835, 0.755), 0.46)
    polish = material("watch polish", (0.86, 0.82, 0.77), metallic=1.0, roughness=0.16)
    width, height, corner = 4.2, 4.9, 1.6

    def ring(inset, z):
        return [(x, y, z) for x, y in rounded(width - 2 * inset, height - 2 * inset, corner - inset, 40)]

    # The case: the back, straight sides, a round shoulder, and the flat rim around the glass.
    shoulder = [(0.155 * (1 - math.cos(a)), -0.40 + 0.28 * math.sin(a)) for a in np.linspace(0, math.pi / 2 * 0.96, 10)]
    belly = [(0.42 * (1 - math.sin(a)), -1.02 - 0.20 * math.cos(a)) for a in np.linspace(0, math.pi / 2, 9)]
    loft(f"{name} case", root, [ring(i, z) for i, z in belly + shoulder + [(0.17, -0.12), (0.17, -0.2)]], case)
    loft(f"{name} edge", root, [ring(i, z) for i, z in ((0.155, -0.16), (0.155, -0.022), (0.163, -0.008), (0.172, 0.0), (0.18, 0.0))], polish, caps=False)
    loft(f"{name} rim", root, [ring(i, z) for i, z in ((0.172, -0.1), (0.172, 0.0), (0.262, 0.0), (0.275, -0.012), (0.275, -0.1))], rim, caps=False)
    loft(f"{name} glass", root, [ring(i, z) for i, z in ((0.277, -0.1), (0.277, -0.012), (0.290, 0.0))], glass_look())
    screen = Screen(f"{name} screen", root, 3.29, 4.01, 1.01, 0.035)
    slab(f"{name} back", root, rounded(3.1, 3.1, 1.549, 32, 2), 0.16, 0.06, glass_look(), (0, 0, -1.24))

    # The guard on the right, with a notch for the crown.
    outline = through([(1.2, 2.2), (1.62, 2.02), (1.90, 1.66), (1.99, 1.47), (2.10, 1.385), (2.19, 1.375), (2.232, 1.34), (2.235, 1.25),
                       (2.235, 1.12), (2.222, 1.055), (2.16, 1.04), (2.06, 1.035), (1.985, 0.98), (1.955, 0.84), (1.95, 0.63), (1.955, 0.42),
                       (1.985, 0.28), (2.06, 0.225), (2.16, 0.22), (2.222, 0.205), (2.235, 0.14), (2.235, -0.2), (2.235, -0.7), (2.235, -1.25),
                       (2.232, -1.36), (2.19, -1.395), (2.10, -1.405), (1.99, -1.49), (1.90, -1.68), (1.62, -2.04), (1.2, -2.2)], 6)
    outline = [(x, y) for x, y in outline] + [(1.0, -1.8), (1.0, 1.8)]
    guard(f"{name} guard", root, outline, case)
    # The crown turns around X: rounded at both ends, with coarse teeth.
    teeth, around, rings = 28, 28 * 12, []
    for x, radius, deep in ((1.93, 0.30, 0), (1.94, 0.355, 0), (1.965, 0.385, 0.3), (1.995, 0.402, 1), (2.06, 0.408, 1), (2.20, 0.408, 1),
                            (2.262, 0.402, 1), (2.29, 0.388, 0.5), (2.305, 0.365, 0), (2.31, 0.34, 0), (2.312, 0.30, 0), (2.300, 0.285, 0), (2.300, 0.2, 0)):
        points = []
        for step in range(around):
            angle = 2 * math.pi * step / around
            tooth = 0.5 + 0.5 * math.cos(angle * teeth)
            r = radius - deep * 0.030 * (1 - min(tooth * 1.9, 1) ** 0.7)
            points.append((x, r * math.cos(angle), r * math.sin(angle)))
        rings.append(points)
    loft(f"{name} crown", root, rings, titanium("watch crown", (0.60, 0.55, 0.49), 0.30), sharp=60, location=(0, 0.63, -0.66))

    button(f"{name} button", root, case, (2.235, -0.74, -0.66), "right", 1.05, 0.35, 0.042)
    button(f"{name} action", root, material("action", (0.95, 0.19, 0.008), metallic=0.2, roughness=0.45), (-2.1, -0.42, -0.66), "left", 1.35, 0.35, 0.028)
    for index in range(3):
        slab(f"{name} speaker", root, rounded(0.44, 0.12, 0.058, 8, 2), 0.1, 0.0, gap_look(), (-2.1 + 0.048, 1.03 - index * 0.20, -0.66), (0, math.pi / 2, 0))

    # The strap, closed as on a wrist. Its outside goes in waves, and it gets wider where it meets the case.
    path = through([(1.2, 0.35), (2.05, -0.60), (2.66, -0.98), (3.10, -1.72), (3.22, -2.75), (2.72, -4.0), (1.55, -4.92), (0, -5.2),
                    (-1.55, -4.92), (-2.72, -4.0), (-3.22, -2.75), (-3.10, -1.72), (-2.66, -0.98), (-2.05, -0.60), (-1.2, 0.35)], 24)
    path = np.array(path)
    along = np.concatenate([[0], np.cumsum(np.linalg.norm(np.diff(path, axis=0), axis=1))])
    even = np.linspace(0, along[-1], 420)
    path = np.stack([np.interp(even, along, path[:, i]) for i in range(2)], 1)
    tangent = np.gradient(path, axis=0)
    tangent /= np.linalg.norm(tangent, axis=1)[:, None]
    normal = np.stack([-tangent[:, 1], tangent[:, 0]], 1)
    normal *= np.sign((normal * (path - np.array([0, -2.6]))).sum(1))[:, None]
    rings = []
    for (y, z), (ny, nz), s in zip(path, normal, even):
        near = min(s, even[-1] - s)
        flare = np.clip((near - 0.10) / 0.85, 0, 1)
        half = 1.60 - 0.44 * (flare * (2 - flare)) ** 0.9
        wave = np.clip((near - 0.45) / 0.35, 0, 1) * 0.5 * (1 - math.cos(2 * math.pi * (near - 0.45) / 0.56))
        top, low, edge = 0.20 - 0.085 * wave, -0.16 + 0.05 * wave, 0.11
        section = [(half, low + edge), (half, top - edge)]
        section += [(half - edge + edge * math.cos(a), top - edge + edge * math.sin(a)) for a in np.linspace(0.3, math.pi / 2, 5)]
        section += [(half * k, top) for k in (0.6, 0.2, -0.2, -0.6)]
        section += [(-half + edge - edge * math.cos(a), top - edge + edge * math.sin(a)) for a in np.linspace(math.pi / 2, 0.3, 5)]
        section += [(-half, top - edge), (-half, low + edge), (-half + edge, low), (half - edge, low)]
        rings.append([(x, y + ny * up, z + nz * up) for x, up in section])
    loft(f"{name} strap", root, rings, material("watch strap", (0.11, 0.165, 0.235), roughness=0.52), sharp=50)
    # The metal loop that the strap runs through.
    at = int(np.argmin(abs(even - 1.72)))
    curve = bpy.data.curves.new(f"{name} loop", "CURVE")
    curve.dimensions, curve.bevel_depth, curve.bevel_resolution = "3D", 0.115, 8
    line = curve.splines.new("POLY")
    oval = rounded(2.70, 0.42, 0.20, 10)
    line.points.add(len(oval) - 1)
    for point, (x, up) in zip(line.points, oval):
        y, z = path[at] + tangent[at] * up
        point.co = (x, y, z, 1)
    line.use_cyclic_u = True
    for spline in curve.splines:
        spline.use_smooth = True
    add(f"{name} loop", curve, root, look=case)
    return root, {"main": screen}


def mac(name, opening=108):
    root = empty(name)
    metal = titanium("mac metal", (0.72, 0.73, 0.75), 0.40)
    width, lid = 35.57, 24.1
    body(f"{name} lid", root, width, lid, 1.0, side(0.40, 0.055, 3.0), metal)
    front(name, root, width, lid, 1.0, 0.055)
    # Full screen leaves the strip beside the camera black, as on the real one.
    screen = Screen(f"{name} screen", root, 34.46, 21.54, 0.10, 0.07, y=0.16)
    camera(f"{name} camera", root, 0, lid / 2 - 0.62, 0.02, 0.10)
    # The keyboard part hangs from the lower edge of the lid.
    hinge = empty(f"{name} hinge", root)
    hinge.location = (0, -lid / 2 - 0.1, -0.2)
    hinge.rotation_euler = (math.radians(180 - opening), 0, 0)
    deck, keys = 24.8, material("keys", (0.010, 0.010, 0.011), roughness=0.6)
    slab(f"{name} barrel", hinge, rounded(31.5, 0.62, 0.30), 0.5, 0.2, gap_look(), (0, 0.05, -0.12))
    base = empty(f"{name} deck", hinge)
    base.location = (0, -deck / 2, -0.08)
    body(f"{name} base", base, width, deck, 1.0, side(1.12, 0.10, 2.8), metal)
    slab(f"{name} well", base, rounded(28.7, 11.5, 0.45), 0.012, 0.0, keys, (0, deck / 2 - 7.45, 0.004))
    top, legend = material("key tops", (0.022, 0.022, 0.024), roughness=0.45), 1.72
    for row in range(6):
        y, tall = deck / 2 - 2.55 - row * 1.90, 1.60
        widths = {0: [1.72] * 14, 1: [1.72] * 13 + [3.0], 2: [3.0] + [1.72] * 13, 3: [3.45] + [1.72] * 11 + [3.45],
                  4: [4.4] + [1.72] * 10 + [4.4], 5: [1.72, 1.72, 1.72, 2.15, 10.2, 2.15, 1.72, 1.72, 1.72, 1.72]}[row]
        space = (28.1 - sum(widths)) / (len(widths) - 1)
        x = -14.05
        for index, wide in enumerate(widths):
            slab(f"{name} key", base, rounded(wide, tall, 0.22, 4), 0.10, 0.03, top, (x + wide / 2, y, 0.05))
            x += wide + space
    holes = material("grille", (0.72, 0.73, 0.75), metallic=1.0, roughness=0.4)
    nodes, links = holes.node_tree.nodes, holes.node_tree.links
    if "Voronoi Texture" not in nodes:
        where, cells = nodes.new("ShaderNodeTexCoord"), nodes.new("ShaderNodeTexVoronoi")
        inside, mix = nodes.new("ShaderNodeMath"), nodes.new("ShaderNodeMix")
        cells.inputs["Scale"].default_value, cells.inputs["Randomness"].default_value = 6.5, 0
        inside.operation, inside.inputs[1].default_value = "LESS_THAN", 0.30
        mix.data_type = "RGBA"
        mix.inputs[6].default_value, mix.inputs[7].default_value = (0.72, 0.73, 0.75, 1), (0.01, 0.01, 0.01, 1)
        links.new(where.outputs["Object"], cells.inputs["Vector"])
        links.new(cells.outputs["Distance"], inside.inputs[0])
        links.new(inside.outputs[0], mix.inputs[0])
        links.new(mix.outputs[2], nodes["Principled BSDF"].inputs["Base Color"])
    for x in (-1, 1):
        slab(f"{name} grille", base, rounded(1.75, 11.5, 0.3), 0.006, 0.0, holes, (x * 15.75, deck / 2 - 7.45, 0.002))
    slab(f"{name} trackpad joint", base, rounded(15.66, 9.46, 0.55), 0.004, 0.0, gap_look(), (0, -deck / 2 + 5.3, 0.002))
    slab(f"{name} trackpad", base, rounded(15.6, 9.4, 0.52), 0.004, 0.0, material("trackpad", (0.66, 0.67, 0.69), metallic=0.9, roughness=0.42), (0, -deck / 2 + 5.3, 0.006))
    return root, {"main": screen}


def studio():
    """Soft lights around the devices, which are only seen in the metal and the glass edges."""
    width, height = 1024, 512
    u, v = np.meshgrid(np.linspace(0, 1, width, endpoint=False), np.linspace(0, 1, height))
    picture = np.zeros((height, width, 4), np.float32)
    picture[..., 3] = 1
    sky = 0.16 + 0.38 * v ** 1.3
    for channel, tint in enumerate((0.86, 0.95, 1.06)):
        picture[..., channel] = sky * tint

    def panel(u0, v0, du, dv, power, tint=(1, 1, 1), soft=0.6):
        edge = lambda d, r: 0.5 - 0.5 * np.cos(math.pi * np.clip((r - np.abs(d)) / (r * soft), 0, 1))
        mask = edge((u - u0 + 0.5) % 1 - 0.5, du) * edge(v - v0, dv)
        for channel in range(3):
            picture[..., channel] += mask * power * tint[channel]

    panel(0.10, 0.62, 0.060, 0.30, 2.1, (1.0, 0.98, 0.95))
    panel(0.45, 0.60, 0.045, 0.32, 1.9, (0.90, 0.96, 1.03))
    panel(0.27, 0.90, 0.18, 0.08, 1.6)
    panel(0.78, 0.60, 0.09, 0.22, 1.1, (0.86, 0.94, 1.06))
    image = bpy.data.images.new("studio", width, height, float_buffer=True)
    image.pixels.foreach_set(picture.ravel())
    world = bpy.data.worlds.new("studio")
    bpy.context.scene.world = world
    world.use_nodes = True
    nodes, links = world.node_tree.nodes, world.node_tree.links
    texture, place, where = nodes.new("ShaderNodeTexEnvironment"), nodes.new("ShaderNodeMapping"), nodes.new("ShaderNodeTexCoord")
    texture.image = image
    # Blender's sky has Z up, and the devices stand along Y.
    place.inputs["Rotation"].default_value = (math.radians(90), 0, 0)
    links.new(where.outputs["Generated"], place.inputs["Vector"])
    links.new(place.outputs["Vector"], texture.inputs["Vector"])
    links.new(texture.outputs["Color"], nodes["Background"].inputs["Color"])
    nodes["Background"].inputs["Strength"].default_value = 1.0
