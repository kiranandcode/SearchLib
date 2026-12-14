/-!
# Matchers

A search bar has queries, items, and a test saying whether a query matches
an item. Every guarantee in SearchLib rests on one property of that test:
typing more never makes an item match that did not match before.

`Matcher Q α` packages the test with a refinement relation on queries and a
proof of that property. `SearchLib/Matchers/Text.lean` has three matchers
over character lists: fuzzy (subsequence), prefix and substring.
-/

namespace SearchLib

/-- A match test that only gets stricter as the query is refined. -/
structure Matcher (Q α : Type) where
  /-- Does the query match the item? -/
  hits : Q → α → Bool
  /-- `Refines q q'`: q' is q with more typed into it. -/
  Refines : Q → Q → Prop
  /-- A decision procedure for `Refines`, used by the engine's cache. -/
  refines? : Q → Q → Bool
  refines?_sound : ∀ {q q'}, refines? q q' = true → Refines q q'
  /-- **Antitone**: refining a query shrinks its match set. -/
  antitone : ∀ {q q' x}, Refines q q' → hits q' x = true → hits q x = true

/-- The empty query matches everything: the screen before typing is the
    recents. Every matcher in `SearchLib/Matchers` has one. -/
class Matcher.HasTop {Q α : Type} (m : Matcher Q α) where
  top : Q
  hits_top : ∀ x, m.hits top x = true

end SearchLib

namespace SearchLib

theorem Matcher.hits_top_eq {Q α : Type} (m : Matcher Q α) [m.HasTop] :
    m.hits (Matcher.HasTop.top m) = fun _ => true :=
  funext fun x => Matcher.HasTop.hits_top (m := m) x

end SearchLib
