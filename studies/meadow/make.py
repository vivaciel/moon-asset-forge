"""一份布景，两版资产，同一套机位。只摆放和选参数，几何全部由 forge 生成。"""
import json
import math
from pathlib import Path
import random
import subprocess
import sys

ROOT = Path(__file__).resolve().parents[2]
FORGE = ROOT / '_build/native/debug/build/cmd/forge/forge.exe'
SCENE = Path(sys.argv[1]).resolve()
SCENE.mkdir(parents=True, exist_ok=False)
before = '--before' in sys.argv
rng = random.Random(213)
assets, scene = [], []

def add(key, source, **params):
    assets.append(dict(id=key, source='forge/'+source, params=params))
    return key

def position(key, a, x, z, scale=1, yaw=0, offset=0):
    scene.append(dict(id=key,asset=a,position=[x,round(height(x,z)+offset,4),z],scale=scale,yaw=yaw))

def path(z):
    return 1.7+1.32*math.sin(0.43*z-0.44)+0.14*z

def height(x,z):
    return (0.32 + 0.24*math.cos(x*0.51+0.18*z)+0.23*math.sin(z*0.59-0.13*x)
            +0.38*math.cos(x*0.26+1)*math.sin(z*0.23+0.7)
            +0.65*math.exp(-0.29*(x+3)**2-0.16*(z+2)**2)
            + max(0,-z-6)**1.35*(0.111+0.075*math.cos(x*0.32+z*0.45))
            + max(0,abs(x)-6)**1.28*0.18)

def rgb(t):
    return list(bytes.fromhex(t))

def area():
    n=80
    coords=[(i-n/2)*0.35 for i in range(n+1)]
    heights=[[round(height(x,z-4)+1,4) for x in coords] for z in coords]
    roads=[]
    for j,z in enumerate(coords[:-1]):
        for i,x in enumerate(coords[:-1]):
            if abs(x+0.175-path(z-3.825)) < 1.14+0.14*math.sin(x*5-z*4):
                roads.append(j*n+i)
    tile=dict(x=[28,.35,0],z=[28,.35,0],heights=heights,roads=roads)
    add('hill','terrain@1',tile=tile,color=rgb('8cb960'),roadColor=rgb('efc98f'))
    scene.append(dict(id='meadow',asset='hill',position=[0,-1,-4]))

def tree(key,h,r,col,taper,detail):
    p=dict(height=h,radius=r,crownColor=rgb(col),trunkColor=rgb('634542'),taper=taper)
    if not before: p['detail']=detail
    return add(key,'tree@1.1.0' if before else 'tree@1.3.0',**p)

def grove():
    tree('oak',5.0,3.05,'458c4e',.23,.94)
    tree('gold',4.1,1.63,'d9aa63',.23,.88)
    tree('lime',3.48,1.93,'80b449',.48,.39)
    tree('pine',4.45,1.12,'318773',.88,.12)
    tree('blue',3.3,1.78,'42885c',.30,.16)
    tree('bush',.76,.74,'629b53',.2,.15)
    position('oak','oak',-1.94,-1.05,1,22,-.1)
    position('amber','gold',3.70,-3.58,.98,118,-.11)
    for i,(kind,x,z,s) in enumerate([
        ('lime',-6.2,-4.1,.98),('blue',-4.9,-6.2,1.08),('pine',-4.3,-7.3,1.25),
        ('lime',6.9,-.9,1.1),('blue',7.5,-4.1,1.3),('blue',-1,-8.2,1.05),
        ('lime',-2.25,-10,.88),('pine',-6.7,-6,.9),('pine',-7.2,-7.7,1.15),
        ('blue',-8.4,-4,1.1),('lime',-8.4,1,1.16),('pine',-8.8,-1,1.12),
        ('pine',8.0,-8,1.0),('pine',5.7,-9,.93),('blue',8.3,-10,.94),
        ('blue',1.15,-11,.7),('lime',-.44,-12,.75),('pine',-3.6,-11,.83)]):
        position('grove'+str(i),kind,x,z,s,rng.randrange(360),-.13)
    for i,(x,z,s) in enumerate([(-3.7,-.5,1.1),(-4.45,-1.2,1.36),(-1.22,-1.65,.98),(-6.3,0,1.4),
            (5.45,-1.1,1.35),(4.87,-1.7,.85),(5.53,2,1.2),(-2.05,-3.85,1.55),(3.25,-4.3,1.16)]):
        position('brush'+str(i),'bush',x,z,s,rng.randrange(360),-.22*s)

def stones():
    for key,w,h,d,m,col,fidelity in [('ledge',2.0,.85,1.37,.52,'aba797',1),('shard',.96,.58,.88,.43,'999899',.58),
        ('chip',.51,.22,.38,.16,'a59f93',.19),('gravel',.17,.056,.13,0,'cfad80',0)]:
        if before:
            add(key,'lathe@1.0.0',radius=w*.5,height=h,sides=7,color=rgb(col),accent=rgb(col),
                profile=[[0,.94,0],[.42,1,.3],[.94,.62,1],[1,.35,1]])
        else:
            add(key,'rock@1',width=w,height=h,depth=d,moss=m,color=rgb(col),detail=fidelity)
    for i,(x,z,s) in enumerate([(-2.29,2.42,1.08),(-4.5,-2.44,.84),(4.63,1,.85),(2.62,-3.6,.58),(-.9,-4.6,.52)]):
        for j,(kind,ox,oz,size) in enumerate([('ledge',0,0,1),('shard',.86,.15,.88),('shard',-.72,-.28,1.15),('chip',.60,.63,.95),('chip',-.84,.66,.87)]):
            position('stone%d_%d'%(i,j),kind,x+ox*s,z+oz*s,s*size,rng.randrange(160),-.103*s*size)
    for i in range(22):
        z=rng.uniform(-4,5.4)
        x=path(z)+rng.choice([-1,1])*rng.uniform(.65,1.27)
        position('pebble'+str(i),'gravel',x,z,rng.uniform(.46,1.45),rng.randrange(360),-.02)

def undergrowth():
    for key,col,h in [('grass','98ca59',.33),('rush','70af54',.44),('sun','bedb6e',.26),('near','a8d668',.4)]:
        extras={} if before else dict(spread=.32,detail=.54 if key=='near' else .27)
        add(key,'grass@1.0.0' if before else 'grass@1.1.0',length=h,lean=.92,color=rgb(col),**extras)
    for i in range(3380):
        z=rng.uniform(-6.3,6.6)
        x=rng.uniform(-6.3,7.2)
        gap=abs(path(z)-x)
        if gap<1.15+rng.random()*.22: continue
        band=math.sin(x*1.7+z*.8)+math.sin(z*3.6-x*.84)+.72*math.cos(3*x+2*z)
        if band<-.6 and rng.random()<.64: continue
        if z<-3.7 and rng.random()<.49: continue
        tall=band*.08+rng.uniform(.58,1.07)
        if gap<1.48: tall*=.75
        kind=rng.choice(['grass','grass','rush','sun'])
        if z>1.2 and z<4.8 and -3.6<x<.4 and rng.random()<.18: kind='near'
        position('patch'+str(i),kind,x,z,round(tall,3),rng.randrange(360),-.036)

def blooms():
    # A few independent meadow accents made with the existing lathe.
    add('bloom','lathe@1.0.0',radius=.042,height=.028,sides=12,ribs=6,cut=.56,color=rgb('feeed4'),accent=rgb('ffffff'),
        profile=[[0,.12,0],[.76,1,1],[1,.83,1]])
    add('stem','lathe@1.0.0',radius=.006,height=.29,sides=3,color=rgb('94b64f'),
        profile=[[0,1,0],[1,.54,1]])
    for i,(cx,cz,w,n) in enumerate([(-1.32,.21,.88,56),(-4.21,-.5,.6,28),(-.11,3.1,.71,27),
                                    (4.5,-.36,.7,29),(3.07,-2,.8,38),(-3.55,2.87,.52,14),(.51,1,.52,11)]):
        for j in range(n):
            x,z=rng.gauss(cx,w*.52),rng.gauss(cz,w*.4)
            if abs(x-path(z))<1.24: continue
            key='b%d_%d'%(i,j)
            scale=rng.uniform(.53,1.06)
            position(key+'s','stem',x,z,scale,offset=-.025)
            position(key,'bloom',x,z,scale,offset=.285*scale-.025)

def save(filename,data):
    (SCENE/filename).write_text(json.dumps(data,ensure_ascii=False,indent=1)+'\n')

area()
grove()
stones()
undergrowth()
blooms()
recipe=dict(format=1,seed=811,assets=assets,scene=scene)
save('scene.json',recipe)
save('views.json',dict(name='日光林缘 · '+('起稿' if before else '树、草与岩石'),fixedViews=True,sky='daylight',views=[
    dict(name=name,eye=eye,target=target,fov=fov,near=.04)
    for name,eye,target,fov in [
      ('林间',[1.08,2.08,8.75],[.38,2.66,-1.2],43),
      ('叶簇',[-.18,2.82,3.9],[-1.94,3.48,-1],48),
      ('草坡',[-.28,1.47,4.95],[-1.96,.74,1.37],37),
      ('石檐',[-1.02,2.16,4.55],[-2.52,1.04,2.1],36),
      ('秋色',[3.58,2.3,2.5],[3.38,2.1,-3.1],45),
      ('背面',[-3.15,2.08,-6.32],[-1.26,2.92,-.36],55)]]))
subprocess.run([FORGE,'pack',SCENE/'scene.json',SCENE/'pack'],check=True,cwd=ROOT)
