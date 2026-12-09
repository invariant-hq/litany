(* Fixture for invalid-nan-comparison over Stdlib.Repr (OCaml 5.4+). *)

let x = 0.0
let p1 = Repr.equal x nan (* FIRE *)
let p2 = Repr.equal Float.nan x (* FIRE *)

(* compare is a total order, physical equality is not constant. *)
let n1 = Repr.compare x nan
let n2 = Repr.phys_equal x nan
