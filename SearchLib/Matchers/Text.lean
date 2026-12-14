import SearchLib.Matcher

/-!
# Text matchers

Queries are character lists; each item has a `key : α → List Char`, the
text it is matched on (a lowercased name, a path, a title). Three tests, each
antitone for its own notion of typing more:

| matcher       | hits q x when q is a … of key x | typing more means |
|---------------|-------------------------------|-------------------|
| `fuzzy`       | subsequence                   | inserting letters anywhere |
| `prefixOf`    | prefix                        | appending letters |
| `substring`   | contiguous infix              | adding letters at either end |
-/

namespace SearchLib.Text

variable {α : Type} (key : α → List Char)

/-- Fuzzy matching: the query's letters appear in the key, in order. -/
def fuzzy : Matcher (List Char) α where
  hits q x := q.isSublist (key x)
  Refines q q' := List.Sublist q q'
  refines? q q' := q.isSublist q'
  refines?_sound h := List.isSublist_iff_sublist.mp h
  antitone h hx := by
    simp only [List.isSublist_iff_sublist] at hx ⊢
    exact h.trans hx

/-- Prefix matching: the key starts with the query. -/
def prefixOf : Matcher (List Char) α where
  hits q x := q.isPrefixOf (key x)
  Refines q q' := q <+: q'
  refines? q q' := q.isPrefixOf q'
  refines?_sound h := List.isPrefixOf_iff_prefix.mp h
  antitone h hx := by
    simp only [List.isPrefixOf_iff_prefix] at hx ⊢
    exact h.trans hx

/-- Does `q` occur contiguously in `l`? -/
def isInfix (q : List Char) : List Char → Bool
  | [] => q.isEmpty
  | a :: l => q.isPrefixOf (a :: l) || isInfix q l

theorem isInfix_iff (q l : List Char) : isInfix q l = true ↔ q <:+: l := by
  induction l with
  | nil => simp [isInfix, List.infix_nil]
  | cons a l ih => simp [isInfix, ih, List.infix_cons_iff, List.isPrefixOf_iff_prefix]

/-- Substring matching: the query occurs contiguously in the key. -/
def substring : Matcher (List Char) α where
  hits q x := isInfix q (key x)
  Refines q q' := q <:+: q'
  refines? := isInfix
  refines?_sound h := (isInfix_iff _ _).mp h
  antitone h hx := (isInfix_iff _ _).mpr (h.trans ((isInfix_iff _ _).mp hx))

instance : (fuzzy key).HasTop where
  top := []
  hits_top _ := by simp [fuzzy]

instance : (prefixOf key).HasTop where
  top := []
  hits_top _ := by simp [prefixOf]

instance : (substring key).HasTop where
  top := []
  hits_top _ := by simp [substring, isInfix_iff]

end SearchLib.Text
