# Recreations of real complaints, run through the Lean `step` definition (mirrored here).
import matplotlib; matplotlib.use("Agg")
import matplotlib.pyplot as plt
from matplotlib.patches import FancyBboxPatch, FancyArrowPatch
import os; OUT=os.path.dirname(os.path.abspath(__file__))
MONO=dict(family="Menlo"); SERIF=dict(family="STIX Two Text")
KEEP="#2da44e"; LOST="#cf222e"; GREY="#57606a"

def hits(q,name):
    it=iter(name.lower()); return all(c in it for c in q.lower())
def step(rank,index,k,screen,q):
    keep=[x for x in screen if hits(q,x)]
    rest=[x for x in rank(q,[x for x in index if hits(q,x)]) if x not in keep]
    return (keep+rest)[:k]
def prefix_first(q,xs):  # a query-dependent ranker: names starting with q, then alphabetical
    return sorted(xs,key=lambda x:(not x.lower().startswith(q.lower()),x.lower()))

def screen_box(a,x,y,title,items,mark=None,w=2.6,lost=None):
    a.text(x,y,title,size=11,color=GREY,**MONO)
    a.add_patch(FancyBboxPatch((x,y+0.15),w,0.3*max(len(items),1)+0.2,boxstyle="round,pad=0.02,rounding_size=0.06",fc="white",ec="#8c959f"))
    for i,n in enumerate(items):
        c=KEEP if mark and n in mark else "#222"
        a.text(x+0.12,y+0.42+i*0.3,("▸ " if i==0 else "  ")+n,size=11,color=c,va="center",**MONO)
    if lost: a.text(x+0.12,y+0.42+len(items)*0.3+0.1,lost,size=10.5,color=LOST,va="center",**SERIF)
def arr(a,x,y,label=""):
    a.add_patch(FancyArrowPatch((x,y),(x+0.8,y),arrowstyle="-|>",mutation_scale=12,color="#444"))
    if label: a.text(x+0.4,y-0.18,label,size=10,ha="center",**MONO)

# ---------- 5: Kiran's Spotify example ----------
idx=["Spotify","Slack","Safari","Settings","Stocks","Finder","Calendar"]
f=plt.figure(figsize=(13,4.6),dpi=150); a=f.add_axes([0,0,1,1]); a.set_xlim(0,13); a.set_ylim(4.6,0); a.axis("off")
a.text(0.3,0.45,"Already on screen and still matching: stays first, for any ranker",size=17,**SERIF)
a.text(0.3,0.85,'ranker here: names starting with what you typed, then A to Z (query-dependent on purpose)',size=11.5,color=GREY,**SERIF)
recents=idx[:3]
screen_box(a,0.4,1.4,'open (recents)',recents)
arr(a,3.2,2.0,'"s"')
plain=prefix_first("s",[x for x in idx if hits("s",x)])[:3]
screen_box(a,4.2,1.4,'re-rank from scratch',plain,lost="Spotify gone")
s1=step(prefix_first,idx,3,recents,"s")
screen_box(a,7.8,1.4,'step (pinned survivors)',s1,mark=recents)
a.text(10.7,1.75,"step_stable:\nsurvivors are a prefix\nof the next screen",size=11.5,**SERIF)
a.text(0.4,3.9,"theorem step_stable … : screen.filter (hits q') <+: step rank index k screen q'",size=11,**MONO)
f.savefig(f"{OUT}/5-pinned.png"); plt.close(f)
