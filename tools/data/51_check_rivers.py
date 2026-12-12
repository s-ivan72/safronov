#!/usr/bin/env python3
"""Проверка rivers_<регион>.bin.gz: чтение формата MNRV v1 и поиск пути (Дейкстра) Красноярск -> Енисейск -> Ангара.
Запуск: python3 tools/data/51_check_rivers.py tools/data/work/multimodal/rivers_krasnoyarsk.bin.gz"""
import gzip, heapq, math, sys
def rd(path):
    b = gzip.decompress(open(path,'rb').read()); i = [5]
    assert b[:4]==b'MNRV' and b[4]==1
    def uv():
        n=s=0
        while True:
            c=b[i[0]]; i[0]+=1; n|=(c&0x7f)<<s; s+=7
            if c<0x80: return n
    def zz():
        n=uv(); return (n>>1)^-(n&1)
    nn=uv(); nodes=[]; x=y=0
    for _ in range(nn): x+=zz(); y+=zz(); nodes.append((x,y))
    ne=uv(); edges=[]
    for _ in range(ne):
        a=uv(); bb=uv(); L=uv(); ni=uv(); pc=uv(); px,py=nodes[a]; mid=[]
        for _ in range(pc): px+=zz(); py+=zz(); mid.append((px,py))
        edges.append((a,bb,L,ni,mid))
    names=[]
    for _ in range(uv()):
        l=uv(); names.append(b[i[0]:i[0]+l].decode()); i[0]+=l
    assert i[0]==len(b)
    return nodes,edges,names
def hav(lon1,lat1,lon2,lat2):
    p=math.radians; a=math.sin(p(lat2-lat1)/2)**2+math.cos(p(lat1))*math.cos(p(lat2))*math.sin(p(lon2-lon1)/2)**2
    return 2*6371.0088*math.asin(math.sqrt(a))
nodes,edges,names=rd(sys.argv[1] if len(sys.argv)>1 else 'tools/data/work/multimodal/rivers_krasnoyarsk.bin.gz')
adj={}
for k,(a,b,L,ni,mid) in enumerate(edges):
    adj.setdefault(a,[]).append((b,L,k)); adj.setdefault(b,[]).append((a,L,k))
def near(lat,lon,want=None):
    best=None
    for k,(a,b,L,ni,mid) in enumerate(edges):
        if want and (ni==0 or want not in names[ni-1]): continue
        for n in (a,b):
            x,y=nodes[n]; d=hav(lon,lat,x/1e5,y/1e5)
            if best is None or d<best[0]: best=(d,n)
    return best
def route(s,t):
    dist={s:0}; prev={}; pq=[(0,s)]
    while pq:
        d,u=heapq.heappop(pq)
        if u==t: break
        if d>dist[u]: continue
        for v,L,k in adj.get(u,[]):
            nd=d+L
            if nd<dist.get(v,1e18): dist[v]=nd; prev[v]=(u,k); heapq.heappush(pq,(nd,v))
    if t not in dist: return None
    rn=[]; u=t
    while u!=s:
        u,k=prev[u]; n=edges[k][3]
        nm=names[n-1] if n else '?'
        if not rn or rn[-1]!=nm: rn.append(nm)
    return dist[t]/1000, list(reversed(rn))
for (A,B,la,lb) in [((56.01,92.87),(58.45,92.17),'Енисей','Енисей'),((58.45,92.17),(58.18,94.70),'Енисей','Ангара')]:
    s=near(*A,la); t=near(*B,lb)
    r=route(s[1],t[1])
    print('snap km',round(s[0],2),round(t[0],2),'route km',None if not r else round(r[0],1),'via',None if not r else r[1][:8], 'straight km',round(hav(A[1],A[0],B[1],B[0]),1))
