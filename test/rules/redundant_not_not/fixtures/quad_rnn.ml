(* A quadruple negation is one stack and fires once, at its outermost
   [not] — not at every node spelling not (not e), whose nested fixes
   would overlap. Layout is load-bearing (the inner negations sit on
   lines of their own, unmarked): the file is listed in
   .ocamlformat-ignore. *)

let deep b =
  not (* FIRE *)
    (not
       (not
          (not b)))
