"""Construit un stand de tir souterrain et le photographie avec Blender (Cycles), pour le mode chronométré.

Usage : python tools/assets/stand_tir.py <dossier de travail>                    refait le lieu (une heure et demie sur 4 cœurs)
        python tools/assets/stand_tir.py <dossier de travail> <vue.png> <champ> <distance>    aperçu en une minute
Demande Python 3.13 avec bpy (Blender en module), numpy, scipy, opencv, OpenEXR et pillow. Les matières et les objets viennent de Poly
Haven et d'ambientCG (CC0), téléchargés dans le dossier de travail, qui garde aussi les rendus : effacer un fichier .exr le fait refaire.
La cible, les impacts et les traces au sol sont dessinés (dessins.py). Le résultat est versionné : à relancer pour changer le lieu.

Dans game/assets/decors/stand/, en plus des fichiers décrits dans decors.py :
  proche.jpg     le milieu de la photo, trois fois plus fin : le mode chronométré montre la salle à sa taille réelle
  bloc_<d>.jpg   le bloc balistique et sa cible à d mètres, à poser sur la photo
  cible.jpg      la cible vue de face ; trous.png, pastilles.png : ce qu'on y ajoute
  lieu.json      en plus, l'étendue de ces images en degrés et la lumière reçue par la cible (aux quatre coins)
"""
import json
import math
import random
import sys
import urllib.request
import zipfile
from pathlib import Path

import bpy
import cv2
import numpy as np
import OpenEXR
from mathutils import Euler, Vector
from scipy.ndimage import grey_dilation

import dessins
from decors import AMAX, LAT, LIGHT, LON, OUT, PHOTO, RELIEF, directions, fetch, save_exr, smooth_light, tone

EYE = 1.60
HALF, LONG, HIGH = 4.5, 28.0, 3.2          # salle : demi-largeur, fond, plafond, en m
BAND = (1.02, 1.68)                        # bande noire des murs
TOP = 1.78                                 # haut de la cible
RANGES = (5, 7, 10, 15, 25)
CLOSE, FINE = (-18, 18, -12.5, 12.5), 128  # proche.jpg : étendue en degrés, pixels par degré
EXPO, KEEP = .5, .5                        # exposition des aperçus ; part de la couleur de la lumière gardée à l'affichage
WHITE = 8                                  # au-delà, tout est blanc à l'écran
FELT, RUBBER = "Fabric034", "Rubber004"
PHOTOS = [("concrete_floor_02", "diff"), ("concrete_floor_02", "rough"), ("garage_floor", "diff")]
THINGS = ["korean_fire_extinguisher_01", "security_camera_02", "cardboard_box_01", "plastic_crate_02", "fire_alarm"]
WORK = Path(sys.argv[1])
rng = random.Random(4)


def gather():
    """Télécharge les matières et les objets, et dessine le reste."""
    for name in (FELT, RUBBER):
        z = fetch(f"https://ambientcg.com/get?file={name}_2K-JPG.zip", WORK / f"{name}.zip")
        if not (WORK / name).exists():
            zipfile.ZipFile(z).extractall(WORK / name)
    for name, m in PHOTOS:
        fetch(f"https://dl.polyhaven.org/file/ph-assets/Textures/jpg/2k/{name}/{name}_{m}_2k.jpg", WORK / f"{name}_{m}.jpg")
    for name in THINGS:
        if not (WORK / name / f"{name}.gltf").exists():
            ask = urllib.request.Request(f"https://api.polyhaven.com/files/{name}", headers={"User-Agent": "asset-fetch/1.0"})
            g = json.load(urllib.request.urlopen(ask))["gltf"]["1k"]["gltf"]
            for path, f in g["include"].items():
                fetch(f["url"], WORK / name / path)
            fetch(g["url"], WORK / name / f"{name}.gltf")
    made = {"cible.png": dessins.target, "traces.png": dessins.scuffs, "sortie.png": dessins.way_out, "bruit.png": lambda: dessins.grain(2048, 900, 1.75, 3),
            "bruit_doux.png": lambda: dessins.grain(2048, 22, 1.6, 4), **{f"impacts_{i}.png": lambda i=i: dessins.pocks(i, (300, 160, 90)[i]) for i in range(3)}}
    for name, draw in made.items():
        if not (WORK / name).exists():
            im = draw()
            cv2.imwrite(str(WORK / name), im[..., ::-1] if im.ndim > 2 else im)


# --- matières -----------------------------------------------------------------------------------------------------

class Matter:
    """Petite aide pour écrire un graphe de matière en quelques lignes."""

    def __init__(self, name, local=False):
        self.m = bpy.data.materials.new(name)
        self.m.use_nodes = True
        self.t = self.m.node_tree
        self.shader = self.t.nodes["Principled BSDF"]
        self.where = self.node("ShaderNodeTexCoord").outputs["Object"] if local else self.node("ShaderNodeNewGeometry").outputs["Position"]

    def node(self, kind, inputs=(), **props):
        n = self.t.nodes.new(kind)
        for k, v in props.items():
            setattr(n, k, v)
        for k, v in dict(inputs).items():
            self.plug(v, n.inputs[k])
        return n

    def plug(self, v, socket):
        if hasattr(v, "is_output"):
            self.t.links.new(v, socket)
        else:
            socket.default_value = v

    def math(self, op, a, b=0.0, clamp=False):
        n = self.node("ShaderNodeMath", {0: a, 1: b}, operation=op, use_clamp=clamp)
        return n.outputs[0]

    def mix(self, a, b, f, how="MIX"):
        n = self.node("ShaderNodeMix", data_type="RGBA", blend_type=how)
        colors = [s for s in n.inputs if s.type == "RGBA"]
        self.plug(f, n.inputs[0]), self.plug(a, colors[0]), self.plug(b, colors[1])
        return [s for s in n.outputs if s.type == "RGBA"][0]

    def image(self, path, tile, data=False):
        """Photo de matière, projetée selon les trois axes ; tile : côté du motif en m."""
        at = self.node("ShaderNodeVectorMath", {0: self.where, "Scale": 1 / tile}, operation="SCALE").outputs[0]
        im = bpy.data.images.load(str(path), check_existing=True)
        if data:
            im.colorspace_settings.name = "Non-Color"
        n = self.node("ShaderNodeTexImage", {"Vector": at}, image=im, projection="BOX")
        return n.outputs["Color"]

    def noise(self, scale, detail=4, stretch=(1, 1, 1)):
        """Bruit de détail fractal, lu dans une image : bien plus rapide que de le calculer à chaque rayon."""
        k = scale / 8
        at = self.node("ShaderNodeVectorMath", {0: self.where, 1: [k * v for v in stretch]}, operation="MULTIPLY").outputs[0]
        at = self.node("ShaderNodeVectorMath", {0: at, 1: [rng.random() for _ in range(3)]}).outputs[0]
        im = bpy.data.images.load(str(WORK / ("bruit_doux.png" if detail < 4 else "bruit.png")), check_existing=True)
        im.colorspace_settings.name = "Non-Color"
        return self.node("ShaderNodeTexImage", {"Vector": at}, image=im, projection="BOX").outputs["Color"]

    def ramp(self, f, a, b, lo=0.0, hi=1.0):
        return self.node("ShaderNodeMapRange", {0: f, 1: a, 2: b, 3: lo, 4: hi}, clamp=True, interpolation_type="SMOOTHSTEP").outputs[0]

    def grey(self, c):
        return self.node("ShaderNodeRGBToBW", {0: c}).outputs[0]

    def times(self, color, f):
        """Couleur éclaircie ou assombrie par un nombre."""
        return self.node("ShaderNodeVectorMath", {0: color, "Scale": f}, operation="SCALE").outputs[0]

    def vary(self, amount):
        """Écart propre à chaque pièce, autour de 1."""
        return self.ramp(self.node("ShaderNodeObjectInfo").outputs["Random"], 0, 1, 1 - amount, 1 + amount)

    def bump(self, h, strength, depth=.002):
        n = self.node("ShaderNodeBump", {"Height": h, "Strength": strength, "Distance": depth})
        old = self.shader.inputs["Normal"]
        if old.is_linked:
            self.t.links.new(old.links[0].from_socket, n.inputs["Normal"])
        self.t.links.new(n.outputs[0], old)

    def set(self, **v):
        for k, x in v.items():
            self.plug(x, self.shader.inputs[{"color": "Base Color", "rough": "Roughness", "metal": "Metallic", "sheen": "Sheen Weight",
                                             "shine": "Specular IOR Level"}[k]])
        return self.m


def rgb(r, g, b):
    return (r, g, b, 1)


def felt(name, color, vary=.05, dirt=.10, folds=0):
    """Feutre acoustique ; folds : plis d'un tissu tendu."""
    m = Matter(name)
    fibre = m.grey(m.image(WORK / FELT / f"{FELT}_2K-JPG_Color.jpg", .45))
    k = m.math("MULTIPLY", m.ramp(fibre, .35, .85, .86, 1.12), m.vary(vary))
    k = m.math("MULTIPLY", k, m.ramp(m.noise(.7, 6), .3, .7, 1 - dirt, 1 + dirt))
    low = m.node("ShaderNodeSeparateXYZ", {0: m.where}).outputs[2]
    soiled = m.math("MULTIPLY", m.ramp(low, .05, .9, 1, 0), m.ramp(m.noise(3.2, 8, (1, 1, .5)), .48, .75))
    k = m.math("MULTIPLY", k, m.math("SUBTRACT", 1, m.math("MULTIPLY", soiled, .35)))
    m.bump(m.image(WORK / FELT / f"{FELT}_2K-JPG_Displacement.jpg", .45, True), .5, .003)
    if folds:
        m.bump(m.noise(3.4, 3, (.35, 1.4, 1)), folds, .05)
    return m.set(color=m.times(color, k), rough=.95, sheen=.05, shine=.2)


def ground():
    """Sol coulé gris clair : usure, traces de semelles, poussière."""
    m = Matter("sol")
    worn = m.grey(m.image(WORK / "concrete_floor_02_diff.jpg", 3.1))
    fine = m.grey(m.image(WORK / "garage_floor_diff.jpg", 1.7))
    k = m.math("MULTIPLY", m.ramp(worn, .10, .38, .84, 1.08), m.ramp(fine, .15, .40, .92, 1.05))
    k = m.math("MULTIPLY", k, m.ramp(m.noise(.8, 5), .3, .7, .88, 1.08))
    marks = m.grey(m.image(WORK / "traces.png", 6.0, True))
    k = m.math("MULTIPLY", k, m.ramp(marks, .1, 1, .30, 1))
    rough = m.ramp(m.grey(m.image(WORK / "concrete_floor_02_rough.jpg", 3.1, True)), .2, .9, .27, .50)
    rough = m.math("ADD", rough, m.ramp(m.noise(1.9, 6), .35, .7, -.05, .10))
    m.bump(m.noise(260, 2), .12, .001)
    m.bump(m.noise(2.2, 3), .06, .01)
    return m.set(color=m.times((.43, .435, .43), k), rough=rough, shine=.5)


def plastic(name, color, rough=.42, local=True):
    """Coque moulée, rayée et poussiéreuse."""
    m = Matter(name, local)
    scratch = m.ramp(m.noise(55, 6, (1, 1, .06)), .60, .72)
    dust = m.ramp(m.noise(4, 7), .45, .8)
    up = m.node("ShaderNodeSeparateXYZ", {0: m.node("ShaderNodeNewGeometry").outputs["Normal"]}).outputs[2]
    dust = m.math("ADD", m.math("MULTIPLY", dust, .035), m.math("MULTIPLY", m.ramp(up, .3, 1), .10))
    c = m.mix(m.times(color, m.vary(.08)), rgb(.45, .43, .40), m.math("ADD", dust, m.math("MULTIPLY", scratch, .035), True))
    m.bump(m.noise(420, 2), .10, .0006)
    return m.set(color=c, rough=m.math("ADD", rough, m.ramp(m.noise(7, 6), .3, .7, -.08, .12)))


def rubber(marks):
    """Feuille de caoutchouc qui arrête les balles ; marks : numéro de sa carte d'impacts (rouge, creux ; vert, éclats clairs)."""
    m = Matter("caoutchouc", True)
    grain = m.math("MULTIPLY", m.grey(m.image(WORK / RUBBER / f"{RUBBER}_2K-JPG_Color.jpg", .6)), m.ramp(m.noise(2.5, 6), .3, .7, .5, .95))
    c = m.times((1, .98, .96), grain)
    im = bpy.data.images.load(str(WORK / f"impacts_{marks}.png"), check_existing=True)
    im.colorspace_settings.name = "Non-Color"
    n = m.node("ShaderNodeTexImage", {"Vector": m.node("ShaderNodeTexCoord").outputs["UV"]}, image=im, extension="CLIP")
    hole, torn, _ = m.node("ShaderNodeSeparateColor", {0: n.outputs["Color"]}).outputs
    c = m.mix(m.mix(c, rgb(.004, .004, .004), hole), rgb(.16, .155, .15), m.math("MULTIPLY", torn, .8))
    m.bump(m.math("SUBTRACT", torn, hole), .7, .006)
    m.bump(m.image(WORK / RUBBER / f"{RUBBER}_2K-JPG_Displacement.jpg", .6, True), .35, .002)
    return m.set(color=c, rough=.72, shine=.35)


def plain(name, color, rough=.5, metal=0.0, vary=.0):
    m = Matter(name)
    return m.set(color=m.times(color, m.vary(vary)), rough=rough, metal=metal)


def lamp(size, color, strength, at, turn):
    """Rectangle qui éclaire vers son dessous, sans être vu."""
    a = bpy.data.lights.new("lampe", "AREA")
    a.shape, a.size, a.size_y, a.color, a.energy = "RECTANGLE", *size, color, math.pi * size[0] * size[1] * strength
    o = bpy.data.objects.new("lampe", a)
    o.location, o.rotation_euler = at, turn
    o.visible_camera = o.visible_glossy = False
    bpy.context.collection.objects.link(o)


def light(name, color, power):
    """Surface lumineuse que l'on voit, directement ou en reflet ; la lumière vient de lamp()."""
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    n = m.node_tree.nodes
    n.clear()
    e, o = n.new("ShaderNodeEmission"), n.new("ShaderNodeOutputMaterial")
    e.inputs[0].default_value, e.inputs[1].default_value = rgb(*color), power
    m.node_tree.links.new(e.outputs[0], o.inputs[0])
    m.cycles.emission_sampling = "NONE"
    return m


# --- formes -------------------------------------------------------------------------------------------------------

def thing(name, mesh, mat, at=(0, 0, 0), turn=(0, 0, 0), parent=None):
    if mat and not mesh.materials:
        mesh.materials.append(mat)
    o = bpy.data.objects.new(name, mesh)
    o.location, o.rotation_euler = at, turn
    o.parent = parent
    bpy.context.collection.objects.link(o)
    return o


def solid(verts, faces, name="m", uvs=None):
    m = bpy.data.meshes.new(name)
    m.from_pydata(verts, [], faces)
    if uvs:
        layer = m.uv_layers.new()
        for loop in m.loops:
            layer.data[loop.index].uv = uvs[loop.vertex_index]
    m.update()
    return m


def cube(size, name="boite"):
    x, y, z = (s / 2 for s in size)
    v = [(a * x, b * y, c * z) for c in (-1, 1) for b in (-1, 1) for a in (-1, 1)]
    return solid(v, [(0, 2, 3, 1), (4, 5, 7, 6), (0, 1, 5, 4), (2, 6, 7, 3), (0, 4, 6, 2), (1, 3, 7, 5)], name)


def bevel(o, width, steps=2):
    b = o.modifiers.new("arrondi", "BEVEL")
    b.width, b.segments, b.harden_normals = width, steps, True
    b.limit_method = "ANGLE"
    for p in o.data.polygons:
        p.use_smooth = True
    return o


def box(size, mat, at, turn=(0, 0, 0), round=0.0, parent=None, steps=2):
    o = thing("boite", cube(size), mat, at, turn, parent)
    return bevel(o, round, steps) if round else o


def plate(w, h, corner, mat, at, turn=(0, 0, 0), parent=None):
    """Rectangle aux coins arrondis, dans le plan XY, tourné vers +Z."""
    v = []
    for cx, cy, a0 in ((1, 1, 0), (-1, 1, 90), (-1, -1, 180), (1, -1, 270)):
        for i in range(7):
            a = math.radians(a0 + 15 * i)
            v.append((cx * (w / 2 - corner) + corner * math.cos(a), cy * (h / 2 - corner) + corner * math.sin(a), 0))
    return thing("plaque", solid(v, [list(range(len(v)))]), mat, at, turn, parent)


def pillow(w, h, rise, n=10):
    """Panneau de tissu tendu, légèrement bombé."""
    v, f = [], []
    for j in range(n + 1):
        for i in range(n + 1):
            u, t = 2 * i / n - 1, 2 * j / n - 1
            v.append((u * w / 2, t * h / 2, -rise * (1 - u ** 6) * (1 - t ** 4)))
    for j in range(n):
        for i in range(n):
            a = j * (n + 1) + i
            f.append((a, a + n + 1, a + n + 2, a + 1))
    m = solid(v, f)
    for p in m.polygons:
        p.use_smooth = True
    return m


def lathe(profile, n=16):
    v, f = [], []
    for r, z in profile:
        v += [(r * math.cos(2 * math.pi * i / n), r * math.sin(2 * math.pi * i / n), z) for i in range(n)]
    for k in range(len(profile) - 1):
        for i in range(n):
            j = (i + 1) % n
            f.append((k * n + i, k * n + j, (k + 1) * n + j, (k + 1) * n + i))
    m = solid(v, f)
    for p in m.polygons:
        p.use_smooth = True
    return m


def write(s, height, mat, at, turn):
    c = bpy.data.curves.new("texte", "FONT")
    c.body, c.size, c.align_x, c.align_y = s, height * 1.4, "CENTER", "CENTER"
    c.materials.append(mat)
    o = bpy.data.objects.new("texte", c)
    o.location, o.rotation_euler = at, turn
    bpy.context.collection.objects.link(o)


# --- salle --------------------------------------------------------------------------------------------------------

def room():
    pale, black, red = felt("feutre clair", (.60, .61, .62)), felt("feutre noir", (.030, .031, .034), .12, .2), felt("feutre rouge", (.34, .014, .017), .07, .14, .5)
    dark, white = plain("fond", (.02, .02, .02), .9), plain("laque blanche", (.72, .72, .71), .35)
    paint = plain("peinture", (.62, .62, .60), .7)
    thing("sol", solid([(-6, -8, 0), (6, -8, 0), (6, 30, 0), (-6, 30, 0)], [(0, 1, 2, 3)]), ground())
    roof = Matter("plafond")
    roof.set(color=roof.times((.50, .50, .49), roof.ramp(roof.noise(1.5, 6), .3, .7, .85, 1.1)), rough=.9)
    box((12, 38, .1), roof.m, (0, 11, HIGH + .05))
    for x in (-1, 1):
        box((.1, 38, HIGH), dark, (x * (HALF + .11), 11, HIGH / 2))
    box((12, .1, HIGH), dark, (0, LONG + .11, HIGH / 2))
    box((12, .1, HIGH), paint, (0, -7, HIGH / 2))

    tiers = [(.10, BAND[0], pale), (*BAND, black), (BAND[1], HIGH, pale)]
    thick, gap, wide = .045, .005, 1.2
    shapes = {}
    for lo, hi, mat in tiers:
        shapes[lo] = cube((wide - gap, thick, hi - lo - gap), "panneau")
    for lo, hi, mat in tiers:
        for i in range(29):
            for side in (-1, 1):
                o = thing("panneau", shapes[lo], mat, (side * (HALF + thick / 2 + rng.uniform(0, .003)), -6.6 + wide * i, (lo + hi) / 2), (0, 0, math.pi / 2))
                bevel(o, .006)
        for i in range(8):
            o = thing("panneau", shapes[lo], mat, (-4.2 + wide * i, LONG + thick / 2 + rng.uniform(0, .003), (lo + hi) / 2))
            bevel(o, .006)
    skirt = plain("plinthe", (.025, .025, .025), .5)
    for side in (-1, 1):
        box((.03, 36, .10), skirt, (side * (HALF - .005), 11, .05), round=.004)
    box((9, .03, .10), skirt, (0, LONG - .005, .05), round=.004)

    stencil = plain("pochoir", (.62, .62, .60), .8)
    for d in (5, 7, 10, 15, 20, 25):
        for side in (-1, 1):
            write(f"{d} m", .20, stencil, (side * (HALF - .003), d - side * .38, (BAND[0] + BAND[1]) / 2), (math.pi / 2, 0, -side * math.pi / 2))
            box((.004, .035, BAND[1] - BAND[0] - .02), stencil, (side * (HALF - .002), d, (BAND[0] + BAND[1]) / 2))

    # Déflecteurs : bord bas vers le fond ; un tube caché derrière chacun éclaire la suite de la salle.
    tilt, deep = math.radians(24), 1.25
    sail = pillow(1.118, deep, .028)
    warm = (1, .955, .90)
    for k in range(13):
        y0 = -3.4 + 2.4 * k
        mid = Vector((0, y0 + deep / 2 * math.cos(tilt), HIGH - .12 - deep / 2 * math.sin(tilt)))
        turn = (-tilt, 0, 0)
        for i in range(8):
            thing("voile", sail, red, mid + Vector((-3.94 + 1.125 * i, 0, 0)), turn)
        low = mid + Vector((0, deep / 2 * math.cos(tilt), -deep / 2 * math.sin(tilt)))
        box((9, .035, .075), white, low + Vector((0, .01, .012)), turn, .008)
        box((9, .02, .6), dark, low + Vector((0, .05, .34)))
        down = Euler(turn).to_matrix() @ Vector((0, .02, -.036))
        for x in (-2.85, 0, 2.85):
            power = 17 * rng.uniform(.90, 1.04)
            at = mid + down + Vector((x, 0, 0))
            box((1.04, .36, .022), white, at, turn, .01)
            o = plate(.98, .30, .05, light("dalle", (1, .96 + rng.uniform(-.012, .012), .90 + rng.uniform(-.03, .03)), power), at + down * .36, (math.pi - tilt, 0, 0))
            o.visible_diffuse = False
            lamp((.98, .30), warm, power, at + down * .40, turn)
        lamp((8.4, .10), warm, 26 if k < 11 else 38, low + Vector((0, .10, .20)), (math.radians(42), 0, 0))


def block(mats, at, turn, marks, base=.22):
    """Bloc balistique mobile : coque noire, flancs rouges, feuille de caoutchouc devant. La feuille est dans le plan y = 0."""
    shell, side, steel = mats
    root = bpy.data.objects.new("bloc", None)
    root.location, root.rotation_euler = (*at, 0), (0, 0, turn)
    bpy.context.collection.objects.link(root)
    put = lambda size, mat, where, r=0.0, steps=3: box(size, mat, where, round=r, parent=root, steps=steps)
    put((1.36, .92, .17), shell, (0, .30, .125), .035)
    for x in (-.40, .40):
        put((.24, .94, .07), plain("fente", (.004, .004, .004), .9), (x, .30, .075))
    for x in (-.56, .56):
        for y in (0, .60):
            put((.12, .12, .05), shell, (x, y, .025), .01)
    top, tall = base + 1.90, 1.90
    for x in (-.585, .585):                                                     # cadre
        put((.09, .46, tall - .20), shell, (x, .215, base + tall / 2), .022)
    for z in (base + .055, top - .055):
        put((1.26, .46, .11), shell, (0, .215, z), .022)
    put((1.20, .36, tall - .04), shell, (0, .26, base + tall / 2), .02)
    w, h = 1.08, tall - .22
    face = solid([(-w / 2, 0, -h / 2), (w / 2, 0, -h / 2), (w / 2, 0, h / 2), (-w / 2, 0, h / 2)], [(0, 1, 2, 3)], uvs=[(0, 0), (1, 0), (1, 1), (0, 1)])
    thing("feuille", face, rubber(marks), (0, .012, base + tall / 2), parent=root)
    for x in (-1, 1):
        put((.030, .30, tall - .16), side, (x * .640, .25, base + tall / 2), .012)
    bolt = lathe([(0, .008), (.007, .0075), (.011, .004), (.0125, 0)], 12)
    for i in range(5):
        for x in (-.585, .585):
            thing("boulon", bolt, steel, (x, -.0155, base + .12 + (tall - .24) * i / 4), (math.pi / 2, 0, 0), root)
    for x in (-.28, 0, .28):
        for z in (base + .055, top - .055):
            thing("boulon", bolt, steel, (x, -.0155, z), (math.pi / 2, 0, 0), root)
    return root


def target(root, back=.010, thick=.004):
    """Cible de carton, tenue par quatre rondelles."""
    m = Matter("carton")
    im = bpy.data.images.load(str(WORK / "cible.png"), check_existing=True)
    c = m.node("ShaderNodeTexImage", {"Vector": m.node("ShaderNodeTexCoord").outputs["UV"]}, image=im, extension="EXTEND").outputs["Color"]
    m.set(color=c, rough=.88, shine=.25)
    at = [((x - 360) * dessins.UNIT, TOP - y * dessins.UNIT) for x, y in dessins.OUTLINE]
    n = len(at)
    v = [(x, -back - thick, z) for x, z in at] + [(x, -back, z) for x, z in at]
    f = [list(range(n))] + [[i, i + n, (i + 1) % n + n, (i + 1) % n] for i in range(n)]
    uv = [(x / 720, 1 - y / 1200) for x, y in dessins.OUTLINE]
    face = solid(v, f, uvs=uv + uv)
    thing("cible", face, m.m, parent=root)
    disc, knob = lathe([(0, .0042), (.006, .004), (.0065, .0026), (.0165, .0022), (.0185, .0008), (.0185, 0)], 24), plain("rondelle", (.66, .66, .64), .45)
    for x, y in ((122, 262), (598, 262), (150, 1168), (570, 1168)):
        thing("rondelle", disc, knob, ((x - 360) * dessins.UNIT, -back - thick, TOP - y * dessins.UNIT), (math.pi / 2, 0, 0), root)


def cases():
    """Douilles de 9 mm au sol."""
    shape = lathe([(0, .0005), (.0026, .0005), (.0028, .0), (.0046, .0), (.00496, .0006), (.00496, .0013), (.0043, .0016), (.0043, .0024), (.00494, .0034),
                   (.00482, .019), (.00440, .019), (.00425, .008), (0, .0075)], 14)
    brass = [plain(f"laiton {i}", c, r, 1.0, .08) for i, (c, r) in enumerate([((.78, .56, .25), .26), ((.70, .47, .19), .34), ((.60, .50, .38), .30)])]
    shapes = []
    for b in brass:
        m = shape.copy()
        m.materials.clear()
        m.materials.append(b)
        shapes.append(m)
    for i in range(900):
        y = abs(rng.gauss(0, 1)) * 5.5 + .6 if rng.random() < .55 else rng.uniform(2, 27)
        x = rng.uniform(-4.3, 4.3) if rng.random() < .6 else rng.gauss(1.3, .9)
        if y > 27.6 or abs(x) > 4.35:
            continue
        thing("douille", shapes[rng.choice((0, 0, 1, 1, 2))], None, (x, y, .00496), (math.pi / 2, 0, rng.uniform(0, 6.28)))


def model(name, at, turn=(0, 0, 0), scale=1.0):
    """Objet Poly Haven posé dans la salle."""
    before = set(bpy.data.objects)
    bpy.ops.import_scene.gltf(filepath=str(WORK / name / f"{name}.gltf"))
    root = bpy.data.objects.new(name, None)
    root.location, root.rotation_euler, root.scale = at, turn, (scale,) * 3
    bpy.context.collection.objects.link(root)
    for o in set(bpy.data.objects) - before - {root}:
        if o.parent is None:
            o.parent = root


def crumbs(x, y, turn, n=150):
    """Miettes de caoutchouc et de carton au pied d'un bloc."""
    rng = random.Random(1000 * x + y)
    black, brown = plain("miette", (.016, .016, .016), .8), plain("confetti", (.45, .30, .15), .9)
    a, b = lathe([(0, 0), (.0022, .0008), (.0018, .0026), (0, .0032)], 6), solid([(-.003, -.002, 0), (.004, -.002, .0006), (.003, .003, .001), (-.002, .002, 0)], [(0, 1, 2, 3)])
    for i in range(n):
        u, v = rng.gauss(0, .38), -.18 - abs(rng.gauss(0, .42))
        c, s = math.cos(turn), math.sin(turn)
        o = thing("miette", a if i % 5 else b, black if i % 5 else brown, (x + u * c - v * s, y + u * s + v * c, .0006), (0, 0, rng.uniform(0, 6)))
        o.scale = (rng.uniform(.6, 2.2),) * 3


def props():
    tape = plain("adhésif", (.60, .43, .03), .55)
    for d in RANGES:
        for x in (-1, 1):
            box((.16, .035, .0006), tape, (x * .70, d - .215, .0004))
            box((.035, .16, .0006), tape, (x * .7625, d - .1175, .0004))
    m = bpy.data.materials.new("sortie")
    m.use_nodes = True
    n, links = m.node_tree.nodes, m.node_tree.links
    im = n.new("ShaderNodeTexImage")
    im.image = bpy.data.images.load(str(WORK / "sortie.png"))
    s = n["Principled BSDF"]
    links.new(im.outputs[0], s.inputs["Base Color"]), links.new(im.outputs[0], s.inputs["Emission Color"])
    s.inputs["Emission Strength"].default_value = 3.2
    at = Vector((3.30, 26.9, 2.36))
    thing("sortie", solid([(-.2, 0, -.1), (.2, 0, -.1), (.2, 0, .1), (-.2, 0, .1)], [(0, 1, 2, 3)], uvs=[(0, 0), (1, 0), (1, 1), (0, 1)]), m, at + Vector((0, -.0215, 0)))
    white = plain("laque", (.70, .70, .69), .4)
    box((.42, .04, .22), white, at, round=.006)
    for x in (-.15, .15):
        box((.008, .008, .6), white, at + Vector((x, 0, .40)))
    model("korean_fire_extinguisher_01", (4.05, 27.62, 0), (0, 0, math.radians(200)))
    model("security_camera_02", (-4.30, 27.86, 2.38), (0, 0, math.radians(20)))
    model("cardboard_box_01", (-3.95, 27.35, 0), (0, 0, math.radians(14)))
    model("plastic_crate_02", (-4.05, 26.55, 0), (0, 0, math.radians(82)))
    model("fire_alarm", (HALF - .012, 24.7, 1.36), (0, 0, math.radians(-90)))
    wood, bristle = plain("manche", (.42, .27, .13), .5), plain("poils", (.03, .03, .035), .9)
    pole = lathe([(.012, 0), (.012, 1.35), (0, 1.352)], 12)
    thing("balai", pole, wood, (4.18, 23.6, .06), (0, math.radians(11), 0))
    box((.07, .42, .10), bristle, (4.18, 23.6, .05), round=.01)


def scene():
    """La salle et ses blocs au repos. Renvoie la scène et de quoi fabriquer le bloc de l'exercice."""
    bpy.ops.wm.read_factory_settings(use_empty=True)
    s = bpy.context.scene
    s.world = bpy.data.worlds.new("noir")
    s.world.use_nodes = True
    s.world.node_tree.nodes["Background"].inputs[1].default_value = 0
    room()
    cases()
    props()
    mats = plastic("coque", (.020, .020, .021)), plastic("flanc rouge", (.42, .012, .016), .30), plain("acier", (.45, .45, .46), .35, 1.0)
    for x, y, turn, marks in ((-2.75, 26.4, 7, 1), (2.85, 26.0, -11, 2), (-3.75, 15.6, 78, 2), (3.7, 11.3, -84, 1), (-3.7, 6.2, 86, 0), (3.72, 19.8, -80, 2)):
        block(mats, (x, y), math.radians(turn), marks)
        crumbs(x, y, math.radians(turn), 60)
    d = bpy.data.cameras.new("oeil")
    d.type, d.panorama_type, d.clip_start = "PANO", "EQUIRECTANGULAR", .01
    s.camera = bpy.data.objects.new("oeil", d)
    s.camera.location, s.camera.rotation_euler = (0, 0, EYE), (math.pi / 2, 0, 0)
    bpy.context.collection.objects.link(s.camera)
    return s, mats


def active(mats, d):
    """Bloc de l'exercice, avec sa cible, à d mètres. Renvoie de quoi l'enlever."""
    before = set(bpy.data.objects)
    target(block(mats, (0, d), 0, 0))
    crumbs(0, d, 0)
    return set(bpy.data.objects) - before


# --- prises de vue ------------------------------------------------------------------------------------------------

def shoot(s, name, size, samples, layers=False):
    """Calcule une image, ou relit son fichier. layers : une mesure par pixel (position, normale, couleur de la matière), sans lissage."""
    path = WORK / f"{name}.exr"
    if not path.exists():
        s.render.engine = "CYCLES"
        c, v, f = s.cycles, s.view_layers[0], s.render.image_settings
        c.device, c.samples, c.use_adaptive_sampling = "CPU", samples, False
        c.max_bounces, c.diffuse_bounces, c.glossy_bounces, c.sample_clamp_indirect = 8, 6, 4, 8
        c.caustics_reflective = c.caustics_refractive = False
        c.use_denoising, c.denoiser, c.denoising_input_passes, c.denoising_prefilter = not layers, "OPENIMAGEDENOISE", "RGB_ALBEDO_NORMAL", "ACCURATE"
        c.pixel_filter_type, c.filter_width = ("BOX", .01) if layers else ("BLACKMAN_HARRIS", 1.5)
        v.use_pass_position = v.use_pass_normal = v.use_pass_diffuse_color = layers
        f.media_type, f.file_format, f.exr_codec, f.color_depth = "MULTI_LAYER_IMAGE", "OPEN_EXR_MULTILAYER", "ZIP", "32" if layers else "16"
        s.render.resolution_x, s.render.resolution_y, s.render.resolution_percentage = *size, 100
        s.render.filepath = str(path.with_suffix(".part.exr"))
        print(f"{name} : {size[0]} x {size[1]}", flush=True)
        bpy.ops.render.render(write_still=True)
        path.with_suffix(".part.exr").rename(path)
    out = {}
    for part in OpenEXR.File(str(path), separate_channels=True).parts:
        for k, c in part.channels.items():
            _, kind, axis = k.split(".")
            out.setdefault(kind, {})[axis] = c.pixels.astype("f4")
    got = {k: np.dstack([p[a] for a in ("XYZ" if "X" in p else "RGB")]) for k, p in out.items()}
    return got if layers else got["Combined"]


def pano(s, name, span, density, samples, layers=False):
    """Vue panoramique ; span : caps puis hauteurs, en degrés."""
    d = s.camera.data
    d.type = "PANO"
    d.longitude_min, d.longitude_max, d.latitude_min, d.latitude_max = (math.radians(a) for a in span)
    return shoot(s, name, (round((span[1] - span[0]) * density), round((span[3] - span[2]) * density)), samples, layers)


def view(s, name, field, tilt, size, samples):
    """Vue ordinaire, comme dans le jeu : champ horizontal et inclinaison en degrés."""
    s.camera.data.type, s.camera.data.angle, s.camera.rotation_euler.x = "PERSP", math.radians(field), math.pi / 2 + math.radians(tilt)
    im = shoot(s, name, size, samples)
    s.camera.rotation_euler.x = math.pi / 2
    return im


def frame(d):
    """Étendue de la photo du bloc à d mètres, ombre comprise."""
    side = math.degrees(math.atan(1.15 / d))
    return -side, side, -math.degrees(math.atan(EYE / (d - .95))), math.degrees(math.atan(.72 / d))


# --- tirage -------------------------------------------------------------------------------------------------------

def coded(x):
    x = np.clip(x, 0, 1)
    return np.round(255 * np.where(x < .0031308, 12.92 * x, 1.055 * x ** (1 / 2.4) - .055)).astype("u1")


def write_jpg(path, rgb, quality=90):
    cv2.imwrite(str(path), rgb[..., ::-1], [cv2.IMWRITE_JPEG_QUALITY, quality])


def degrees_of(im, span):
    """Cap et hauteur de chaque colonne et de chaque ligne d'une vue panoramique."""
    h, w = im.shape[:2]
    return span[0] + (np.arange(w) + .5) * (span[1] - span[0]) / w, span[3] - (np.arange(h) + .5) * (span[3] - span[2]) / h


def sample(small, k, lon, lat):
    """Valeurs d'une carte du décor (k pixels par degré) aux caps et hauteurs voulus, interpolées comme dans le jeu."""
    x, y = np.meshgrid(((lon - LON[0]) * k - .5).astype("f4"), ((LAT[1] - lat) * k - .5).astype("f4"))
    return cv2.remap(small.astype("f4"), x, y, cv2.INTER_LINEAR, borderMode=cv2.BORDER_REPLICATE)


def veil(wide):
    """Léger halo des lampes dans l'objectif, au quart de la définition."""
    b = np.minimum(cv2.resize(wide, None, fx=.25, fy=.25, interpolation=cv2.INTER_AREA), 20)
    return sum(w * cv2.GaussianBlur(b, (0, 0), a * PHOTO / 4) for a, w in ((.25, .020), (1.2, .008), (5, .004)))


def beyond(wide, im, span):
    """La salle vue avec le bloc en place : il cache des lampes, et donc leur halo."""
    im = cv2.resize(im, None, fx=PHOTO / im.shape[1] * (span[1] - span[0]), fy=PHOTO / im.shape[0] * (span[3] - span[2]), interpolation=cv2.INTER_AREA)
    x, y = round((span[0] - LON[0]) * PHOTO), round((LAT[1] - span[3]) * PHOTO)
    wide = wide.copy()
    wide[y:y + im.shape[0], x:x + im.shape[1]] = im
    return wide


def on_card(im, span, d):
    """Lumière reçue par la cible, d'après sa photo : couleur aux quatre coins (en haut, puis en bas, de gauche à droite)."""
    lon, lat = (np.radians(a) for a in np.meshgrid(*degrees_of(im, span)))
    far = d - .014
    u, t = (far * np.tan(lon) / dessins.UNIT + 360) / 720, (TOP - EYE - far / np.cos(lon) * np.tan(lat)) / dessins.UNIT / 1200
    card = cv2.imread(str(WORK / "cible.png"))[..., ::-1].astype("f4") / 255
    card = cv2.GaussianBlur(np.where(card < .04045, card / 12.92, ((card + .055) / 1.055) ** 2.4).astype("f4"), (0, 0), 6)
    inside = cv2.fillPoly(np.zeros(card.shape[:2], "u1"), [np.round(np.array(dessins.OUTLINE) * card.shape[1] / 720).astype(np.int32)], 1)
    for x, y in dessins.WASHERS:
        cv2.circle(inside, (round(x * card.shape[1] / 720), round(y * card.shape[1] / 720)), 130, 0, -1)
    inside = cv2.erode(inside, np.ones((41, 41)))
    x, y = (u * card.shape[1] - .5).astype("f4"), (t * card.shape[0] - .5).astype("f4")
    seen = cv2.remap(inside, x, y, cv2.INTER_NEAREST) > 0
    got = im[seen] / cv2.remap(card, x, y, cv2.INTER_LINEAR)[seen]
    u, t = u[seen], t[seen]
    fit = np.linalg.lstsq(np.stack([(1 - u) * (1 - t), u * (1 - t), (1 - u) * t, u * t], 1), got, rcond=None)[0]
    print("  cible à %d m : lumière %s, écart %.1f %%" % (d, np.round(fit.mean(0), 3), 100 * np.std(got.mean(1) / (np.stack([(1 - u) * (1 - t), u * (1 - t), (1 - u) * t, u * t], 1) @ fit).mean(1))))
    return fit


def develop(dst, wide, close, blocks, maps, sky, thumb):
    lon, lat, v = directions(RELIEF)
    r = np.linalg.norm(maps["Position"] - (0, 0, EYE), axis=-1)
    n = maps["Normal"][..., [0, 2, 1]] * (1, 1, -1)                                # du repère de Blender à celui du jeu
    matter = maps["Diffuse Color"]
    small = cv2.resize(wide, r.shape[::-1], interpolation=cv2.INTER_AREA)
    wall = (matter.min(-1) > .4) & (np.ptp(matter, -1) < .06)
    tint = np.median(small[wall] / matter[wall], 0)                                # couleur de la lumière, relevée sur les murs clairs
    tint /= tint.mean()
    add = lambda im, span, halo: im + sample(halo, PHOTO / 4, *degrees_of(im, span))
    blocks = {d: add(im, frame(d), veil(beyond(wide, im, frame(d)))) for d, im in blocks.items()}
    halo = veil(wide)
    wide, close = add(wide, (*LON, *LAT), halo), add(close, CLOSE, halo)

    k = LIGHT
    lon2, lat2, v2 = directions(k)
    shrink = lambda a: cv2.resize(a.astype("f4"), lon2.shape[::-1], interpolation=cv2.INTER_AREA)
    Y = shrink((wide / tint).mean(-1))
    light = np.exp(smooth_light(np.minimum(Y, 40 * np.median(Y)), shrink(r), shrink(n), v2, k))
    least = np.full_like(light, 1e-3)                                              # assez forte pour les points les plus clairs
    for im, span in [(wide, (*LON, *LAT)), (close, CLOSE)] + [(im, frame(d)) for d, im in blocks.items()]:
        a, b = degrees_of(im, span)
        reach = np.ones((int(3 * im.shape[0] / (span[3] - span[2]) / k),) * 2)
        peak = cv2.dilate(np.minimum((im / tint).max(-1), WHITE), reach) / (.98 * AMAX)
        x, y = np.meshgrid(np.interp(lon2[0], a, np.arange(len(a)), -9, -9), np.interp(-lat2[:, 0], -b, np.arange(len(b)), -9, -9))
        least = np.maximum(least, cv2.remap(peak, x.astype("f4"), y.astype("f4"), cv2.INTER_NEAREST, borderMode=cv2.BORDER_CONSTANT))
    y, x = np.mgrid[-2.5:2.5:(5 * k + 1) * 1j, -2.5:2.5:(5 * k + 1) * 1j]           # en pente douce autour d'eux : un bord net se verrait
    light = np.maximum(light, np.exp(grey_dilation(np.log(least), structure=-.8 * (x * x + y * y))))
    body = shrink(matter.mean(-1)) / np.maximum(Y / light, 1e-3)                    # de la photo à la clarté réelle de la matière

    def develop_one(name, im, span):
        up = sample(light, k, *degrees_of(im, span))[..., None]
        write_jpg(dst / name, coded(np.minimum(im / tint, WHITE) / up / AMAX))

    develop_one("photo.jpg", wide, (*LON, *LAT))
    develop_one("proche.jpg", close, CLOSE)
    shown = tint ** KEEP
    corner = lambda span: [round(a, 4) for a in (span[0], span[3], span[1] - span[0], span[3] - span[2])]
    info = {"eye": EYE, "tint": [round(float(x), 3) for x in shown], "close": corner(CLOSE), "blocks": {}}
    for d, im in blocks.items():
        develop_one(f"bloc_{d}.jpg", im, frame(d))
        info["blocks"][str(d)] = {"span": corner(frame(d)), "light": [[round(float(x), 4) for x in c] for c in on_card(im, frame(d), d) * shown / tint]}
    (dst / "lieu.json").write_text(json.dumps(info) + "\n")
    save_exr(dst / "lumiere.exr", np.dstack([np.zeros_like(light), np.clip(body, 0, 4), light]))
    save_exr(dst / "relief.exr", np.dstack([np.zeros_like(r), np.zeros_like(r), r]))
    cv2.imwrite(str(dst / "normales.png"), np.round(127.5 + 127.5 * cv2.resize(n.astype("f4"), None, fx=.5, fy=.5, interpolation=cv2.INTER_AREA)[..., ::-1]).astype("u1"))
    save_exr(dst / "ciel.exr", np.roll(np.minimum(sky * shown / tint, 400), -256, axis=1)[..., ::-1])
    write_jpg(dst / "vignette.jpg", coded(tone(EXPO * thumb * shown / tint)))
    write_jpg(dst / "cible.jpg", dessins.washers(dessins.target(1536)))
    for name, im in (("trous.png", dessins.holes()), ("pastilles.png", dessins.pasters())):
        cv2.imwrite(str(dst / name), im[..., [2, 1, 0, 3]])
    print("  couleur de la lumière", np.round(tint, 3))
    print("  ", {f.name: f"{f.stat().st_size / 1e6:.1f} Mo" for f in sorted(dst.iterdir()) if f.suffix != ".import"}, flush=True)


def main():
    s, mats = scene()
    wide = pano(s, "salle", (*LON, *LAT), PHOTO, 24)
    close = pano(s, "proche", CLOSE, FINE, 32)
    maps = pano(s, "mesures", (*LON, *LAT), RELIEF, 1, True)
    sky = pano(s, "ciel", (-180, 180, -90, 90), 512 / 360, 128)
    blocks = {}
    for d in RANGES:
        extra = active(mats, d)
        blocks[d] = pano(s, f"bloc_{d}", frame(d), max(FINE, 18 * d), 16)
        if d == 10:
            thumb = view(s, "vignette", 44, -1.5, (480, 270), 160)
        for o in extra:
            bpy.data.objects.remove(o)
    dst = OUT / "stand"
    dst.mkdir(parents=True, exist_ok=True)
    develop(dst, wide, close, blocks, maps, sky, thumb)


if __name__ == "__main__":
    WORK.mkdir(parents=True, exist_ok=True)
    gather()
    if len(sys.argv) > 2:
        s, mats = scene()
        far = float(sys.argv[4])
        active(mats, far)
        (WORK / "essai.exr").unlink(missing_ok=True)
        write_jpg(sys.argv[2], coded(tone(EXPO * view(s, "essai", float(sys.argv[3]), -math.degrees(math.atan(.2 / far)), (960, 600), 12))))
    else:
        main()
