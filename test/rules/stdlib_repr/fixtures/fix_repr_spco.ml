(* Fixture for suspicious-polymorphic-compare-on-opaque over Stdlib.Repr
   (OCaml 5.4+). *)

let h1 : (string, int) Hashtbl.t = Hashtbl.create 3
let h2 : (string, int) Hashtbl.t = Hashtbl.create 3
let p1 = Repr.equal h1 h2 (* FIRE *)
let p2 = Repr.compare h1 h2 (* FIRE *)
let p3 = Repr.min h1 h2 (* FIRE *)
let p4 = Repr.max (Buffer.create 1) (Buffer.create 2) (* FIRE *)

(* Physical equality is another rule's territory. *)
let n1 = Repr.phys_equal h1 h2
