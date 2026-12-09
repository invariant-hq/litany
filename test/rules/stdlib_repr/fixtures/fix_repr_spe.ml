(* Fixture for suspicious-physical-equality over Stdlib.Repr (OCaml 5.4+). *)

let s = "litany"
let s2 = "other"
let p1 = Repr.phys_equal s s2 (* FIRE *)

(* The fast path, and a mutable operand, stay clean. *)
let n1 = Repr.phys_equal s s2 || String.equal s s2
let n2 = Repr.phys_equal [| 1 |] [| 1 |]
