/-! List facts the search theorems are built from. -/

namespace SearchLib

variable {α : Type}

theorem take_prefix_succ (l : List α) (k : Nat) : l.take k <+: l.take (k + 1) := by
  induction l generalizing k with
  | nil => simp
  | cons y l ih =>
    cases k with
    | zero => exact ⟨[y], by simp⟩
    | succ k =>
      obtain ⟨t, ht⟩ := ih k
      exact ⟨t, by simp [List.take_succ_cons, ← ht]⟩

/-- Filtering the first k items gives a prefix of the first k survivors. -/
theorem filter_take_prefix (p : α → Bool) (L : List α) (k : Nat) :
    (L.take k).filter p <+: (L.filter p).take k := by
  induction L generalizing k with
  | nil => simp
  | cons y L ih =>
    cases k with
    | zero => simp
    | succ k =>
      by_cases hy : p y = true
      · obtain ⟨t, ht⟩ := ih k
        exact ⟨t, by simp [hy, ← ht]⟩
      · simpa [List.filter_cons, hy] using (ih k).trans (take_prefix_succ (L.filter p) k)

theorem prefix_take_append (a b : List α) {k : Nat} (h : a.length ≤ k) :
    a <+: (a ++ b).take k := by
  induction a generalizing k with
  | nil => exact List.nil_prefix
  | cons x a ih =>
    cases k with
    | zero => simp at h
    | succ k =>
      simp only [List.cons_append, List.take_succ_cons]
      exact (List.prefix_cons_inj x).mpr (ih (by simpa using h))

theorem filter_true_id (l : List α) : l.filter (fun _ => true) = l := by
  induction l with
  | nil => rfl
  | cons y l ih => simp [ih]

end SearchLib
