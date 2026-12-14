import SearchLib.Matcher
import SearchLib.ListLemmas

/-!
# Stateless results

The simplest search bar: keep the items in one fixed order (frecency, say),
show the first k that match. Its guarantees need nothing but antitonicity.
-/

namespace SearchLib

variable {Q α : Type} (m : Matcher Q α)

/-- The first k matches, in the index's order. -/
def results (index : List α) (k : Nat) (q : Q) : List α :=
  (index.filter (m.hits q)).take k

/-- Matches of a refined query are matches of the old one, filtered again.
    A search bar can re-filter its last match list instead of the index. -/
theorem incremental (index : List α) {q q' : Q} (h : m.Refines q q') :
    (index.filter (m.hits q)).filter (m.hits q') = index.filter (m.hits q') := by
  rw [List.filter_filter]
  congr 1
  funext x
  cases hq' : m.hits q' x
  · simp
  · simp [m.antitone h hq']

/-- **Stability.** After a refinement, old results that still match are a
    prefix of the new results, in the same order. -/
theorem stable_refine (index : List α) (k : Nat) {q q' : Q} (h : m.Refines q q') :
    (results m index k q).filter (m.hits q') <+: results m index k q' := by
  have := filter_take_prefix (m.hits q') (index.filter (m.hits q)) k
  simpa [results, incremental m index h] using this

/-- A visible item that still matches is still visible. -/
theorem no_vanishing (index : List α) (k : Nat) {q q' : Q} (h : m.Refines q q') {x : α}
    (hx : x ∈ results m index k q) (hm : m.hits q' x = true) :
    x ∈ results m index k q' :=
  (stable_refine m index k h).subset (List.mem_filter.mpr ⟨hx, hm⟩)

/-- Before anything is typed, the screen is the head of the index: the
    recents, if the index is in frecency order. -/
theorem default_is_recents [m.HasTop] (index : List α) (k : Nat) :
    results m index k (Matcher.HasTop.top m) = index.take k := by
  have := m.hits_top_eq
  rw [results, this, filter_true_id]

end SearchLib
