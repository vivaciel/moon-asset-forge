"""莓铃湾。只写配方，几何、排布、实例编辑和导出由本仓库 forge 执行。"""
import json
import math
from pathlib import Path
from random import Random
import subprocess

ROOT = Path(__file__).resolve().parents[2]
OUT = ROOT / 'out/tide'
FORGE = ROOT / '_build/native/debug/build/cmd/forge/forge.exe'
WATER, FOAM, AQUA = '58bacc', 'ecfff7', '8adfd8'
CREAM, MILK, GOLD, PEACH = 'ffedc4', 'fff5e0', 'fbb961', 'ffbb93'
JAM, ROSE, PINK = 'b53f62', 'ec6373', 'ff97a2'
INK, TEAL, MINT, GLASS = '3e4661', '397a82', '79c6ad', '467790'
WOOD, CLAY, SAND = '945966', 'd88d74', 'f3c995'
LEAF, SPRUCE = '66ae88', '3e877c'
GROUND = 1.15
EYE, AIM = [17, 2.85, 2], [-15, 5.7, -4]
VIEWS = [
    ('全景', [10, 31, 46], [1.24, 2.3, 0], 35),
    ('进镇', EYE, AIM, 51),
    ('露台', [5.54, 4.37, 18.41], [10.13, 3.66, 8.8], 43),
    ('港湾', [-2.44, 5.66, 18.73], [1.92, 2.85, 3], 46),
    ('俯视', [0, 61, -1.99], [0, 0, -2], 42),
]
FINISHES = {'water': .42, 'leaf': .86, 'plaster': .85, 'wood': .78,
            'slate': .74, 'glaze': .33}
STORY = dict(project='tide', title='莓铃湾', stages=[], labels={},
             finishes={k: k for k in FINISHES},
             views=[dict(name=n, eye=e, target=t, fov=f) for n, e, t, f in VIEWS])
DATA = dict(format=1, seed=1225, assets=[], spaces=[], scene=[], edits=[])
STYLE = dict(materials={k: dict(roughness=v) for k, v in FINISHES.items()}, assets={})
SCENE = DATA['scene']
SHAPES = {}


def write(path, obj):
    path.write_text(json.dumps(obj, ensure_ascii=False, indent=2) + '\n', encoding='utf8')


def stage(title, summary):
    key = f"s{len(STORY['stages'])+1}"
    folder = OUT / key
    folder.mkdir(parents=True, exist_ok=True)
    recipe, style = folder/'recipe.json', folder/'style.json'
    write(recipe, DATA)
    write(style, STYLE)
    subprocess.run([FORGE, 'build', recipe, folder], cwd=ROOT, check=True)
    subprocess.run([FORGE, 'pack', recipe, folder, style], cwd=ROOT, check=True)
    STORY['stages'].append(dict(id=key, title=title, summary=summary, pack=key+'/pack.json'))


def rgb(color):
    return list(bytes.fromhex(color))


def asset(key, finish=None, **definition):
    DATA['assets'].append(dict(id=key, **definition))
    if finish:
        STYLE['assets'][key] = dict(material=finish)
    return key


def shape(name, source, finish=None, **params):
    # 形状和材质相同的部件共享预设。业务 ID 写在摆放和组合上。
    token = source, finish, repr(params)
    if token not in SHAPES:
        SHAPES[token] = asset(f'{name}{len(SHAPES)}', finish, source=source, params=params)
    return SHAPES[token]


def box(w, h, d, color, bevel=0, finish=None):
    if bevel:
        return shape('soft', 'forge/rounded-box@1', finish, width=w, height=h, depth=d,
                     bevel=bevel, segments=1, color=rgb(color))
    return shape('block', 'forge/block@1', finish, size=[w, h, d], color=rgb(color))


def turn(r, h, color, sides=12, profile=None, accent=None, finish=None, **params):
    if profile:
        params['profile'] = profile
    if accent:
        params['accent'] = rgb(accent)
    return shape('turned', 'forge/lathe@1.0.0', finish, radius=r, height=h,
                 sides=sides, color=rgb(color), **params)


def place(rows, key, model, x=0, y=0, z=0, yaw=0, pitch=0, scale=1, **options):
    for name, value, default in [('yaw', yaw, 0), ('pitch', pitch, 0), ('scale', scale, 1)]:
        if value != default:
            options[name] = round(value, 5)
    rows.append(dict(id=key, asset=model, position=[round(n, 5) for n in (x, y, z)], **options))


def site(key, label, model, *args, **options):
    STORY['labels'][key] = label
    place(SCENE, key, model, *args, **options)


def ball(r, h, color, light, finish='leaf'):
    return turn(r, h, color, 9, [[0, .15, 0], [.14, .72, 0], [.43, 1, .25],
                [.69, .95, .48], [.9, .66, .8], [1, .25, 1]], light, finish)


def coast():
    # 浅滩、浪边与岩层共用一份海岸表。岸线略高低错开，让重叠的草地不争同一深度。
    site('sea', '潮水', turn(58, .225, WATER, 64, finish='water'), 0, -.45, 0, scale=2)
    islands = [
        ('port', '码头坡', 5, -4.7, 12, GROUND), ('bell', '灯塔岬', -15, -4, 4.75, 1.35),
        ('east', '玫瑰滩', 13, 4.6, 9.4, 1.17), ('west', '小渔市', -2, .6, 4.5, 1.16),
        ('north', '风车台地', 7, -11.5, 5.6, 3.8), ('reef', '白石礁', -13.2, 4.7, 1.55, .78),
        ('far', '外湾', -8, -20, 3.9, 1.45), ('shoal', '小沙洲', 20, -12, 2.7, 1.02),
    ]
    for i, (name, label, x, z, r, h) in enumerate(islands):
        if name!='north':
            for j, (step, color) in enumerate([(3.4, '71cfd4'), (1.7, AQUA), (.6, FOAM), (.42, 'ffe3ae')]):
                shore = turn(r+step, .12, color, 32, finish='water' if j<2 else None,
                             cut=.04, ribs=7)
                place(SCENE, f'{name}Tide{j}', shore, x, -.11+j*.024+i*.002, z, i*23)
        cliff = turn(r+.18, h+.16, 'bc8382', 32,
                     [[0, 1, 0], [.25, .994, .39], [.83, .944, .78], [1, .914, 1]], 'ffd598',
                     cut=.025, ribs=5)
        site(name, label, cliff, x, -.2, z, i*23)
        turf = turn(r, .24, '75aa7a', 32, [[0, .948, 0], [.37, .969, .25],
                    [.88, .965, .85], [1, .936, 1]], 'bcda84', 'leaf', cut=.022, ribs=5)
        place(SCENE, name+'Grass', turf, x, h-.24, z, i*23)
    rng = Random(955)
    rocks = [turn(1, .97, c, 7, [[0, .94, 0], [.42, 1, .3], [.94, .62, 1], [1, .35, 1]],
                  edge, 'slate', twist=18) for c, edge in [('856b85', 'c9929e'), ('72758b', 'afa6af')]]
    for n, (x, z, k) in enumerate([(-17, .4, 1), (-19, -2, 1.3), (-10, -5, .71), (-13.6, 5.6, .77),
             (-15, 4, .55), (-20, -7, 1.2), (-5, 3, .75), (6, 7, .69), (16, 13, .93), (21, 8, 1.1),
             (21, 2, 1.35), (19, -11, 1.1), (-6, -17, 1.2), (-4, -12, .8), (15, -7, 1.15)]):
        for j in range(5):
            s = k*(1.32 if j==0 else rng.uniform(.26, .88))
            place(SCENE, f'rock{n}_{j}', rng.choice(rocks), x+rng.uniform(-1, 1)*k,
                  -.13, z+rng.uniform(-1, 1)*k, rng.randrange(360), scale=s)
    # 疏密不同的短浪线，避免把纯色海面做成棋盘。
    ripples = [box(1.2, .016, .09, c) for c in [FOAM, 'a7e7e5', '98dee2']]
    for i in range(285):
        x, z = rng.uniform(-34, 32), rng.uniform(-36, 28)
        if any(math.hypot(x-a, z-b) < r+.6 for _, _, a, b, r, _ in islands):
            continue
        scale = rng.uniform(.28, 1.5)
        place(SCENE, f'wake{i}', rng.choice(ripples), x, .057, z, 10+rng.randint(-5, 5), scale=scale)
        if i%4==0:
            place(SCENE, f'foam{i}', ripples[0], x+.48, .056, z+.29, 10, scale=scale*.52)


def lane(key, points, width, layer):
    # 接头处依顺序错开数毫米，避免两路共面。
    level = .002 * layer
    for i, ((x, z), (a, b)) in enumerate(zip(points, points[1:])):
        length = math.hypot(a-x, b-z)
        place(SCENE, f'{key}Path{i}', box(width, .08, length, 'f5d29f'), (x+a)/2, 1.112+level+i*.0004,
              (z+b)/2, math.degrees(math.atan2(a-x, b-z)))
    for i, (x, z) in enumerate(points):
        place(SCENE, f'{key}Joint{i}', turn(width/2, .08, 'f5d29f', 16), x, 1.123+level+i*.0004, z)


def streets():
    lane('signal', [(-5.5, -2.22), (1, -1), (8, .31), (13, 1.25), (18, 2.19)], 2.44, 0)
    lane('quay', [(2, -.81), (2.2, 2), (2, 5.91)], 1.65, 1)
    lane('rose', [(5.8, -.1), (5.5, 2.4), (6.18, 5.6), (7.6, 9)], 1.48, 2)
    lane('orchard', [(13.4, 1.4), (13.9, 4.7), (14.24, 8.9), (11.3, 10.7)], 1.4, 3)
    lane('hill', [(2, -.85), (2, -1.92), (2.96, -3.09)], 1.32, 4)
    for i in range(15):
        h = .22+(i*2.45/14)
        place(SCENE, f'step{i}', box(1.62, h, .32, 'eed0ad', .025), 2.96+i*.18, 1.14, -3.09-i*.245, -36)
    place(SCENE, 'lampWalk', box(4.3, .13, 1.66, SAND), -12.93, 1.26, -3.61, -10.6)
    # 木栈桥用一排相同规格的板，桥、码头、露台共享用材。
    plank = box(2.12, .16, .36, 'cb886f', .021, 'wood')
    post = turn(.115, 1.82, WOOD, 9, [[0, 1, 0], [.83, 1, 0], [.84, 1, 1], [.98, 1, 1], [1, .82, 1]], CREAM, 'wood')
    for key, label, x, z, y, yaw, count in [
           ('bridge', '跨湾木桥', -8.50, -2.78, 1.36, 79.38, 16),
           ('pier', '轮渡栈道', 2, 9.67, 1.16, 0, 21), ('jetty', '系船栈道', -.6, 12.55, 1.161, 90, 9)]:
        length = count*.38
        deck = []
        place(deck, 'boards', plank, -1.06, y-.16, -length/2, rule='forge/pave@1.0.0',
              width=2.12, depth=length, params=dict(gap=.02))
        for side in [-1, 1]:
            for i in range(0, count, 4):
                place(deck, f'pile{side}_{i}', post, side*.97, 0, -length/2+.18+i*.38)
            if key=='bridge':
                place(deck, f'rail{side}', box(.09, .11, length, WOOD, .02, 'wood'), side*.97, 1.78)
        site(key, label, asset(key+'Deck', size=[2.32, 1.92, length+.02], children=deck), x, 0, z, yaw)


def porthole(rows, key, x, y, z, r, yaw=0):
    place(rows, key+'Glass', turn(r, .088, GLASS, 16, finish='glaze'), x, y, z, yaw, 90)
    place(rows, key+'Trim', turn(r*1.18, .145, CREAM, 16, bore=.78), x, y, z, yaw, 90)


def landmarks():
    lamp = []
    shell = [[0, 1, 0], [.09, 1, 0], [.095, .95, 1], [.29, .87, 1], [.295, .87, 0],
             [.475, .81, 0], [.48, .81, 1], [.67, .756, 1], [.675, .756, 0],
             [.86, .705, 0], [.865, .705, 1], [.96, .68, 1], [1, .82, 1]]
    place(lamp, 'tower', turn(1.81, 7.57, ROSE, 24, shell, MILK, 'plaster'))
    for i, (y, r) in enumerate([(1.6, 1.61), (4.17, 1.4), (6.85, 1.20)]):
        porthole(lamp, 'port'+str(i), 0, y, r, .245)
    place(lamp, 'door', box(.98, 1.83, .29, TEAL, .075), 1.67, 0, 0, 90)
    place(lamp, 'fan', turn(.49, .22, TEAL, 16), 1.6, 1.8, 0, 90, 90)
    porthole(lamp, 'entry', 1.73, 1.65, 0, .25, 90)
    place(lamp, 'gallery', turn(2, .42, INK, 24, [[0, .75, 0], [.69, 1, 0], [1, .99, 1]], TEAL), 0, 7.53)
    for i, (y, r, h, c) in enumerate([(7.92, 1.21, .31, INK), (9.82, 1.34, .22, INK),
                                    (10.02, 1.58, .17, CREAM), (11.42, .095, 1.05, INK)]):
        place(lamp, 'housing'+str(i), turn(r, h, c, 24), 0, y)
    place(lamp, 'lens', turn(1.045, 1.65, 'ffb337', 20, [[0, 1, 0], [.33, 1, 1], [.66, 1, 1], [1, 1, 0]],
                          'fff59d', 'glaze'), 0, 8.19)
    for key, r, y, h, count in [('rail', 1.84, 7.94, .84, 18), ('rib', 1.06, 8.21, 1.66, 8)]:
        place(lamp, key, turn(.044, h, INK, 6), -r-.044, y, -r-.044, rule='forge/ring@1.0.0',
              width=2*r+.088, depth=2*r+.088, params=dict(count=count, phase=8))
    for i, y in enumerate([8.28, 8.74]):
        place(lamp, 'ledge'+str(i), turn(1.9, .07, INK, 24, bore=.94), 0, y)
    roof = [[0, .98, 0], [.15, 1, .29], [.36, .65, .53], [.91, .21, .61], [1, .15, .71]]
    place(lamp, 'spire', turn(1.59, 1.53, JAM, 24, roof, ROSE, 'slate'), 0, 10.17)
    place(lamp, 'vane', ball(.21, .42, GOLD, CREAM, 'glaze'), 0, 12.38)
    place(lamp, 'pennant', box(1.11, .52, .054, ROSE), .567, 11.94)
    site('beacon', '莓铃灯塔', asset('beaconTower', radius=2.05, children=lamp), -15, 1.35, -4)
    STORY['labels']['beacon/lens'] = '灯塔透镜'

    mill = []
    place(mill, 'tower', turn(1.98, 5.46, PEACH, 16, [[0, 1, 0], [.17, .93, .35], [.94, .68, 1], [1, .72, 1]],
                          CREAM, 'plaster'))
    place(mill, 'skirt', turn(2.02, .39, WOOD, 16), 0, 0)
    place(mill, 'eave', turn(1.75, .26, JAM, 16), 0, 5.43)
    place(mill, 'cap', turn(1.89, 1.98, ROSE, 16, roof, PINK, 'slate'), 0, 5.67)
    place(mill, 'door', box(.96, 1.6, .24, TEAL, .05), 0, 0, 1.91)
    porthole(mill, 'round', .88, 2.41, 1.34, .34, 32)
    wheel = []
    for i in range(4):
        a = 29+90*i
        def arm(name, r, w, h, d, color, level=.12):
            place(wheel, f'{name}{i}', box(w, h, d, color), r*math.sin(math.radians(a)),
                  level, r*math.cos(math.radians(a)), a)
        arm('beam', 1.85, .155, .14, 3.69, WOOD, 0)
        arm('sail', 2.49, .66, .096, 2.25, MILK)
        arm('tip', 3.46, .68, .11, .24, ROSE, .135)
        for j in range(4):
            arm(f'slat{j}_', 1.46+j*.47, .68, .052, .05, SAND, .214)
        arm('spar', 2.49, .066, .056, 2.25, WOOD, .216)
    place(wheel, 'boss', turn(.45, .38, JAM, 12), 0, 0)
    place(wheel, 'pin', turn(.24, .41, GOLD, 12), 0, 0)
    place(mill, 'wind', asset('wheel', radius=3.8, children=wheel), 0, 4.42, 1.95, pitch=90)
    site('mill', '山上的面粉坊', asset('windmill', radius=4.6, children=mill), 7.76, 3.8, -11.62, -17)


def gable(name, wall, roof, upper=False):
    # 菱形截面半埋进墙壳，45° 双坡从同一檐高派生。门脸与楼窗沿用港区项目。
    h = 4.18 if upper else 2.68
    house = []
    place(house, 'walls', box(3.3, h, 2.46, wall, .025, 'plaster'))
    place(house, 'front', 'shopfront')
    if upper:
        place(house, 'upstairs', 'upper', 0, 2.74)
        place(house, 'frieze', box(3.51, .14, 2.59, CREAM), 0, 2.48)
    place(house, 'gable', box(2.43, 2.33, 2.33, wall, finish='plaster'), -.824, h-.824, 0, 90, 45)
    porthole(house, 'attic', 0, h+.59, 1.18, .33)
    for side in (-1, 1):
        place(house, 'eave'+str(side), box(3.19, .16, 2.82, CREAM, .024),
              side*.99, h+.654, 0, 90, 45*side)
        place(house, 'roof'+str(side), box(3.27, .22, 2.88, roof, .036, 'slate'),
              side*1.09, h+.75, 0, 90, 45*side)
        for j in range(5):
            x = .47+j*.385
            place(house, f'tile{side}_{j}', box(3.14, .046, .07, roof), side*x, h+2.17-x, 0, 90, 45*side)
        for j in range(5):
            x = -1.53+j*.68+(.34 if side==1 else 0)
            color = roof if side==-1 else CREAM
            place(house, f'awning{side}_{j}', box(.34, .096, .56, color, .019),
                  x, 1.61, 1.395, 0, 15)
            place(house, f'hem{side}_{j}', box(.34, .2, .09, color, .025), x, 1.41, 1.644)
        porthole(house, 'side'+str(side), side*1.64, 1.51, 0, .36, side*90)
    place(house, 'spine', box(3.37, .17, .22, roof, .055), 0, h+1.98, 0, 90)
    place(house, 'stack', box(.43, 1.68, .49, WOOD, .026), -.98, h+.72, -.47)
    place(house, 'brick', box(.55, .22, .6, CREAM, .033), -.98, h+2.24, -.47)
    return asset(name, size=[4.74, h+2.55, 3.72], children=house)


def village():
    for model in ['shopfront', 'upper', 'boat', 'mint', 'ivory', 'boulevard']:
        asset(model, ref='harbor:'+model+'@1')
    gable('honey', GOLD, ROSE)
    gable('blueberry', 'aacdd9', '665f90', True)
    gable('rose', 'f99e8c', JAM, True)
    gable('milk', CREAM, TEAL)
    for key, label, model, x, y, z, yaw, s in [
        ('sugar', '奶糖屋', 'honey', -4.15, 1.15, -5.9, 5, .79),
        ('post', '邮政所', 'rose', .11, 1.15, -5.15, -4, .96),
        ('bakery', '风车面包房', 'mint', -.8, 1.15, -9.24, 22, 1.06),
        ('loom', '织布屋', 'milk', 4.43, 3.8, -11.36, 6, .70),
        ('florist', '花店', 'blueberry', 6.55, 1.15, -3.52, -8, .93),
        ('hotel', '白帆旅馆', 'ivory', 12.02, 1.15, -3.5, -19, 1.16),
        ('tarts', '果挞屋', 'honey', 16.75, 1.17, 5.94, -30, 1.03),
        ('fisher', '鱼铺', 'mint', -3.31, 1.16, 1.38, 14, .87),
        ('fruit', '果子屋', 'honey', .25, 1.16, 2.37, 6, .78),
        ('keeper', '守塔人小屋', 'milk', -17.99, 1.35, -3.29, 23, .64),
    ]:
        site(key, label, model, x, y, z, yaw, scale=s)
    site('ferry', '早班船', 'boat', -.48, .025, 8.83, -6, scale=1.34)
    site('tug', '小拖轮', 'boat', -11.67, .031, 8.24, 69)
    # 三株同一条规则。中株挡住进镇时的塔灯，下一稿只改它的树高。
    asset('linden', 'leaf', source='forge/tree@1.0.0', params=dict(
        radius=1.24, height=5.1, taper=.21, crownColor=rgb('85c575'), trunkColor=rgb(WOOD)))
    DATA['spaces'].append(dict(id='allee', points=[[10, 1.17, -1.7], [10, 1.17, 4.7]]))
    site('avenue', '香樟行道树', 'linden', rule='studio/along@1', space='allee', params=dict(spacing=3.2))
    STORY['labels']['avenue/mark1']='进镇路口的香樟'


def coffeehouse():
    # 露台比岸边多伸出一截，所有桩脚都从海平面起算。
    for key in ['insignia', 'window', 'table', 'menu', 'plant', 'pastries', 'pendant']:
        asset('cafe'+key.title(), ref='cafe:'+key+'@1')
    base = []
    place(base, 'floor', box(6.48, .22, 5.16, WOOD, .034, 'wood'), 0, 1.09, 1.87)
    place(base, 'boards', box(6.52, .062, .265, 'dda780', .007, 'wood'), -3.26, 1.31, 1.41,
          width=6.52, depth=3.055, rule='forge/pave@1.0.0', params=dict(gap=.012))
    for i, x in enumerate([-3, -1.55, 0, 1.55, 3]):
        place(base, f'pier{i}', turn(.13, 1.15, WOOD, 10, finish='wood'), x, 0, 4.23)
    y = 1.37
    place(base, 'house', box(4.92, 3.12, 3.06, 'fda9a2', .042, 'plaster'), 0, 1.15)
    place(base, 'gable', box(3.03, 3.501, 3.501, 'ffe2bb', finish='plaster'), -1.238, 3.111, 0, 90, 45)
    place(base, 'crown', box(3.81, .25, .265, JAM, .055), 0, 6.91, 0, 90)
    for s in [-1, 1]:
        place(base, f'slope{s}', box(3.66, .24, 3.94, ROSE, .03, 'slate'), s*1.43, 5.47, 0, 90, 45*s)
        for j in range(8):
            x = .33+j*.33
            place(base, f'tile{s}_{j}', box(3.71, .075, .11, JAM, .024), s*x, 7.213-x, 0, 90, 45*s)
        place(base, f'trim{s}', box(.15, .239, 3.97, CREAM, .02), s*1.366, 5.35, 1.873, 90, 45*s)
        place(base, f'jamb{s}', box(.18, 2.9, .22, CREAM, .04), s*2.365, 1.17, 1.53)
        place(base, f'bay{s}', box(1.37, 1.66, .16, TEAL, .054), s*1.46, y+.24, 1.54)
        place(base, f'glass{s}', box(1.19, 1.51, .08, GLASS, .025, 'glaze'), s*1.46, y+.322, 1.605)
        place(base, f'bar{s}', box(1.22, .07, .16, CREAM), s*1.46, y+1.27, 1.63)
        place(base, f'centre{s}', box(.068, 1.52, .16, CREAM), s*1.46, y+.32, 1.63)
        place(base, f'sill{s}', box(1.63, .14, .47, CREAM, .024), s*1.46, y+.27, 1.73)
        porthole(base, f'side{s}', s*2.44, 2.68, 0, .53, s*90)
        place(base, f'sconce{s}', 'cafePendant', s*2.135, 3.01, 1.84, scale=.5)
    place(base, 'door', box(1.08, 1.97, .21, TEAL, .041), 0, y, 1.56)
    place(base, 'fanlight', turn(.54, .19, TEAL, 18), 0, y+1.96, 1.46, 0, 90)
    porthole(base, 'pane', 0, y+1.39, 1.63, .35)
    place(base, 'latch', ball(.074, .15, GOLD, CREAM, 'glaze'), .335, y+.71, 1.724)
    place(base, 'chimney', box(.55, 2.05, .61, WOOD, .035), 1.51, 4.71, -.7)
    place(base, 'lip', box(.69, .24, .75, CREAM, .045), 1.51, 6.63, -.7)
    for j in range(13):
        x = (j-6)*.395
        color = JAM if j%2==0 else MILK
        place(base, f'stripe{j}', box(.395, .12, .89, color, .022), x, 3.829, 1.948, 0, 22)
        place(base, f'hem{j}', turn(.1975, .11, color, 16), x, 3.7, 2.31, 0, 90)
    place(base, 'sign', 'cafeInsignia', 0, 4.49, 1.548, scale=1.21)
    # 金边深莓色底牌，四个字母由小木条拼成。
    place(base, 'frame', box(2.89, .73, .14, GOLD, .053), 0, 3.976, 1.57)
    place(base, 'board', box(2.77, .64, .076, JAM, .026), 0, 4.02, 1.66)
    for i, strokes in enumerate(('tlb', 'tlrm', 'tlm', 'tlmb')):
        for pen in strokes:
            x = (i-1.5)*.594
            dx, dy, w, h = {'t':(0, .196, .36, .074), 'm':(0, 0, .36, .073),
                         'b':(0, -.196, .36, .075), 'l':(-.154, 0, .075, .39),
                         'r':(.154, 0, .075, .39)}[pen]
            place(base, f'letter{i}{pen}', box(w, h, .044, CREAM, .013), x+dx, 4.339+dy-h/2, 1.713)
    place(base, 'loaves', 'cafePastries', -1.46, y+.41, 1.805, scale=.69)
    place(base, 'menu', 'cafeMenu', 1.47, y+.45, 1.77, scale=.80)
    for s in [-1, 1]:
        place(base, f'plant{s}', 'cafePlant', s*2.82, y, 1.85, scale=.69)
        place(base, f'post{s}', box(.095, .83, .095, CREAM), s*3.11, y, 4.29)
        place(base, f'rail{s}', box(1.68, .096, .114, TEAL, .021), s*2.35, y+.81, 4.29)
        for j in range(6):
            place(base, f'spindle{s}_{j}', box(.059, .81, .059, CREAM), s*(1.57+.248*j), y, 4.29)
    place(base, 'seaTable', 'cafeWindow', -1.69, y, 3.16, -8)
    place(base, 'sunTable', 'cafeTable', 1.69, y, 3.19, 14)
    shade = [[0, 1, 0], [.23, .98, .26], [.62, .62, .5], [1, .085, .78]]
    place(base, 'pole', turn(.053, 2.78, GOLD), -1.88, y, 2.38)
    place(base, 'parasol', turn(1.34, .61, TEAL, 24, shade, MINT, cut=.06, ribs=12), -1.88, y+2.05, 2.38)
    place(base, 'finial', ball(.093, .19, GOLD, CREAM, 'glaze'), -1.88, y+2.65, 2.38)
    site('cafe', '莓铃咖啡馆', asset('coffee', size=[6.85, 7.5, 9.38], children=base), 10.78, 0, 8.44, -17)
    STORY['labels'].update({'cafe/seaTable':'看海的双人桌', 'cafe/sunTable':'向阳的双人桌',
                            'cafe/sign':'咖啡杯招牌', 'cafe/menu':'今日菜单'})


def gardens():
    # 近地、树冠与天际线分别配色，树位按街巷留空。用局部随机源，不消费其他街区的种子。
    for name, dark, light in [('cherry', 'e66a87', 'ffb9ba'), ('pear', '58a477', 'cce378'),
                            ('pine', '34807c', '7cc29d')]:
        tree = []
        place(tree, 'trunk', turn(.168, 1.8, WOOD, 8, [[0, 1, 0], [1, .53, 0]], finish='wood'))
        for i, (x, y, z, s) in enumerate([(-.47, 1.23, .13, .79), (.36, 1.43, .29, .83),
                                    (.14, 1.11, -.39, .82), (-.12, 1.99, .08, .85)]):
            place(tree, f'bloom{i}', ball(.97, 1.86, dark, light), x, y, z, 39*i, scale=s)
        asset(name, radius=1.33, children=tree)
    for i, (key, x, y, z, s) in enumerate([
        ('cherry', -16.71, 1.35, -6.15, .93), ('pear', -12.87, 1.35, -5.95, .82),
        ('pine', -14.6, 1.35, -6.98, 1.24), ('cherry', -8.65, 1.45, -20.26, 1.04),
        ('pine', -6.94, 1.45, -19.48, .95), ('pear', -9.93, 1.45, -19.52, .65),
        ('pine', -3.43, 1.15, -10.43, 1.18), ('cherry', -.2, 1.15, -12.1, 1.41),
        ('pear', 1.45, 1.15, -7.92, .88), ('cherry', 2.48, 1.15, -5.8, .86),
        ('pear', 10.31, 3.8, -12.83, .94), ('cherry', 9.95, 3.8, -9.43, .79),
        ('pine', 5.13, 3.8, -14.65, 1.14), ('pear', 2.99, 3.8, -12.1, .67),
        ('pine', 13.37, 1.15, -7.55, 1.38), ('cherry', 9.14, 1.15, -5.44, .84),
        ('pear', 15.05, 1.15, -2.44, .9), ('cherry', 16.93, 1.17, -.76, 1.21),
        ('cherry', 19.53, 1.17, 3.33, 1.26), ('pear', 18.33, 1.17, 8.8, 1.18),
        ('pine', 20.5, 1.02, -12.25, .85), ('pear', 20.63, 1.17, 5.26, .77),
        ('cherry', -5.24, 1.16, -.47, .8), ('pear', -1.47, 1.16, .07, .66),
        ('cherry', 4.10, 1.15, 3.27, 1.14), ('pear', 12.73, 1.17, 4.48, .71)]):
        place(SCENE, f'{key}{i}', key, x, y, z, scale=s)
    # 一次铺一簇花。每簇的花头与叶片共用一个定义。
    for name, accent in [('daisy', CREAM), ('berry', PINK), ('sunny', GOLD)]:
        clump = []
        place(clump, 'bush', ball(.59, .63, SPRUCE, LEAF))
        for j in range(7):
            angle = j*2.4
            place(clump, 'petal'+str(j), ball(.114, .19, ROSE if name=='berry' else GOLD, accent),
                  .428*math.sin(angle), .36+.067*(j%3), .422*math.cos(angle))
        asset(name, radius=.64, children=clump)
    rng = Random(37)
    for i, (x, y, z, n) in enumerate([(-17.2, 1.35, -1.62, 4), (-14.2, 1.35, -1.61, 4),
              (-12.38, 1.35, -5.27, 3), (-13.1, .78, 4.55, 2), (-7.97, 1.45, -18.5, 4),
              (-4.52, 1.16, 2.53, 2), (-1.74, 1.16, 3.76, 2), (.44, 1.16, 3.98, 2),
              (-4.48, 1.15, -3.47, 3), (1.64, 1.15, -3.21, 1), (4.24, 1.15, -3.21, 2),
              (7.91, 3.8, -7.73, 5), (3.65, 3.8, -9.39, 3), (10.89, 3.8, -11.57, 2),
              (8.7, 1.15, -1.91, 2), (14.89, 1.17, -.32, 3), (18.49, 1.17, .75, 4),
              (18.27, 1.17, 8.15, 4), (16.16, 1.17, 11.15, 4), (20.64, 1.17, 6.84, 3),
              (3.86, 1.15, 5.72, 3), (4.32, 1.15, 1.86, 3), (12.57, 1.17, 3.75, 2)]):
        for j in range(n):
            place(SCENE, f'bed{i}_{j}', rng.choice(['daisy', 'berry', 'sunny']), x+.68*(j-(n-1)/2),
                  y-.04, z+rng.uniform(-.37, .37), rng.randrange(360), scale=rng.uniform(.67, 1.16))
    # 和树用同一个路径和间距，边缘环座不会随修剪移动。
    rim = []
    place(rim, 'edge', turn(.76, .31, CLAY, 16, [[0, .89, 0], [.76, .95, 0], [.79, 1, 1], [1, 1, 1]], CREAM))
    place(rim, 'ground', turn(.687, .047, LEAF, 16), 0, .296)
    for j in range(9):
        place(rim, 'flower'+str(j), 'berry' if j%2 else 'daisy', .52*math.sin(2*math.pi*j/9),
              .318, .52*math.cos(2*math.pi*j/9), scale=.37)
    asset('planter', radius=.8, children=rim)
    site('planters', '路口花坛', 'planter', rule='studio/along@1', space='allee', params=dict(spacing=3.2))


def harbor():
    # 三角风帆由四棱旋转体收尖。两侧大半径、前后小半径，所以旋转视图仍能看到帆的厚度。
    boat = []
    place(boat, 'keel', box(3.84, .6, 1.46, TEAL, .276, 'wood'))
    place(boat, 'rail', box(4.03, .2, 1.54, MILK, .091, 'wood'), 0, .46)
    place(boat, 'deck', box(3.82, .12, 1.38, SAND, .058, 'wood'), 0, .625)
    place(boat, 'mast', turn(.063, 4.88, WOOD), .35, .63, -.14)
    for j in range(4):
        porthole(boat, 'port'+str(j), .85*(j-1.5), .325, .681, .123)
    profile = [[0, 1, 0], [.11, .9, 0], [.12, .897, 1], [.29, .71, 1], [.30, .7, 0], [1, .012, 0]]
    place(boat, 'sail', turn(1.48, 3.72, MILK, 4, profile, ROSE, cut=.92, ribs=2), .35, 1.31)
    place(boat, 'boom', box(3.32, .089, .086, WOOD), .35, 1.27)
    place(boat, 'flag', turn(.393, .055, ROSE, 3), .55, 5.212, -.147, 0, 90)
    place(boat, 'ring', turn(.301, .095, ROSE, 16, bore=.63), -1.28, .78, .684, 0, 90)
    place(boat, 'bow', box(.1, .32, 1.49, ROSE), 1.78, .63)
    site('sloop', '红条纹小帆船', asset('sloop', radius=2.26, children=boat), -6.68, .01, 13.21, -13)
    asset('valise', ref='harbor:cargo@1')
    for i, (x, z, angle) in enumerate([(-1.56, 12.56, 14), (2.43, 8.28, 11), (2.39, 9.36, 24)]):
        place(SCENE, f'case{i}', 'valise', x, 1.161 if not i else 1.16, z, angle, scale=.68)
    # 旗绳挂在栈桥前半段，桥中间保持通行。
    for side in [-1, 1]:
        place(SCENE, f'mast{side}', turn(.061, 3.5, TEAL), 2+side*1.01, 1.14, 6.3)
    for i, color in enumerate([PINK, GOLD, TEAL, MILK, ROSE, GOLD, TEAL]):
        x = (i-3)*.29
        y = 4.12+x*x*.39
        place(SCENE, f'line{i}', box(.325, .035, .035, INK), 2+x, y, 6.30, 90, -math.degrees(math.atan(.78*x)))
        place(SCENE, f'flag{i}', box(.251, .335, .039, color, .014), 2+x, y-.318, 6.3)
    for i, (x, y, z) in enumerate([(-11.95, 1.35, -3.09), (-4.45, 1.15, -.86),
                  (2.96, 1.15, 4.61), (4.95, 1.15, -1.64), (8.3, 1.17, 2.09), (14.89, 1.17, 3.93)]):
        place(SCENE, 'lamp'+str(i), 'boulevard', x, y, z)
    for i, (x, z) in enumerate([(6.08, 8.1), (6.72, 9.08), (14.46, 9.94), (13.98, 10.73)]):
        place(SCENE, f'teaRose{i}', 'berry', x, 1.15, z, scale=1.12)
    place(SCENE, 'teaTree', 'cherry', 14.55, 1.17, 10.7, scale=1.23)
    place(SCENE, 'seaPine', 'pine', -12.94, .78, 4.42, scale=.79)
    gull = []
    place(gull, 'breast', box(.14, .145, .41, MILK, .058))
    place(gull, 'beak', box(.074, .068, .13, GOLD, .021), 0, .087, .255)
    for side in [-1, 1]:
        place(gull, 'wing'+str(side), box(.173, .068, .46, MILK, .027),
              .245*side, .16, 0, 90, -26*side)
        place(gull, 'tip'+str(side), box(.134, .052, .31, MILK, .019),
              .586*side, .211, 0, 90, 19*side)
    asset('gull', radius=.76, children=gull)
    for i, (x, y, z, a, s) in enumerate([(-9, 7, 2, 15, 1.24), (-10.8, 6.4, 2.77, 8, 1),
                                   (-8, 6, 3.16, 21, .78), (-17.7, 3, 9, 26, 1), (-16, 3.6, 8, 27, 1.24)]):
        place(SCENE, 'gull'+str(i), 'gull', x, y, z, a, scale=s)


def generate():
    coast()
    stage('海岬与浅滩', '留出一汪内湾，把灯塔岬和风车台地分在两岸。')
    streets()
    stage('栈桥与街巷', '栈桥从内湾入镇。西行过桥，往北拾级，南巷为露台留出空地。')
    landmarks()
    village()
    gardens()
    stage('开街与通航', '灯塔点亮，北坡风车和两排街屋落成。沿进镇视线，树冠正好挡住塔灯。')
    DATA['edits'].append(dict(id='avenue/mark1', asset='linden', params=dict(height=2.34, taper=.59)))
    coffeehouse()
    harbor()
    # 以组合的用途命名，方便 list 按中文检索。登记时只带走选中的依赖。
    DATA['about'] = {
        'bridgeDeck': dict(purpose='带护栏和桩柱的木桥面', tags=['栈桥', '步桥', '峡谷', '莓铃湾']),
        'wheel': dict(purpose='四叶风车叶轮，轴向为局部 +Y', tags=['风力', '风车', '叶片', '机械']),
        'windmill': dict(purpose='带四叶风车的磨坊', tags=['面粉坊', '风车', '建筑']),
        'beaconTower': dict(purpose='带舷窗、围栏与透镜的灯塔', tags=['航标', '海边', '地标']),
        'coffee': dict(purpose='带遮阳篷和两组露台桌椅的咖啡馆外立面', tags=['咖啡店', '餐饮', '露台']),
    }
    stage('树下咖啡馆', '沿海开一间带露台的咖啡馆。修矮路口那棵香樟，收窄树冠，让进镇路上看得见塔灯。')
    write(OUT/'story.json', STORY)


if __name__ == '__main__':
    generate()
