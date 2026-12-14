import SearchLib.Step

/-!
# The engine

A search bar runs `Engine.type` on every keystroke, `Engine.setIndex` when
results arrive and `Engine.reset` when it opens. The theorems below say the
engine computes exactly `step`, takes a proved shortcut when the query was
refined, and keeps an invariant from which every `step_*` guarantee follows.
-/

namespace SearchLib

variable {Q α : Type} [DecidableEq α]

/-- A ranker that only reorders and drops candidates. The engine needs this
    to know that everything it shows still matches. -/
structure SubRanker (Q α : Type) where
  rank : Ranker Q α
  subset : ∀ {q xs x}, x ∈ rank q xs → x ∈ xs

structure Engine (Q α : Type) where
  index : List α
  k : Nat
  query : Q
  /-- the matches of `query`, kept so a refinement can re-filter them -/
  cache : List α
  screen : List α

namespace Engine

variable (m : Matcher Q α) (r : SubRanker Q α)

/-- `step` with its candidate list passed in. -/
def stepWith (k : Nat) (screen : List α) (q' : Q) (cands : List α) : List α :=
  let keep := screen.filter (m.hits q')
  (keep ++ (r.rank q' cands).filter (fun x => x ∉ keep)).take k

/-- What the engine keeps true. -/
def Inv (e : Engine Q α) : Prop :=
  e.cache = e.index.filter (m.hits e.query) ∧ e.screen.length ≤ e.k ∧
    ∀ x ∈ e.screen, m.hits e.query x = true

/-- A fresh engine with nothing indexed. -/
def empty (k : Nat) (q : Q) : Engine Q α := ⟨[], k, q, [], []⟩

/-- A keystroke, or any edit to the query. -/
def type (e : Engine Q α) (q' : Q) : Engine Q α :=
  let cands := if m.refines? e.query q' then e.cache.filter (m.hits q')
               else e.index.filter (m.hits q')
  { e with query := q', cache := cands, screen := stepWith m r e.k e.screen q' cands }

/-- New or late results; the query is unchanged. -/
def setIndex (e : Engine Q α) (index : List α) : Engine Q α :=
  let cands := index.filter (m.hits e.query)
  { e with index, cache := cands, screen := stepWith m r e.k e.screen e.query cands }

/-- Opening the bar: the stateless screen for the top query. -/
def reset [m.HasTop] (e : Engine Q α) : Engine Q α :=
  { e with query := (Matcher.HasTop.top m), cache := e.index, screen := e.index.take e.k }

omit [DecidableEq α] in
theorem filter_hits_mem {l : List α} {q : Q} : ∀ y ∈ l.filter (m.hits q), m.hits q y = true :=
  fun _ hy => (List.mem_filter.mp hy).2

theorem stepWith_hits (k : Nat) (screen : List α) (q' : Q) (cands : List α)
    (hc : ∀ y ∈ cands, m.hits q' y = true) :
    ∀ x ∈ stepWith m r k screen q' cands, m.hits q' x = true := by
  intro x hx
  have hx' := List.mem_of_mem_take hx
  simp only [List.mem_append, List.mem_filter] at hx'
  rcases hx' with ⟨_, h⟩ | ⟨h, _⟩
  · exact h
  · exact hc x (r.subset h)

omit [DecidableEq α] in
theorem empty_inv (k : Nat) (q : Q) : (empty k q : Engine Q α).Inv m :=
  ⟨rfl, Nat.zero_le _, fun _ h => nomatch h⟩

/-- **The engine runs `step`**, cache and all, and keeps its invariant. -/
theorem type_correct (e : Engine Q α) (he : e.Inv m) (q' : Q) :
    (e.type m r q').screen = step m r.rank e.index e.k e.screen q' ∧ (e.type m r q').Inv m := by
  obtain ⟨hc, -, -⟩ := he
  have hcands : (if m.refines? e.query q' then e.cache.filter (m.hits q')
               else e.index.filter (m.hits q')) = e.index.filter (m.hits q') := by
    split
    · rename_i h; rw [hc]; exact incremental m e.index (m.refines?_sound h)
    · rfl
  refine ⟨?_, ?_, ?_, ?_⟩
  · simp only [type, hcands]; rfl
  · simp only [type, hcands]
  · exact List.length_take_le _ _
  · simp only [type, hcands]; exact stepWith_hits m r _ _ _ _ (filter_hits_mem m)

/-- Late results run `step` with the same query and keep the invariant. -/
theorem setIndex_correct (e : Engine Q α) (index : List α) :
    (e.setIndex m r index).screen = step m r.rank index e.k e.screen e.query ∧
      (e.setIndex m r index).Inv m :=
  ⟨rfl, rfl, List.length_take_le _ _, stepWith_hits m r _ _ _ _ (filter_hits_mem m)⟩

omit [DecidableEq α] in
/-- Opening shows the stateless screen (the recents) and sets up the invariant. -/
theorem reset_correct [m.HasTop] (e : Engine Q α) :
    (e.reset m).screen = results m e.index e.k (Matcher.HasTop.top m) ∧ (e.reset m).Inv m := by
  refine ⟨(default_is_recents m e.index e.k).symm, ?_, ?_, ?_⟩
  · simp only [reset]
    have := m.hits_top_eq
    rw [this, filter_true_id]
  · exact List.length_take_le _ _
  · intro x _; exact Matcher.HasTop.hits_top (m := m) x

/-! The user-facing guarantees, for the engine. -/

theorem no_vanishing (e : Engine Q α) (he : e.Inv m) (q' : Q) {x : α}
    (hx : x ∈ e.screen) (hm : m.hits q' x = true) : x ∈ (e.type m r q').screen := by
  rw [(type_correct m r e he q').1]
  exact step_no_vanishing m r.rank e.index e.k e.screen q' he.2.1 hx hm

theorem head_stays (e : Engine Q α) (he : e.Inv m) (q' : Q) {x : α} {rest : List α}
    (hs : e.screen = x :: rest) (hm : m.hits q' x = true) :
    (e.type m r q').screen.head? = some x := by
  rw [(type_correct m r e he q').1]
  exact step_head m r.rank e.index e.k e.screen q' he.2.1 hs hm

theorem late_results (e : Engine Q α) (he : e.Inv m) (index : List α) :
    e.screen <+: (e.setIndex m r index).screen := by
  rw [(setIndex_correct m r e index).1]
  exact step_late_results m r.rank index e.k e.screen e.query he.2.1 he.2.2

end Engine
end SearchLib
