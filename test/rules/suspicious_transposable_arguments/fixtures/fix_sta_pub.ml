(* The mli-backed companion: the interface decides the export surface,
   joined by root value name. *)

let shown m fn msg = failwith (m ^ fn ^ (msg : string)) (* FIRE *)
let hidden (a : string) (b : string) (c : string) = a ^ b ^ c
let use () = (shown "a" "b" "c" : unit) = ignore (hidden "d" "e" "f")

(* negative: this binding shares an exported name, but the export is the
   later binding that shadows it — the export joins its own declaration,
   never a namesake. *)
let again (a : string) (b : string) (c : string) = a ^ b ^ c
let again = String.length (again "x" "y" "z")
