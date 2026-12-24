"""用登记的木桥、风车叶轮和星盘另建一座雪山天文站。"""

import json
import math
from pathlib import Path
from random import Random
import subprocess

ROOT = Path(__file__).resolve().parents[2]
OUT = ROOT / 'out/transfer'
FORGE = ROOT / '_build/native/debug/build/cmd/forge/forge.exe'


def write(file, obj):
    (OUT / file).write_text(json.dumps(obj, ensure_ascii=False, indent=2) + '\n', encoding='utf8')


assets, scene = [], []
recipe = dict(format=1, seed=126, assets=assets, scene=scene)


def register(name, **args):
    assets.append(dict(id=name, **args))
    return name


def add(rows, key, model, x=0, y=0, z=0, **args):
    rows.append(dict(id=key, asset=model, position=[x, y, z], **args))


def rgb(s):
    return list(bytes.fromhex(s))


snow, ice, navy, sky, teal, gold, red, glass = (
    'eef9ff',
    '93bbd4',
    '1b3250',
    '486688',
    '136576',
    'ffa643',
    'e5543c',
    'ffdb89',
)


def spin(r, h, c, n=32, prof=None, accent=snow, **options):
    if prof:
        options.update(profile=prof, accent=rgb(accent))
    return register(
        'part' + str(len(assets)),
        source='forge/lathe@1.0.0',
        params=dict(radius=r, height=h, color=rgb(c), sides=n, **options),
    )


def slab(w, h, d, c):
    return register(
        'tile' + str(len(assets)),
        source='forge/rounded-box@1',
        params=dict(
            width=w, height=h, depth=d, color=rgb(c), bevel=min(0.055, min(w, h, d) * 0.2), segments=1
        ),
    )


def ring(rows, key, model, r, y, count, phase=0):
    add(
        rows,
        key,
        model,
        -r,
        y,
        -r,
        rule='forge/ring@1.0.0',
        width=2 * r,
        depth=2 * r,
        params=dict(count=count, phase=phase),
    )


# 山顶积雪与山脊。
for i, (x, z, r) in enumerate([(-5, 0, 5.3), (6.2, 0, 3.95)]):
    wall = spin(
        r,
        10,
        sky,
        10,
        [[0, 1, 0], [0.47, 0.92, 0.12], [0.79, 0.82, 0.36], [0.96, 0.78, 0.52], [1, 0.8, 0.48]],
        ice,
        twist=13,
        cut=0.11,
        ribs=4,
    )
    cap = spin(r * 0.825, 0.64, ice, 12, [[0, 0.95, 0], [0.46, 1, 0.65], [0.82, 0.975, 1], [1, 0.93, 1]])
    add(scene, 'cliff' + str(i), wall, x, -10.38, z)
    add(scene, 'snow' + str(i), cap, x, -0.64, z)
# 近岩、远雪线分开处理。沿雪檐布置冰柱，保持顶面和桥头可见。
rng = Random(275)
icicle = spin(0.145, 0.82, '64b7d5', 6, [[0, 0.017, 0], [0.85, 0.83, 0.52], [1, 1, 1]])
for m, (cx, r) in enumerate([(-5, 5.3), (6.2, 3.95)]):
    for i in range(14):
        a = i * 0.449
        x, z = math.sin(a) * r * 0.692, math.cos(a) * r * 0.692
        h = rng.uniform(3.5, 6.38)
        rock = spin(
            rng.uniform(0.45, 1.16),
            h,
            '41506e',
            6,
            [[0, 0.92, 0], [0.54, 0.98, 0.2], [0.92, 0.79, 0.46], [0.94, 0.82, 0.99], [1, 0.71, 1]],
        )
        add(scene, f'rock{m}_{i}', rock, x + cx, -7.13, z, yaw=17 * i)
    for i in range(38):
        a = i * 0.1653
        scale = rng.uniform(0.38, 1.47)
        add(
            scene,
            f'frost{m}_{i}',
            icicle,
            cx + math.sin(a) * r * 0.764,
            -0.38 - 0.82 * scale,
            math.cos(a) * r * 0.764,
            scale=scale,
        )
for j, (x, z, y, r) in enumerate(
    [
        (-29, -17, 6, 16),
        (-22, -21, 4, 13),
        (-15, -14, 4.8, 12),
        (-10, -20, 2.9, 14),
        (-3, -17, 3.27, 10),
        (3, -17, 5.87, 12),
        (10, -20, 2.96, 15),
        (21, -18, 6.72, 15),
        (23, -13, 4.2, 11),
        (26, -6, 3.8, 10),
    ]
):
    hill = spin(
        r,
        y + 10,
        '52779a',
        10,
        [
            [0, 1, 0],
            [0.51, 0.55, 0.26],
            [0.63, 0.47, 0.37],
            [0.73, 0.33, 0.52],
            [0.75, 0.31, 1],
            [0.82, 0.27, 1],
            [1, 0.019, 1],
        ],
        snow,
        twist=32,
        cut=0.28,
        ribs=4,
    )
    add(scene, 'ridge' + str(j), hill, x, -10, z, yaw=j * 29)
for i, (x, z) in enumerate([(-27, 11), (-22, 4), (-27, -4), (-20, -8)]):
    add(scene, 'west' + str(i), hill, x, -10, z, yaw=i * 21)
for j, (x, y) in enumerate([(-16, 3.5), (-6, 4.25), (8, 4.9), (15, 4.1), (28, 4.3)]):
    add(
        scene,
        'horizon' + str(j),
        spin(14, y + 9, 'b6cada', 8, [[0, 1, 0], [0.6, 0.77, 0.25], [0.8, 0.48, 1], [1, 0.023, 1]]),
        x,
        -9,
        -32,
        yaw=j * 23,
    )
add(scene, 'glacier', spin(87, 0.5, 'bce5f0'), 0, -7)
# 两份独立来源。导入组合，不导入原来的摆位。
for alias, key in [
    ('bridge', 'tide:bridgeDeck'),
    ('rotor', 'tide:wheel'),
    ('plate', 'atlas:plate'),
    ('sun', 'atlas:sun'),
]:
    register(alias, ref=key + '@1')
add(scene, 'crossing', 'bridge', 1.1, -1.31, 0, yaw=90)
# 栈桥短桩在谷中悬空，承托在两侧桁架上。
truss = []
for level in [0.06, 1.21]:
    add(truss, 'beam' + str(int(-100 * level)), slab(6.42, 0.23, 0.24, navy), 0, level)
diagonal = slab(0.15, math.hypot(0.76, 1.15), 0.15, 'a8533b')
for i in range(8):
    add(
        truss,
        'brace' + str(i),
        diagonal,
        -2.86 + i * 0.76,
        0.16 if i % 2 == 0 else 1.31,
        yaw=90,
        pitch=33.46 if i % 2 == 0 else 146.54,
    )
register('truss', size=[6.64, 1.53, 0.26], children=truss)
for i, z in enumerate([-0.97, 0.97]):
    add(scene, 'truss' + str(i), 'truss', 1.1, -1.52, z)
add(scene, 'dial', 'plate', 6.08, 0, 0.46, scale=0.45)
add(scene, 'solstice', 'sun', 6.08, 0.247, 0.46, scale=0.81)
add(
    scene,
    'mast',
    spin(
        0.38,
        4.5,
        red,
        12,
        [[0, 1, 0], [0.05, 1, 0], [0.07, 0.59, 1], [0.72, 0.4, 1], [0.74, 0.4, 0], [1, 0.36, 0]],
    ),
    8.13,
    0,
    -1.45,
)
add(scene, 'pin', spin(0.22, 0.61, navy), 8.13, 4.3, -1.58, pitch=90)
add(scene, 'wind', 'rotor', 8.13, 4.3, -1.05, pitch=90, scale=0.56)

# 圆筒观测厅、窗带、铜边屋顶。
hall = []
add(
    hall,
    'skin',
    spin(
        2.54,
        3.7,
        red,
        40,
        [[0, 1, 0], [0.14, 1, 0], [0.15, 0.996, 1], [0.66, 0.996, 1], [0.67, 1, 0], [1, 1, 0]],
    ),
)
add(hall, 'windows', spin(2.56, 1.18, glass, 40), 0, 2.39)
ring(hall, 'posts', slab(0.15, 1.24, 0.16, navy), 2.685, 2.38, 20, 9)
add(hall, 'sill', spin(2.72, 0.15, navy, 40), 0, 2.28)
add(hall, 'trim', spin(2.72, 0.18, navy, 40), 0, 3.53)
add(hall, 'turntable', 'plate', 0, 3.69, scale=0.865)
ring(hall, 'crossbars', slab(0.768, 0.065, 0.09, navy), 2.96, 3.12, 20)
for sign in (-1, 1):
    a = math.radians(47 * sign)
    for frame, r, h, c, d in [
        ('ring', 0.432, 0.21, navy, 2.447),
        ('window', 0.328, 0.23, glass, 2.457),
        ('bar', 0.054, 0.26, gold, 2.465),
    ]:
        add(
            hall,
            frame + str(sign),
            spin(r, h, c, 16),
            math.sin(a) * d,
            1.37,
            math.cos(a) * d,
            yaw=sign * 47,
            pitch=90,
        )
# 朝桥面悬挂钟盘，复用原有刻度和胶木旋钮。
add(hall, 'clock', 'plate', 2.45, 1.36, 0, yaw=90, pitch=90, scale=0.174)
add(hall, 'hand', slab(0.052, 0.45, 0.065, red), 2.608, 1.36, 0, pitch=-48)
add(hall, 'short', slab(0.071, 0.32, 0.073, gold), 2.637, 1.36, 0, pitch=58)
add(hall, 'axle', spin(0.075, 0.16, gold), 2.55, 1.36, 0, yaw=90, pitch=90)
add(hall, 'porch', slab(1.64, 2.24, 0.55, navy), 0, 0, 2.53)
add(hall, 'door', slab(1.32, 2.08, 0.24, red), 0, 0, 2.78)
add(hall, 'port', spin(0.37, 0.12, gold, bore=0.74), 0, 1.43, 2.87, pitch=90)
add(hall, 'pane', spin(0.31, 0.1, glass), 0, 1.43, 2.86, pitch=90)
add(
    hall,
    'handle',
    register('lock', source='studio/dial@1', params=dict(radius=0.12, angle=42)),
    0.435,
    0.85,
    2.89,
    pitch=90,
)
add(hall, 'step', slab(1.82, 0.19, 0.64, sky), 0, -0.09, 3.03)
add(hall, 'hood', slab(2, 0.21, 1.08, navy), 0, 2.16, 2.72)
dome = [[i / 12, max(0.016, math.sqrt(1 - (i / 12) ** 2)), i / 20] for i in range(13)]
add(hall, 'cap', spin(2.77, 2.75, teal, 64, dome, '69bbbd', ribs=16, cut=0.03), 0, 4.13)
add(hall, 'crown', spin(0.49, 0.16, gold), 0, 6.84)
add(hall, 'parallel', spin(1.61, 0.064, gold, 48, bore=0.81), 0, 6.375)
add(hall, 'pin', spin(0.11, 0.63, navy), 0, 6.96)
add(
    hall,
    'star',
    register('bead', ref='atlas:body@1', params=dict(color=rgb(gold), accent=rgb(red))),
    0,
    7.35,
    scale=0.5,
)
add(hall, 'lip', spin(2.88, 0.2, gold, 48), 0, 4.18)
scope = []
for j, (r, h, c, y, b) in enumerate(
    [
        (1.02, 0.53, navy, 2.42, 0),
        (0.86, 0.22, gold, 2.9, 0),
        (0.69, 2.5, snow, 3, 0),
        (0.74, 0.24, red, 3.42, 0),
        (0.735, 0.15, gold, 4.9, 0),
        (0.84, 0.75, navy, 5.34, 0),
        (0.94, 0.42, gold, 5.99, 0.79),
        (0.71, 0.17, '21698c', 6.03, 0),
    ]
):
    add(scope, 'tube' + str(j), spin(r, h, c, bore=b), 0, y)
add(scope, 'bezel', spin(0.746, 0.09, navy, 32, bore=0.91), 0, 6.128)
add(scope, 'reflection', spin(0.152, 0.016, 'beeeff', 16), -0.21, 6.201, -0.32)
add(scope, 'glimmer', spin(0.068, 0.016, 'beeeff', 16), -0.47, 6.201, -0.175)
ring(scope, 'collar', spin(0.052, 0.084, snow, 6), 0.89, 6.38, 12, 15)
add(hall, 'telescope', register('scope', children=scope, radius=1.05), 0, 4.15, 0, yaw=-52, pitch=54)
add(scene, 'observatory', register('hall', children=hall, radius=6.4), -5.22, 0, -0.67)
fir = []
add(fir, 'root', spin(0.19, 1, '674251', 7))
for i in range(3):
    add(
        fir,
        'branch' + str(i),
        spin(
            1 - 0.18 * i,
            1.67,
            '12535d',
            9,
            [
                [0, 0.83, 0],
                [0.09, 1, 0],
                [0.28, 0.81, 0.15],
                [0.29, 0.85, 1],
                [0.37, 0.84, 1],
                [1, 0.02, 1],
            ],
        ),
        0,
        0.39 + 0.7 * i,
    )
register('fir', radius=1, children=fir)
for j, (x, z, s) in enumerate(
    [
        (-8.2, -1, 1.12),
        (-8.3, 0.96, 0.94),
        (-7.69, 2.24, 0.42),
        (-2.14, -1.99, 0.65),
        (4.84, -1.67, 0.81),
        (8.42, 0.48, 0.65),
        (8.05, 1.57, 0.46),
    ]
):
    add(scene, 'fir' + str(j), 'fir', x, -0.03, z, scale=s)
# 从桥头到门廊的石板，按折线等距，不把摆位写成循环。
recipe['spaces'] = [
    dict(
        id='trail',
        points=[
            [-1.98, -0.026, 0.56],
            [-2.32, -0.026, 1.11],
            [-3.18, -0.026, 1.94],
            [-4.23, -0.026, 2.42],
        ],
    )
]
scene.append(
    dict(
        id='path',
        rule='studio/along@1',
        space='trail',
        asset=slab(0.776, 0.067, 0.329, '8ea0b3'),
        params=dict(spacing=0.424),
    )
)
drift = spin(0.52, 0.42, 'd7f2ff', 10, [[0, 0.94, 0], [0.24, 1, 0], [0.74, 0.72, 1], [1, 0.24, 1]])
for i, (x, z, s) in enumerate(
    [
        (-8, 1.46, 0.88),
        (-7.34, 2.69, 0.72),
        (-7, 2.52, 0.57),
        (-6.45, 2.41, 0.35),
        (-2.63, -1.75, 0.78),
        (-1.9, -1.33, 0.57),
        (8.5, 0.91, 0.52),
        (7.82, 1.76, 0.67),
        (7.46, 1.93, 0.46),
        (4.47, -1.58, 0.64),
    ]
):
    add(scene, 'bank' + str(i), drift, x, -0.08, z, scale=s)
OUT.mkdir(exist_ok=True, parents=True)
write('recipe.json', recipe)
subprocess.run([FORGE, 'check', OUT / 'recipe.json'], cwd=ROOT, check=True)
for operation in ('build', 'pack'):
    subprocess.run([FORGE, operation, OUT / 'recipe.json', OUT], cwd=ROOT, check=True)
views = [
    ('冬至岭', [-3.6, 9.3, 28], [-0.57, 2.25, 0], 32),
    ('过桥', [3.69, 1.48, 0.04], [-5.11, 2.7, -0.3], 60),
    ('观星', [-13, 5.2, 13], [-4.6, 4.14, 0], 47),
    ('首稿机位', [8, 11.5, 27], [-0.55, 2, 0], 33),
]
write(
    'story.json',
    dict(
        title='冬至岭天文站',
        project='solstice',
        stages=[
            dict(id='ridge', title='冬至岭', summary='过雪谷栈桥，看冬至日太阳轨迹。', pack='pack.json')
        ],
        views=[dict(name=n, eye=e, target=t, fov=f) for n, e, t, f in views],
    ),
)
