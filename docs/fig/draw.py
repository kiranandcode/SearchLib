import sys; sys.path.insert(0, __import__('os').path.dirname(__file__))
from examples import INDEX, hits, results, reranked
import matplotlib; matplotlib.use("Agg")
import matplotlib.pyplot as plt
from matplotlib.patches import FancyBboxPatch, FancyArrowPatch
OUT = __import__('os').path.dirname(__file__)
MONO = dict(family="Menlo"); SERIF = dict(family="STIX Two Text")
INK="#222"; HIT="#1f6feb"; MISS="#bbb"; KEEP="#2da44e"; LOST="#cf222e"

def canvas(w,h):
    f=plt.figure(figsize=(w,h),dpi=150); a=f.add_axes([0,0,1,1]); a.set_xlim(0,w); a.set_ylim(h,0); a.axis("off"); return f,a
def box(a,x,y,w,h,c="#f6f8fa",ec="#d0d7de"):
    a.add_patch(FancyBboxPatch((x,y),w,h,boxstyle="round,pad=0.02,rounding_size=0.08",fc=c,ec=ec,lw=1))
def arrow(a,p,q,c=INK,lw=1.2,ls="-"):
    a.add_patch(FancyArrowPatch(p,q,arrowstyle="-|>",mutation_scale=12,color=c,lw=lw,linestyle=ls))
def word(a,x,y,s,marks=(),size=13,col=INK):
    # draw a word letter by letter; letters at positions in marks are highlighted
    for i,ch in enumerate(s):
        a.text(x+i*0.155,y,ch,color=HIT if i in marks else col,fontweight="bold" if i in marks else "normal",size=size,va="center",**MONO)
def match_pos(q,s):
    out=[];i=0
    for c in q:
        j=s.find(c,i); out.append(j); i=j+1
    return out
def items(a,x,y,lst,hl=(),col=INK,size=12,dy=0.32,strike=()):
    for i,n in enumerate(lst):
        c=KEEP if n in hl else col
        a.text(x,y+i*dy,n,size=size,color=c,va="center",**MONO)
        if n in strike: a.plot([x-0.03,x+len(n)*0.13],[y+i*dy]*2,color=LOST,lw=1.4)

# ---------- 1. definitions -> diagrams ----------
f,a=canvas(13,8.9)
a.text(0.3,0.45,"Definitions, each on the running example",size=18,**SERIF)
defs=[("def hits (q : Query) (x : Item) : Bool :=\n  q.isSublist x.name",
       "q matches x when q's letters appear in x's name, in order"),
      ("def Refines (q q' : Query) : Prop :=\n  List.Sublist q q'",
       "q' refines q: q' is q with letters typed anywhere"),
      ("def results (index : List Item) (k : Nat)\n    (q : Query) : List Item :=\n  (index.filter (hits q)).take k",
       "keep the matches in frecency order, show the first k")]
ys=[1.0,3.3,5.4]
for (code,gloss),y in zip(defs,ys):
    box(a,0.3,y,6.1,1.8 if y<5 else 2.5)
    a.text(0.5,y+0.25,code,size=12,va="top",**MONO)
    a.text(0.5,y+(1.45 if y<5 else 2.15),gloss,size=12,style="italic",color="#555",**SERIF)
# hits diagram
y=1.55; a.text(7.0,y-0.45,'hits "sf" "spotify" = true',size=12,**MONO)
word(a,7.0,y+0.05,"sf",marks={0,1}); word(a,8.6,y+0.05,"spotify",marks=set(match_pos("sf","spotify")))
for qi,si in enumerate(match_pos("sf","spotify")):
    arrow(a,(7.05+qi*0.155,y+0.2),(8.65+si*0.155,y+0.2),c=HIT,lw=0.8)
word(a,7.0,y+0.75,"sf",marks=set()); word(a,8.6,y+0.75,"slack")
a.text(10.0,y+0.75,"no f: false",size=12,color=LOST,**SERIF)
# Refines diagram
y=3.9; a.text(7.0,y-0.45,'Refines "sf" "saf"',size=12,**MONO)
word(a,7.0,y+0.05,"s f",marks={0,2}); word(a,7.0,y+0.6,"saf",marks={0,2})
a.text(7.6,y+0.6,"  (a typed in the middle)",size=12,color="#555",**SERIF)
a.text(7.0,y+1.15,'so hits "saf" x → hits "sf" x   (Matcher.antitone)',size=11,**MONO)
# results diagram
y=6.1; a.text(7.0,y-0.3,'results INDEX 3 "f"',size=12,**MONO)
a.text(7.0,y+0.05,"index (frecency order)",size=11,color="#555",**SERIF)
for i,n in enumerate(INDEX):
    m=hits("f",n); a.text(7.0,y+0.4+i*0.28,n,size=11,color=INK if m else MISS,va="center",**MONO)
    if not m: a.plot([6.97,7.0+len(n)*0.105],[y+0.4+i*0.28]*2,color=MISS,lw=1)
shown=results("f",3)
for i,n in enumerate(shown):
    a.text(10.2,y+0.4+i*0.28,n,size=11,color=HIT,va="center",**MONO)
a.text(10.2,y+0.05,"filter, then take 3",size=11,color="#555",**SERIF)
arrow(a,(8.6,y+1.0),(10.1,y+0.7))
f.savefig(f"{OUT}/1-definitions.png"); plt.close(f)

# ---------- 2. the refinement lattice ----------
f,a=canvas(13,8.4)
a.text(0.3,0.45,"The refinement order on queries (k = 3)",size=18,**SERIF)
a.text(0.3,0.85,"Down an edge = type one more letter. Each node shows results INDEX 3 q and how many items match.",size=12,color="#555",**SERIF)
nodes={"":(5.6,1.5),"s":(2.0,3.6),"a":(5.6,3.6),"f":(9.2,3.6),"sa":(2.0,5.8),"sf":(5.6,5.8),"saf":(5.6,7.5)}
edges=[("","s"),("","a"),("","f"),("s","sa"),("a","sa"),("s","sf"),("f","sf"),("sa","saf"),("sf","saf")]
W,H=2.6,1.25
for p,q in edges:
    (x1,y1),(x2,y2)=nodes[p],nodes[q]
    arrow(a,(x1+W/2,y1+H if p!="sa" and p!="sf" else y1+0.75),(x2+W/2,y2-0.02),c="#888",lw=1)
for q,(x,y) in nodes.items():
    h=H if q!="saf" else 0.75
    if q in("sa","sf"): h=0.75+0.0
    nmatch=sum(hits(q,n) for n in INDEX); r=results(q,3)
    hh=0.45+0.27*len(r)
    box(a,x,y,W,hh,c="#ffffff",ec="#57606a")
    a.text(x+0.1,y+0.22,f'"{q}"',size=13,fontweight="bold",va="center",**MONO)
    a.text(x+W-0.1,y+0.22,f"{nmatch} match",size=10,ha="right",color="#555",va="center",**SERIF)
    for i,n in enumerate(r): a.text(x+0.25,y+0.55+i*0.27,n,size=11,color=HIT,va="center",**MONO)
a.text(9.0,6.0,"match sets shrink going down:\nMatcher.antitone",size=12,style="italic",**SERIF)
a.text(9.0,7.0,"the empty query is above all;\nits results are the recents:\ndefault_is_recents",size=12,style="italic",**SERIF)
f.savefig(f"{OUT}/2-lattice.png"); plt.close(f)

# ---------- 3. the theorem at work ----------
f,a=canvas(13,7.0)
a.text(0.3,0.45,"stable_refine on two edges of the order",size=18,**SERIF)
box(a,0.3,0.8,12.4,0.95)
a.text(0.5,1.0,"theorem stable_refine (h : Refines q q') :\n  (results index k q).filter (hits q')  <+:  results index k q'",size=12.5,va="top",**MONO)
a.text(9.6,1.15,"<+:  is \"is a prefix of\"",size=12,color="#555",**SERIF)
def column(x,y,title,lst,hl=(),strike=()):
    a.text(x,y,title,size=12,**MONO); items(a,x,y+0.45,lst,hl=hl,strike=strike)
for row,(q,q2) in enumerate([("","f"),("s","sf")]):
    y=2.6+row*2.25
    old=results(q,3); new=results(q2,3); keep=[n for n in old if hits(q2,n)]
    column(0.5,y,f'results "{q}"',old,strike=[n for n in old if n not in keep])
    arrow(a,(2.6,y+0.75),(3.6,y+0.75)); a.text(2.65,y+0.5,f'filter (hits "{q2}")',size=9,**MONO)
    column(4.4,y,"survivors",keep,hl=keep)
    a.text(6.3,y+0.75,"<+:",size=16,va="center",**MONO)
    column(7.2,y,f'results "{q2}"',new,hl=keep)
    extra=[n for n in new if n not in keep]
    if extra: a.text(9.2,y+0.45+len(keep)*0.32,"(new item, below the survivors)",size=11,color="#555",va="center",**SERIF)
    a.plot([7.1,7.1],[y+0.3,y+0.3+0.32*len(keep)],color=KEEP,lw=3)
f.savefig(f"{OUT}/3-theorem.png"); plt.close(f)

# ---------- 4. what it rules out ----------
f,a=canvas(13,5.4)
a.text(0.3,0.45,"no_vanishing, and a ranker that breaks it (k = 2)",size=18,**SERIF)
box(a,0.3,0.8,12.4,1.0)
a.text(0.5,1.0,"theorem no_vanishing (h : Refines q q') (hx : x ∈ results index k q)\n    (hm : hits q' x) : x ∈ results index k q'",size=12,va="top",**MONO)
y=2.4
a.text(0.5,y,"fixed frecency rank (this file)",size=13,**SERIF)
column(0.5,y+0.45,'"s"',results("s",2)); arrow(a,(1.9,y+1.1),(2.9,y+1.1)); column(3.1,y+0.45,'"si"',results("si",2),hl=["safari"])
a.text(0.5,y+2.0,"safari matches \"si\" and stays",size=12,color=KEEP,**SERIF)
a.text(6.8,y,"re-rank by shortest match span (query-dependent)",size=13,**SERIF)
column(6.8,y+0.45,'"s"',reranked("s",2)); arrow(a,(8.2,y+1.1),(9.2,y+1.1)); column(9.4,y+0.45,'"si"',reranked("si",2))
a.text(6.8,y+2.0,"safari matches \"si\" but is gone",size=12,color=LOST,**SERIF)
a.plot([6.5,6.5],[2.3,5.1],color="#d0d7de",lw=1)
f.savefig(f"{OUT}/4-rules-out.png"); plt.close(f)
print("ok")
