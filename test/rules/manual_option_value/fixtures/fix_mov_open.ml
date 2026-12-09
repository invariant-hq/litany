(* Fixture for manual-option-value under dune's library-wide shadow: the
   sibling [option.ml] makes [Option.value] the library's own here, so
   the rewrite would compute something else — the finding ships without
   a fix, and this file is its own golden. *)

let s1 o = match o with Some x -> x | None -> 0 (* FIRE *)
