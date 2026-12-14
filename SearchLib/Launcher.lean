import SearchLib.Engine
import SearchLib.Matchers.Text

/-!
# The launcher instance

The app in `app/` runs this: fuzzy matching on a lowercased name, a ranker
that prefers prefix and word-start matches, and a C interface. Items cross
the boundary as lines `id<TAB>name`; the screen comes back as ids.
-/

namespace SearchLib.Launcher

structure Item where
  id : Nat
  name : List Char
  deriving DecidableEq

abbrev matcher : Matcher (List Char) Item := Text.fuzzy Item.name

def startsWord (q : List Char) : List Char → Bool
  | [] => q.isEmpty
  | c :: cs => q.isPrefixOf (c :: cs) || (c == ' ' && q.isPrefixOf cs) || startsWord q cs

/-- Prefix matches first, then word-start matches, then the rest; each group
    in index (frecency) order. -/
def ranker : SubRanker (List Char) Item where
  rank q xs :=
    xs.filter (fun x => q.isPrefixOf x.name) ++
    xs.filter (fun x => !q.isPrefixOf x.name && startsWord q x.name) ++
    xs.filter (fun x => !q.isPrefixOf x.name && !startsWord q x.name)
  subset h := by
    simp only [List.mem_append, List.mem_filter] at h
    rcases h with (⟨h, _⟩ | ⟨h, _⟩) | ⟨h, _⟩ <;> exact h

abbrev State := Engine (List Char) Item

instance : Nonempty State := ⟨Engine.empty 8 []⟩

def parseItems (s : String) : List Item :=
  (s.splitOn "\n").filterMap fun line =>
    match line.splitOn "\t" with
    | [i, n] => i.toNat?.map fun id => { id, name := n.toList }
    | _ => none

def renderIds (xs : List Item) : String :=
  "\n".intercalate (xs.map fun x => toString x.id)

/-! The C interface. Each function consumes its arguments; the caller owns
the returned state. -/

@[export searchlib_new] def new (k : UInt32) : State := Engine.empty k.toNat []
@[export searchlib_set_index] def setIndex (s : State) (packed : String) : State :=
  s.setIndex matcher ranker (parseItems packed)
@[export searchlib_type] def type (s : State) (q : String) : State := s.type matcher ranker q.toList
@[export searchlib_reset] def reset (s : State) : State := s.reset matcher
@[export searchlib_screen] def screen (s : State) : String := renderIds s.screen

/-- The state the app starts in satisfies the engine invariant, so every
    guarantee in `SearchLib.Engine` holds from the first keystroke. -/
theorem new_inv (k : UInt32) : (new k).Inv matcher := Engine.empty_inv matcher _ _

end SearchLib.Launcher
