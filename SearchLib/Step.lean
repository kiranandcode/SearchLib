import SearchLib.Results

/-!
# The screen as state

A real search bar re-ranks with every keystroke, and its results arrive late.
`step` keeps the current screen as state: items on screen that still match
stay first, in order, and the rest of the screen is filled by *any* ranker.
Every theorem here holds for every ranker.
-/

namespace SearchLib

variable {Q α : Type} [DecidableEq α] (m : Matcher Q α)

/-- A ranker: orders the candidate matches for a query. Anything goes. -/
abbrev Ranker (Q α : Type) := Q → List α → List α

/-- One update of the screen: after an edit, or when new results arrive. -/
def step (rank : Ranker Q α) (index : List α) (k : Nat) (screen : List α) (q' : Q) : List α :=
  let keep := screen.filter (m.hits q')
  (keep ++ (rank q' (index.filter (m.hits q'))).filter (fun x => x ∉ keep)).take k

variable (rank : Ranker Q α) (index : List α) (k : Nat) (screen : List α) (q' : Q)

/-- **Pinned survivors.** The items on screen that still match are a prefix
    of the next screen. No assumption on the edit, the ranker or the index. -/
theorem step_stable (hk : screen.length ≤ k) :
    screen.filter (m.hits q') <+: step m rank index k screen q' :=
  prefix_take_append _ _ (Nat.le_trans (List.length_filter_le _ _) hk)

/-- A visible item that still matches stays visible. -/
theorem step_no_vanishing (hk : screen.length ≤ k) {x : α} (hx : x ∈ screen)
    (hm : m.hits q' x = true) : x ∈ step m rank index k screen q' :=
  (step_stable m rank index k screen q' hk).subset (List.mem_filter.mpr ⟨hx, hm⟩)

/-- **Enter is safe early.** The top item stays the top item while it matches. -/
theorem step_head (hk : screen.length ≤ k) {x : α} {rest : List α}
    (hs : screen = x :: rest) (hm : m.hits q' x = true) :
    (step m rank index k screen q').head? = some x := by
  obtain ⟨t, ht⟩ := step_stable m rank index k screen q' hk
  rw [← ht, hs]; simp [hm]

/-- **Late results.** When everything on screen matches the query, an update
    with the same query (a bigger index, a slow source) leaves the screen as
    a prefix of the new one. -/
theorem step_late_results (hk : screen.length ≤ k) (hall : ∀ x ∈ screen, m.hits q' x = true) :
    screen <+: step m rank index k screen q' := by
  have h := step_stable m rank index k screen q' hk
  rwa [List.filter_eq_self.mpr hall] at h

/-- The screen never grows past k. -/
theorem step_length : (step m rank index k screen q').length ≤ k :=
  List.length_take_le _ _

/-- Starting from the stateless screen, `step` never loses what `results`
    would keep. -/
theorem step_from_results [m.HasTop] :
    (results m index k (Matcher.HasTop.top m)).filter (m.hits q') <+:
      step m rank index k (results m index k (Matcher.HasTop.top m)) q' :=
  step_stable m rank index k _ q' (List.length_take_le _ _)

end SearchLib
