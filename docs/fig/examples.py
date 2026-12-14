# Same definitions as SearchLib (Matchers/Text.lean fuzzy, Results.lean), on a small running example.
from itertools import product
INDEX = ["slack", "safari", "spotify", "settings", "stocks", "finder", "calendar", "maps"]  # frecency order
def hits(q, name):
    it = iter(name); return all(c in it for c in q)
def results(q, k, index=INDEX): return [x for x in index if hits(q, x)][:k]
def span(q, name):  # compactness of the match, a query-dependent score
    best=None
    for s in range(len(name)):
        i=s; ok=True
        for c in q:
            j=name.find(c,i)
            if j<0: ok=False;break
            i=j+1
        if ok and q: 
            L=i-s; best=L if best is None else min(best,L)
    return best if best is not None else 0
def reranked(q,k,index=INDEX):
    m=[x for x in index if hits(q,x)]
    return sorted(m,key=lambda x:(span(q,x),index.index(x)))[:k]
if __name__=="__main__":
    for q in ["","s","f","a","sa","sf","saf"]: print(repr(q), results(q,3))
    # find a vanishing instance for the reranker
    for k in (2,3):
      for q in [""]+list("safilmtc"):
        for c in "safilmtcopr":
            q2=q+c
            for x in reranked(q,k):
                if hits(q2,x) and x not in reranked(q2,k):
                    print("VANISH k",k,repr(q),reranked(q,k),"->",repr(q2),reranked(q2,k),"lost",x)
