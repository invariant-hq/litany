(* Fixture for suspicious-physical-equality: positives carry the FIRE
   marker; the rest are named negatives. A positive compares against a
   block the operand itself allocates, so the answer is fixed. *)

let s = "litany"
let fl = 1.0
let arr = [| 1 |]
let fn x = x + 1

type r = { name : string; size : int }
type m = { mutable count : int }
type 'a box = Box of 'a
type u = U of string [@@unboxed]
type ur = { inner : string } [@@unboxed]

(* A tuple with a variable component: the raven test_npy.ml:399 shape. *)
let p1 r m r' m' = (r, m) != (r', m') (* FIRE *)

(* Either side, every allocating form. *)
let p2 x y = y == (x, 1) (* FIRE *)
let p3 x y = { name = x; size = 1 } == y (* FIRE *)
let p4 x y = y == { x with size = 2 } (* FIRE *)
let p5 x y = Some x == y (* FIRE *)
let p6 x y = Box x != y (* FIRE *)
let p7 x y = `Tag x == y (* FIRE *)
let p8 x = x ^ "!" == s (* FIRE *)
let p9 = "a" ^ "b" == "ab" (* FIRE *)
let p10 = fn == fun x -> x + 1 (* FIRE *)
let p11 x = [ x ] == [] (* FIRE *)

(* A mutable record is always fresh, constant fields or not. *)
let p12 y = { count = 0 } == y (* FIRE *)

(* Constants: ocamlopt emits one static copy of an immutable constant
   block, so [(1, 2) == (1, 2)] is true natively and false in bytecode —
   not the always-wrong shape. *)
let n1 = (1, 2) == (1, 2)
let n2 x = x == Some "a"
let n3 x = x == [ 1; 2 ]
let n4 x = x == { name = "a"; size = 1 }
let n5 x = x == `Tag (1, None)
let n6 = s == "litany"
let n7 = fl == 2.0

(* Constant constructors and immediates. *)
let n8 x = x == None
let n9 = 1 == 2
let n10 x = x != []

(* Variables, field reads, and calls: identity may be the point (a
   sentinel, a cache, an unchanged-result fast path). *)
let n11 a b = a == b
let n12 x y = x.name == y.name || x.name = y.name
let n13 x = fn x == fn x

(* An [@@unboxed] constructor or record is its argument: no block. *)
let n14 x y = U x == U y
let n15 x y = { inner = x } == { inner = y }

(* Array literals: a recorded false negative ([[||]] is a shared atom). *)
let n16 = arr == [| 2 |]

(* Shadowed operators and partial applications. *)
let n17 a b =
  let ( == ) _ _ = false in
  (a, 1) == b

let n18 a = Stdlib.( == ) (a, 1)
