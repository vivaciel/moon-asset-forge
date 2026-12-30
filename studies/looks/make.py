"""Editable studies built with MoonAssetForge draft parts and one custom pond mesh."""

from math import cos, sin, pi
from random import Random
import json
import subprocess
import sys
from pathlib import Path

ink, milk, clay, gold = "253340", "ffe6bb", "da5134", "ffc450"


class Draft:
    def __init__(self):
        self.parts = {}
        self.keep = []
        self.rand = Random(67).uniform

    def protect(self):
        self.keep.append(next(reversed(self.parts)))

    def add(self, pos, color, **part):
        self.parts[f"p{len(self.parts):04}"] = dict(part, at=pos, color="#" + color)

    def box(self, x, y, z, w, h, d, c, **kw):
        self.add([x, y, z], c, size=[w, h, d], **kw)

    def lathe(self, x, y, z, r, h, c, profile=None, sides=12, **kw):
        if profile:
            kw["profile"] = profile
        self.add([x, y, z], c, radius=r, height=h, sides=sides, **kw)

    def poly(self, xy, z, c, depth=0.1, **kw):
        xs, ys = zip(*xy)
        self.add([(min(xs) + max(xs)) / 2, min(ys), z], c, outline=xy, depth=depth, **kw)

    def line(self, xy, z, c, width=0.025, **kw):
        xs, ys = zip(*xy)
        self.add([(min(xs) + max(xs)) / 2, min(ys), z], c, path=xy, width=width, **kw)

    def disk(self, x, y, z, r, c):
        self.poly([(x + r * cos(i * pi / 24), y + r * sin(i * pi / 24)) for i in range(48)], z, c, 0.025)

    def pine(self, x, y, z, h):
        self.box(x, y, z, 0.04 * h, h * 0.72, 0.04 * h, ink)
        for j in range(4):
            w = h * (0.25 - 0.047 * j)
            a = y + (0.11 + j * 0.19) * h
            self.poly(
                [
                    (x - w, a),
                    (x - 0.5 * w, a + 0.13 * h),
                    (x, a + 0.36 * h),
                    (x + w, a + 0.03 * h),
                    (x, a + 0.056 * h),
                ],
                z,
                ink,
                0.08,
            )

    def ridge(self, z, base, amplitude, phase=0):
        xy = [
            (
                x,
                base
                + amplitude
                * (0.55 * cos(x * 1.45 + phase) + 0.53 * sin(x * 0.66 - phase) + self.rand(-0.19, 0.19)),
            )
            for x in (i * 0.2 for i in range(-38, 39))
        ]
        self.poly([(-7.6, -6), *xy, (7.6, -6)], z, "504957")

    def silhouette(self):
        for i in range(4):
            self.ridge(-4.4 + 1.35 * i, 3.25 - i * 0.69, 0.69 + i * 0.12, i + 1)
        self.disk(0, 4.08, -5.5, 0.93, "ffffed")
        self.protect()
        # An arched viaduct with actual gaps between the piers.
        for i in range(-3, 3):
            x = i * 1.12
            arc = [(x + 0.56 + 0.452 * cos(a * pi / 16), 1.81 + 0.58 * sin(a * pi / 16)) for a in range(17)]
            self.poly([(x, 1.81), (x, 2.68), (x + 1.12, 2.68), (x + 1.12, 1.81), *arc], 1, ink, 0.38)
            self.box(x + 0.054, -3, 1, 0.108, 4.81, 0.38, ink)
            self.box(x + 1.066, -3, 1, 0.108, 4.81, 0.38, ink)
        self.box(0, 2.61, 1, 6.98, 0.13, 0.51, ink)
        for x, h, r in [
            (0, 1.28, 0.29),
            (-0.69, 0.72, 0.146),
            (0.69, 0.72, 0.146),
            (-1.1, 0.43, 0.13),
            (1.1, 0.43, 0.13),
        ]:
            self.box(x, 2.72, 0.83, 2 * r, h, 0.53, ink)
            self.lathe(
                x,
                2.72 + h,
                0.83,
                1.17 * r,
                r * 1.86,
                ink,
                [[0, 0.91], [0.15, 1], [0.46, 0.86], [0.84, 0.21], [1, 0.03]],
            )
            self.box(x, 2.72 + h, 0.83, 0.022, r * 2.8, 0.022, ink)
            self.box(x, 2.86, 1.11, 0.48 * r, 0.36 * h, 0.03, gold)
            self.protect()
        for x, y, r in [(-3.7, 4.5, 0.25), (2.98, 5.1, 0.32), (-2.31, 3.82, 0.116), (4.17, 3.5, 0.155)]:
            self.lathe(
                x, y, -0.72, r, 2.64 * r, ink, [[0, 0.2], [0.33, 0.75], [0.59, 1], [0.82, 0.79], [1, 0.18]]
            )
            self.box(x, y - r * 0.45, -0.72, r * 0.38, 0.35 * r, r * 0.3, ink)
        for side in [-1, 1]:
            self.poly(
                [(side * x, y) for x, y in [(1, -3), (3.2, 2.28), (4.1, 2.5), (5.8, 3.25), (7, -3)]], 2.5, ink
            )
            for n in range(13):
                x = self.rand(3.4, 5.74)
                self.pine(side * x, 2.11 + (x - 3.4) * 0.32, 2.65, self.rand(0.35, 1.42))
        self.ridge(3.4, -0.15, 0.8, 1)
        for x in [-1.2, -0.54, 0, 0.54, 1.2]:
            self.disk(x, 2.79, 1.33, 0.052, "ffdd82")
            self.protect()
        for j in range(-20, 21):
            self.box(j * 0.157, 2.71, 1.24, 0.015, 0.16, 0.021, ink)
        self.box(0, 2.86, 1.24, 6.35, 0.018, 0.021, ink)
        self.poly([(0, 4.8), (0.45, 4.74), (0.34, 4.68), (0.49, 4.61), (0, 4.66)], 1.1, ink, 0.02)
        self.box(0, 4.21, 1.1, 0.022, 0.59, 0.023, ink)
        for _ in range(82):
            self.box(self.rand(-6, 6), self.rand(5.39, 7.26), -5.5, 0.022, 0.025, 0.02, "ffefcc")
            self.protect()
        return [0, 0, 1], [0, 2.87, 0], 12.06

    def noir(self):
        for i in range(3):
            self.ridge(-5 + i * 1.7, 1 - i * 0.39, 0.46, i)
        for i in range(25):
            x = self.rand(-7, 7)
            z = self.rand(-4.3, -1)
            if abs(x - 1.7) < 1.64:
                continue
            dx = self.rand(-1.4, 0.8)
            r = self.rand(0.055, 0.37)
            self.poly([(x - r, -1), (x - r * 0.8 + dx, 7.32), (x + r * 0.39 + dx, 7.32), (x + r, -1)], z, ink)
            for _ in range(5):
                y = self.rand(1.9, 6.2)
                w = self.rand(-2.1, 2.3)
                u = x + dx * (y + 1) / 8.32
                self.poly(
                    [
                        (u, y),
                        (u + 0.54 * w, y + 0.54),
                        (u + w, y + 1.76),
                        (u + 0.53 * w, y + 0.67),
                        (u, y + 0.25),
                    ],
                    z,
                    ink,
                )
        self.ridge(2.65, 0.08, 0.42, 3)
        for x, z, h in [(-4.9, -1, 2.2), (-3.9, 2.1, 3.42), (-2.8, 2.1, 3.42)]:
            self.box(x, -1, z, 0.12, h + 1, 0.14, ink)
            self.box(x, h - 0.13, z, 0.13, 0.13, 0.19, ink)
        self.box(-3.35, 3.04, 2.16, 2.11, 0.145, 0.12, ink)
        self.line([(-4.85, 0.52), (-2.29, 1.72)], 2.22, ink, 0.16)
        self.line([(-2.2, 0.29), (-4.81, 1.98)], 2.2, ink, 0.116)
        for j in range(2):
            self.line(
                [
                    (-3.9 + 1.1 * j - 4 * t, 3.18 - 0.59 * sin(pi * t) + 2 * t)
                    for t in [i / 14 for i in range(15)]
                ],
                2.1,
                ink,
                0.019,
            )
        self.line([(-3.92, 3.11), (-2.78, 2.51), (-1.17, 0.96)], 2.09, ink, 0.021)
        self.line([(-6, 1.16), (-2, 1.04), (1.54, 0.81), (6, 0.92)], 1.98, ink, 0.17)
        for x in [-3, -1.23, 2.56, 4.75]:
            self.box(x, -2, 1.78, 0.21, 2.91 - x * 0.037, 0.22, ink)
        self.line([(-2.5, 0.99), (3.06, -0.22)], 1.8, ink, 0.11)
        self.line([(-3, 0.11), (2.55, 0.82)], 1.8, ink, 0.105)
        # A lantern at the edge of the clearing.
        self.disk(1.65, 1.48, 2.22, 0.118, ink)
        self.poly([(1.68, 1.43), (1.84, 1.06), (1.57, 1.09), (1.59, 1.4)], 2.18, ink)
        for dx in [-0.11, 0.07]:
            self.line([(1.69, 1.19), (1.69 + dx, 1.01), (1.72 + dx, 0.88)], 2.18, ink, 0.064)
        self.line([(1.65, 1.31), (1.51, 1.24), (1.34, 1.34)], 2.18, ink, 0.045)
        self.disk(1.33, 1.29, 2.2, 0.083, "ffffff")
        self.protect()
        self.ridge(3.8, -0.66, 0.61)
        return [0, 0, 1], [0, 2.15, 0], 10.43

    def mountains(self, peaks, blue=False):
        # Sample a warped height field, let forge/terrain triangulate the slopes.
        def hill(x, z):
            u = x + 0.137 * sin(2 * z + 1.7 * x) + 0.038 * cos(x * 8 + z * 4)
            v = z + 0.137 * sin(2.7 * x - z) + 0.04 * sin(6 * x + 2 * z)
            r = min(
                1, max(0, 0.5 + 0.23 * sin(x * 7 + z * 3) + 0.12 * cos(x * 22 - z * 3) + 0.13 * sin(x * 39 + z))
            )
            h = 0
            for a, b, y, w in peaks:
                q = ((u - a) ** 2 + 1.34 * (v - b) ** 2) / w**2
                if q < 1:
                    h = max(h, y * (1 - q ** (1.05 if blue else 1.32)) ** 2)
            return round(h * (0.945 + 0.08 * r) + min(1, h) * self.rand(-0.038, 0.038), 4)

        mesh = [[hill(i / 12, j / 10) for i in range(-90, 91)] for j in range(-60, 61)]
        self.add(
            [0, 0, 0],
            "809378" if blue else "86a49b",
            source="forge/terrain@1",
            params=dict(tile=dict(x=[15, 1 / 12, 0], z=[12, 0.1, 0], heights=mesh, roads=[])),
        )
        # Sparse ink trees grow on the same samples as the rock.
        for i in range(165):
            a = int(self.rand(23, 159))
            b = int(self.rand(12, 107))
            y = mesh[b][a]
            if y < 0.17 or y > 3.54:
                continue
            x = a / 12 - 7.5
            z = b / 10 - 6
            h = self.rand(0.15, 0.53) if blue else self.rand(0.09, 0.28)
            self.box(x, y - 0.16, z, 0.023, h + 0.16, 0.022, ink)
            for dx, dy in [(0.06, 0.73), (-0.056, 0.89), (0, 1)]:
                self.lathe(x + dx, y + dy * h, z, 0.104, 0.079, ink, [[0, 0.35], [0.32, 1], [1, 0.2]], 6)

    def wash(self):
        self.mountains(
            [
                (-6, -3, 2.98, 2.64),
                (-4.15, -3.2, 3.72, 2.3),
                (-2.4, -3.5, 4.12, 2.3),
                (-0.78, -3, 3.21, 2.1),
                (0.76, -3.62, 4.58, 2.1),
                (1.78, -3.1, 4.2, 1.78),
                (2.62, -3.21, 3.66, 1.5),
                (-5.68, -0.88, 3.75, 2),
                (-3.8, -0.67, 2.48, 1.93),
                (5.01, -2.7, 2.83, 1.21),
                (-1.45, 1.31, 2.56, 1.42),
                (-0.45, 1.47, 2.05, 1.31),
                (0.26, 1.5, 1.77, 0.9),
                (-3.1, 3, 2.23, 1.39),
                (-2.36, 3.52, 1.92, 1.31),
                (-3.75, 3.79, 1.82, 1.14),
                (5.9, 2.3, 2.62, 1.88),
                (4.98, 3.3, 2.27, 1.64),
            ]
        )
        return [0, 0.35, 1], [0, 2.3, 0], 11.8

    def mineral(self):
        self.mountains(
            [
                (-5.2, -2.5, 2.38, 2.4),
                (-4, -3.1, 3.08, 2.42),
                (-2.65, -2.8, 3.65, 3.24),
                (-1.32, -2.12, 3.33, 2.64),
                (0.21, -3, 3.3, 2.43),
                (1.04, -2.2, 2.86, 2.7),
                (4.17, -2.7, 3.12, 2.2),
                (5.7, -2, 2.1, 2.29),
                (-0.72, -0.6, 2.84, 1.9),
                (2.36, 0.43, 2.91, 2.68),
                (4.7, 1, 2.39, 2.5),
                (-4.86, 0.5, 1.54, 1.69),
                (-5.6, 3.26, 2.11, 1.95),
                (-3.7, 3.92, 1.55, 1.29),
                (0.12, 3.56, 1.46, 1.5),
                (3.18, 3.23, 2.32, 2.15),
                (5.57, 3.12, 2.16, 2.41),
            ],
            True,
        )
        for x, z in [(-1.1, 1.3), (-0.44, 1.5), (0.4, 1.72)]:
            self.house(x, 0.06, z, 0.54, 0.45, 0.52, "ffe6a7", ink)
        for i in range(16):
            x = -3.62 + i * 0.174
            y = 0.18 + 0.22 * sin(pi * i / 15)
            self.box(x, y, 1.7, 0.18, 0.065, 0.34, "bf8545")
            if i % 2 == 0:
                self.box(x, 0, 1.7, 0.045, y + 0.13, 0.06, ink)
        for j in range(35):
            x, z = self.rand(-4.1, -1.35), self.rand(0.8, 3.43)
            self.box(x, 0.083, z, self.rand(0.15, 0.85), 0.01, 0.017, "a37d45")
        self.box(0, -0.14, 0, 18, 0.20, 15, "958450")
        self.protect()
        return [0.06, 0.51, 1], [0, 1.83, 0], 11.56

    def house(self, x, y, z, w, h, d, c, roof):
        self.box(x, y, z, w, h, d, c)
        top = y + h
        self.poly(
            [(x - w * 0.6, top - 0.02), (x, top + w * 0.37), (x + w * 0.6, top - 0.02)], z, roof, d + 0.14
        )
        self.box(x, top - 0.06, z, w * 1.09, 0.06, d + 0.08, milk)
        for i in range(int((h + 0.13) / 0.51)):
            for j in [-1, 1]:
                xx = x + 0.245 * w * j
                self.box(xx, y + 0.14 + 0.51 * i, z + d / 2, 0.15 * w, 0.23, 0.05, ink)
                self.box(xx, y + 0.12 + 0.51 * i, z + d / 2 + 0.03, 0.22 * w, 0.047, 0.075, milk)
        if w >= 0.7:
            # Thin clay courses sit on the two roof planes.
            for j in range(1, 6):
                for side in [-1, 1]:
                    self.box(
                        x + side * 0.093 * w * j,
                        top + w * 0.37 - 0.059 * w * j,
                        z,
                        0.035,
                        0.025,
                        d + 0.16,
                        "c44633",
                    )
            for level in range(int((h + 0.13) / 0.51)):
                for side in [-1, 1]:
                    self.box(x + w / 2, y + 0.14 + 0.51 * level, z + 0.23 * d * side, 0.04, 0.2, 0.12, ink)
                    self.box(x + w / 2, y + 0.11 + 0.51 * level, z + 0.23 * d * side, 0.08, 0.04, 0.18, milk)
        self.box(x, top - 0.15, z + d / 2, 0.09 * w, 0.09, 0.08, milk)
        self.box(x, y, z + d / 2 + 0.01, 0.17 * w, 0.34, 0.06, "563736")
        self.box(x + 0.28 * w, top, z - 0.24 * d, w * 0.108, w * 0.39, w * 0.12, milk)

    def mini(self):
        for x, z, r in [(0, 0, 2.6), (4.37, -1, 0.85)]:
            self.lathe(x, -0.32, z, r, 0.49, "526473", sides=24)
            self.lathe(x, 0.15, z, r + 0.06, 0.13, "deb988", sides=24)
        for x, z, h, c in [
            (-1.6, 0.23, 1.4, "de565a"),
            (-0.52, 0.35, 2.15, "ffd77b"),
            (0, -0.68, 3, "8dd5d4"),
            (1.14, -0.53, 2.35, "fff2cf"),
            (0.63, 0.47, 1.6, "74b2ce"),
            (-1, 1.5, 1.28, "20bfa5"),
            (0.04, 1.56, 1.05, "e3645a"),
            (1.62, 0.8, 1.63, "ed8662"),
            (4.37, -1, 0.95, "eccaa4"),
        ]:
            self.house(x, 0.28, z, 1, h, 1, c, clay if c != "de565a" else ink)
        self.house(0.12, 3.21, -0.66, 0.71, 1.47, 0.74, "fff4dc", clay)
        self.box(0.12, 4.92, -0.66, 0.033, 0.52, 0.033, ink)
        self.poly([(0.12, 5.44), (0.66, 5.28), (0.12, 5.16)], -0.66, clay, 0.028)
        for i in range(9):
            self.box(0.82, 0.28 + i * 0.077, 2.17 - i * 0.144, 0.42, 0.084, 0.16, "cdad84")

        # A little arcade, low quays and narrow bands of reflected colour.
        for x, z, h, c in [
            (-1.81, 1.35, 0.77, "bf493a"),
            (1.44, 1.77, 0.72, "fdb741"),
            (2.09, 0.05, 1.2, "2eb69f"),
        ]:
            self.lathe(x, -0.27, z, 0.49, h + 0.55, c, sides=8)
            self.lathe(x, h + 0.28, z, 0.54, 0.39, clay, [[0, 1], [1, 0.07]], 8)
            self.box(x, h + 0.67, z, 0.027, 0.14, 0.03, ink)
            for j in range(5):
                a = j * pi / 4
                self.box(
                    x + 0.454 * cos(a), h - 0.07, z + 0.454 * sin(a), 0.124, 0.21, 0.09, ink, yaw=90 - j * 45
                )
        for j in range(17):
            a = j * pi / 16
            x, z = 2.55 * cos(a), 2.55 * sin(a)
            self.box(x, -0.26, z, 0.157, 0.28, 0.138, ink, yaw=90 - j * 11.25)
        for x, z, r in [(0, 0, 2.63), (4.37, -1, 0.9)]:
            for i in range(46):
                a = self.rand(0.16, pi - 0.16)
                radius = r + self.rand(0, 0.47)
                self.box(
                    x + radius * cos(a),
                    -0.32,
                    z + radius * sin(a),
                    self.rand(0.07, 0.42),
                    0.01,
                    0.037,
                    "6a9c99" if i % 4 else "bb9e72",
                )
        for j in range(58):
            self.box(self.rand(-7, 7), -0.076, self.rand(-3, 6), self.rand(0.2, 0.88), 0.014, 0.052, "83bfbf")
        for j in range(14):
            a = (j + 0.5) * pi / 14
            self.lathe(2.54 * cos(a), -0.075, 2.54 * sin(a), 0.07, 0.44, "7c423b")
        return [0.33, 0.31, 1], [0.98, 2.26, 0], 9.74

    def pixel(self):
        # Rotate about the centre of the finished section. With a bottom
        # anchor, pitching an outline offsets the hull by half its beam.
        shape = [
            (-3, 0),
            (-2.73, -0.52),
            (-2.23, -0.94),
            (-1.54, -1.21),
            (2.59, -1.21),
            (3, -0.84),
            (3, 0.84),
            (2.59, 1.21),
            (-1.54, 1.21),
            (-2.23, 0.94),
            (-2.73, 0.52),
        ]

        def hull(name, y, h, scale, color):
            self.parts[name] = dict(
                at=[0.5, y + h / 2, 0],
                align="center",
                color="#" + color,
                outline=[[x * scale, z * scale] for x, z in shape],
                depth=h,
                pitch=-90,
            )

        hull("keel", 0.026, 0.244, 0.935, "ffe9b7")
        hull("hull", 0.27, 0.24, 0.975, "f98625")
        hull("stripe", 0.51, 0.14, 1, clay)
        hull("deck", 0.65, 0.11, 1, "ffbd62")
        # A continuous rail follows the closed deck outline, including its bow.
        for name, y, h, w, c in [
            ("bulwark", 0.76, 0.205, 0.147, "c44025"),
            ("cap", 0.965, 0.045, 0.175, "eb5729"),
        ]:
            self.parts[name] = dict(
                at=[0.5, y + h / 2, 0],
                align="center",
                color="#" + c,
                path="deck",
                offset=0.085,
                width=w,
                depth=h,
                pitch=-90,
            )
        for i in range(7):
            z = -0.9 + i * 0.3
            xmin = -2.23 + 0.94 * abs(z)
            xmax = 3.23 - 0.3 * abs(z)
            self.box((xmin + xmax) / 2, 0.76, z, xmax - xmin, 0.012, 0.022, "ce8139")
        self.parts["cabin"] = dict(at=[1.24, 0.76, 0], size=[2.33, 1.16, 1.41], color="#ffe9c8")
        self.box(1.24, 1.89, 0, 2.66, 0.18, 1.68, "c93323")
        self.box(1.24, 2.05, 0, 2.64, 0.21, 1.17, "ef4926")
        for x in [0.45, 1.23, 2.01]:
            self.box(x, 1.2, 0.729, 0.51, 0.51, 0.075, ink)
            self.box(x, 1.19, 0.758, 0.53, 0.066, 0.077, gold)
        for z in [-0.32, 0.32]:
            self.box(0.05, 1.24, z, 0.09, 0.48, 0.49, ink)
        for j in range(10):
            a = j * pi / 5
            self.box(
                1.53 + 0.261 * cos(a),
                1.01 + 0.261 * sin(a),
                1.24,
                0.16,
                0.16,
                0.15,
                "ff4422" if j % 3 else milk,
                align="center",
                roll=j * 36,
            )
        self.lathe(0.66, 2.21, -0.05, 0.104, 0.68, "ff982a")
        self.lathe(0.66, 2.8, -0.05, 0.17, 0.1, "a54027")
        self.box(1.84, 2.22, 0.16, 0.063, 0.92, 0.066, ink)
        self.poly([(1.84, 3.14), (2.61, 2.94), (1.84, 2.72)], 0.16, "fff2b2")
        for j in range(6):
            self.box(0.13 + j * 0.43, 2.23, 0, 0.065, 0.056, 1.18, "c13223")
        self.rocks = [(-3.1, 1.91, 0.39), (-4.05, 1.34, 0.65), (-3.96, 2.7, 0.33), (3.78, -2, 0.35)]
        for x, z, r in self.rocks:
            self.lathe(x, 0.04, z, r, r * 0.9, "85514c", [[0, 0.96], [0.67, 0.9], [1, 0.51]], 7)
        for n in range(14):
            self.box(-3.57, 0.38, -6.10 + 0.29 * n, 5.6, 0.18, 0.27, "d8894a" if n % 3 else "e2984b")
        self.parts["pier"] = self.parts.popitem()[1]
        for x in [-3.22, -0.9]:
            for z in [-3.74, -2.44]:
                self.lathe(x, 0, z, 0.115, 0.9, "a75e32")
                self.lathe(x, 0.8, z, 0.14, 0.116, "ffe8bc")
        return [-0.65, 0.9, 1], [0.18, 0.81, -0.23], 8.68


def check_boat(folder):
    """Check the pitched deck and the cabin on the exported triangles."""
    names = ["keel", "hull", "stripe", "deck", "bulwark", "cap", "cabin", "pier"]
    bounds = {name: [[float("inf")] * 3, [-float("inf")] * 3] for name in names}
    ranges = iter(json.loads((folder / "preview.json").read_bytes())["faceRanges"])
    end, owner = next(ranges)
    vertices = []
    face = 0
    with (folder / "scene.obj").open() as mesh:
        for row in mesh:
            if row.startswith("v "):
                vertices.append(tuple(map(float, row.split()[1:4])))
            elif row.startswith("f "):
                if face == end:
                    end, owner = next(ranges)
                face += 1
                if owner in bounds:
                    low, high = bounds[owner]
                    for index in row.split()[1:]:
                        for axis, value in enumerate(vertices[int(index) - 1]):
                            low[axis] = min(low[axis], value)
                            high[axis] = max(high[axis], value)
    for name in names[:-1]:
        low, high = bounds[name]
        assert abs(low[2] + high[2]) < 1e-5, name
    for lower, upper in zip(names[:5], names[1:6]):
        assert abs(bounds[lower][1][1] - bounds[upper][0][1]) < 1e-5, upper
    deck, cabin = bounds["deck"], bounds["cabin"]
    assert abs(deck[1][1] - cabin[0][1]) < 1e-5
    assert bounds["pier"][1][2] < deck[0][2] < cabin[0][2] < cabin[1][2] < deck[1][2]


def study(forge, out, name):
    obj = Draft()
    eye, center, width = getattr(obj, name)()
    draft = out / (name + ".json")
    draft.write_text(json.dumps({"parts": obj.parts}))
    # Use a fixed crop, leaving the full model in scene.obj. A light
    # frame too small for the mesh is automatically refitted by build.
    cam = out / (name + "-camera")
    cam.mkdir()
    (cam / "preview.json").write_text(
        json.dumps(
            dict(
                format="forge-preview@1",
                camera=dict(eye=eye, center=center, width=width),
                light=dict(eye=[-0.55, 0.93, 0.34], center=[0, 0, 0], width=0.01),
            )
        )
    )
    if name == "pixel":
        from pond import add_pond

        base = out / "boat"
        forge(draft, base, "--like", cam)
        check_boat(base)
        draft = out / "pixel.obj"
        add_pond(base / "scene.obj", obj.parts, obj.rocks, eye, draft)
    keep = [v for key in obj.keep for v in ("--keep", key)]
    forge(draft, out / name, "--like", cam, "--art", name + "@1", *keep)


def make(cli, out):
    """Regenerate the seven framed studies and a controlled example on market.json."""
    out.mkdir(parents=True, exist_ok=False)

    def forge(*args):
        subprocess.run(["node", cli, "build", *args], check=True)

    market = out / "market"
    forge("examples/market.json", market, "--preview", "--eye", "0.68", "0.54", "1.5")
    before = (market / "scene.obj").read_bytes()
    for name in "wash mineral mini cel pixel silhouette noir".split():
        forge(market, out / ("market-" + name), "--like", market, "--art", name + "@1")
        if name == "cel":
            continue  # reuse the existing market model for the cel example
        study(forge, out, name)
    assert before == (market / "scene.obj").read_bytes()


if __name__ == "__main__":
    make(Path(sys.argv[1]), Path(sys.argv[2]))
