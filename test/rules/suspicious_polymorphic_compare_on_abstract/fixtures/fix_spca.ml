(* Fixture for suspicious-polymorphic-compare-on-abstract: abstract types
   from another unit whose module exports its own equality (Spca_lib).
   Positives carry the FIRE marker; the rest are named negatives. *)

let a = Spca_lib.v1
let b = Spca_lib.v2

(* The abstract type itself, and containers of it. *)
let p1 = a = b (* FIRE *)
let p2 = compare a b (* FIRE *)
let p3 = [ a ] <> [ b ] (* FIRE *)
let p4 = Some a = Some b (* FIRE *)
let p5 = List.mem a [ b ] (* FIRE *)

(* A tuple component. *)
let p6 = List.mem (a, 0) [ (b, 1) ] (* FIRE *)

(* A variant over the module's own abstract type. *)
let w = Spca_lib.wrap a
let p7 = w = Spca_lib.wrap b (* FIRE *)

(* Only compare exported: the message names it. *)
let p8 = Spca_lib.Ordered.v = Spca_lib.Ordered.v (* FIRE *)

(* The module's own equality is the remedy. *)
let n1 = Spca_lib.equal a b

(* A closed operand stops the comparison before any abstract value:
   empty containers, constant constructors, scalar leaves. *)
let xs = [ a ]
let n2 = xs = []
let n3 = Some a <> None
let n4 = [| a |] = [||]
let n5 = w = Spca_lib.Lit 3
let k = 3
let n6 = w = Spca_lib.Lit k

(* No equality exported, an immediate type, an element-wise equal, a
   manifest type, a variant over another module's abstract type. *)
let n7 = Spca_lib.Bare.v = Spca_lib.Bare.v
let n8 = Spca_lib.Imm.v = Spca_lib.Imm.v
let n9 = Spca_lib.Lanes.v = Spca_lib.Lanes.v
let n10 = Spca_lib.Open.v = Spca_lib.Open.v
let n11 = Spca_lib.Holder.v = Spca_lib.Holder.v

(* A module the linted unit seals itself: its author sees the
   representation. *)
module Local : sig
  type t

  val v : t
  val equal : t -> t -> bool
end = struct
  type t = int

  let v = 0
  let equal = Int.equal
end

let n12 = Local.v = Local.v

(* The stdlib containers are suspicious-polymorphic-compare-on-opaque's,
   even where their module exports a bool-returning equal. *)
let d : int Dynarray.t = Dynarray.create ()
let n13 = d = Dynarray.create ()
