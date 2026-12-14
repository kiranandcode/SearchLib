<h1 align="center">SearchLib: Verified Search Bars</h1>

Idea: a search bar should never take back a result you are about to click.

You open Spotlight, see the app you want, type its first letter, and it
disappears. Every launcher, file picker and command palette has some
version of this bug. The list re-ranks under your cursor, a slow source
lands and shoves everything down, and you press Enter on the wrong thing.

SearchLib is a Lean 4 specification of a search bar that cannot do this,
with the proofs, and a macOS launcher built on top of it that reads
Spotlight's own index. If you are writing a search tool, state your matcher
as a `Matcher`, run your screen through `step`, and the theorems below are
yours for free.

<p align="center"><img width="85%" src="docs/shots/strip.png" alt="the launcher: recents, then s, sa, saf" /></p>

On the left is the launcher on opening: the recents. Type `s` and Discord
and Music stay at the top, because they were already on screen and still
match. Each further letter drops only what stops matching.

## The specification

Search results lie in a lattice. Typing more refines the query, and a
refined query matches fewer items. The empty query is the top: it matches
everything, so before you type the screen is just the head of the index,
which is your recents if the index is in frecency order.

<p align="center"><img width="70%" src="docs/fig/2-lattice.png" alt="the lattice of queries" /></p>

A `Matcher` packages that one property. It has a match test, a refinement
relation on queries, and a proof that refining never makes a new item
match:

```lean
structure Matcher (Q α : Type) where
  hits     : Q → α → Bool
  Refines  : Q → Q → Prop
  refines? : Q → Q → Bool
  refines?_sound : refines? q q' = true → Refines q q'
  antitone : Refines q q' → hits q' x = true → hits q x = true
```

SearchLib ships three: `Text.fuzzy` (the letters in order), `Text.prefixOf`
and `Text.substring`, each over any key function, so items can be apps,
files, commands or anything else with a name.

The screen is state. After an edit, or when results arrive late, `step`
keeps the items on screen that still match, first and in order, and fills
the rest from a ranker:

```lean
def step (rank : Ranker Q α) (index : List α) (k : Nat) (screen : List α) (q' : Q) :=
  let keep := screen.filter (m.hits q')
  (keep ++ (rank q' (index.filter (m.hits q'))).filter (· ∉ keep)).take k
```

The ranker is yours. Every theorem holds for every ranker, so you can rank
by frecency, by an LLM or by coin flip and the screen still behaves.

<p align="center"><img width="70%" src="docs/fig/5-pinned.png" alt="pinned survivors" /></p>

## The theorems

| Theorem | What the user sees |
|---------|--------------------|
| `step_stable` | Items on screen that still match stay at the top, in the same order. |
| `step_no_vanishing` | An item on screen that still matches is still on screen. |
| `step_head` | The top item stays the top item while it matches, so Enter is safe early. |
| `step_late_results` | Results arriving late never move what you are looking at. |
| `default_is_recents` | Before you type, the screen is the recents. |
| `stable_refine`, `no_vanishing` | The same guarantees for the stateless `results`, after any refinement. |
| `incremental` | A refined query can re-filter the last match list instead of the whole index. |

The `step_*` theorems assume nothing about the edit. Backspace, paste and
retyping the whole query are all covered.

`SearchLib.Engine` is the fast implementation. It caches the last match
list and, when the query was refined, filters that instead of the index.
`Engine.type_correct` proves each keystroke computes exactly `step`, cache
and all, and keeps an invariant from which `Engine.no_vanishing`,
`Engine.head_stays` and `Engine.late_results` follow directly. Everything
is proved with no `sorry` and only Lean's standard axioms.

## The launcher

`app/` is a macOS launcher on SearchLib. Press ⌥Space, type, press Enter.
It reads every application from Spotlight's index through `NSMetadataQuery`,
orders them by Spotlight's own use count and last-used date, and adds
matching files from your home folder as Spotlight finds them. The screen
itself comes only from the verified engine, called through a small C shim
on every keystroke.

On a MacBook Air with 502 apps indexed, a keystroke costs a median 7 µs
when it refines the query and 60 µs when it does not. A late batch of 200
files costs 1.5 ms. All of these fit well inside one 60 Hz frame.

The proofs cover the engine. The Swift around it (which items are fetched,
their keys, which row is highlighted) and the text encoding between Swift
and Lean are not proved.

## Setup

You need [elan](https://github.com/leanprover/elan) and, for the app,
Xcode's command line tools on macOS 14 or later. The Lean version is pinned
in `lean-toolchain`.

To check the proofs:

```
lake build
```

To build and run the launcher:

```
app/build.sh
open app/build/StableSearch.app
```

To use SearchLib in your own Lean project, add it to your lakefile:

```lean
require searchlib from git "https://github.com/kiranandcode/SearchLib" @ "main"
```

The launcher also has two command-line modes. `--bench` times the engine
and Spotlight on your machine. `--snapshot DIR q1 q2 ...` types each query
into the panel in turn and writes what it shows to `DIR/0.png`, `DIR/1.png`
and so on.

## Project structure

```
.
|-- SearchLib
|   |-- Matcher.lean
|   |-- Matchers
|   |   `-- Text.lean
|   |-- ListLemmas.lean
|   |-- Results.lean
|   |-- Step.lean
|   |-- Engine.lean
|   `-- Launcher.lean
|-- app
|   |-- build.sh
|   `-- Sources
|       |-- main.swift
|       |-- shim.c
|       `-- shim.h
`-- docs
```

| File | Description |
|------|-------------|
| Matcher.lean | The `Matcher` structure and the top query |
| Matchers/Text.lean | Fuzzy, prefix and substring matchers over any key |
| ListLemmas.lean | The list facts the theorems are built from |
| Results.lean | The stateless search bar and its stability theorems |
| Step.lean | The screen as state: `step` and its guarantees |
| Engine.lean | The cached implementation, proved equal to `step` |
| Launcher.lean | The launcher's matcher, ranker and C exports |
| app/Sources/main.swift | The macOS app: Spotlight queries, panel, hotkey |
| app/Sources/shim.c | Owns the Lean state and exposes it to Swift |

## Requirements

| Package | Version | Notes |
|:--------|:--------|:------|
| Lean 4 | 4.29.1 | core only, no Mathlib |
| macOS | 14.0+ | for the launcher |
| Swift | 6+ | for the launcher |

## License

Apache-2.0.
