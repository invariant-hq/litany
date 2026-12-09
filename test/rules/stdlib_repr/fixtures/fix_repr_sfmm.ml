(* Fixture for suspicious-float-min-max over Stdlib.Repr (OCaml 5.4+):
   Repr declares its own min and max, distinct identities from Stdlib's. *)

let errors = [| 1.; nan; 2. |]
let p1 = Array.fold_left Repr.max 0. errors (* FIRE *)
let p2 = Array.fold_left Repr.min infinity errors (* FIRE *)

(* At int the result is specified. *)
let n1 = Array.fold_left Repr.max 0 [| 1; 2 |]

(* A direct call is not first-class. *)
let n2 x = Repr.max 0. x
