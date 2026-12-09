(* Fixture for suspicious-physical-equality over Stdlib.Repr (OCaml 5.4+). *)

let s = "litany"
let p1 x = Repr.phys_equal (x, s) (x, s) (* FIRE *)

(* Variables and constants stay clean. *)
let s2 = "other"
let n1 = Repr.phys_equal s s2
let n2 = Repr.phys_equal (1, 2) (1, 2)
