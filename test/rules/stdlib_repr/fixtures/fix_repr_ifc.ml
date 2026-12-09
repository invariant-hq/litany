(* Fixture for invalid-function-comparison over Stdlib.Repr (OCaml 5.4+):
   Repr declares its own comparisons, distinct identities from Stdlib's. *)

let f x = x + 1
let g x = x + 2
let p1 = Repr.equal f g (* FIRE *)
let p2 = Repr.compare f g (* FIRE *)
let p3 = Repr.min f g (* FIRE *)
let p4 = Repr.max f g (* FIRE *)

(* Physical equality is the remedy, not a finding. *)
let n1 = Repr.phys_equal f g

(* Non-function operands. *)
let n2 = Repr.equal 1 2
