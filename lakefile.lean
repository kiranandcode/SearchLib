import Lake
open Lake DSL

package «searchlib» where

@[default_target]
lean_lib SearchLib where
  roots := #[`SearchLib, `SearchLib.Launcher]
  defaultFacets := #[LeanLib.staticFacet]
