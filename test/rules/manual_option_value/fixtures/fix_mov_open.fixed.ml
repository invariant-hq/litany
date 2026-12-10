(* Fixture for manual-option-value under dune's library-wide shadow: the
   sibling [option.ml] makes [Option.value] the library's own here, so
   the rewrite would compute something else — the fix spells
   [Stdlib.Option.value]. *)

let s1 o = Stdlib.Option.value o ~default:0 (* FIRE *)
