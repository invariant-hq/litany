(* Fixture for suspicious-physical-equality: positives carry the FIRE
   marker; the rest are the prior implementation's conservative exclusions. *)

let s = "litany"
let by = Bytes.of_string s
let fl = 1.0
let arr = [| 1 |]
let i32 = 0l
let n64 = 0n
let tup = (1, 2)
let fn x = x + 1

(* Proven immutable boxed operands under the canonical operators. *)
let p1 = s == "other" (* FIRE *)
let p3 = fl == 2.0 (* FIRE *)
let p5 = i32 == 1l (* FIRE *)
let p6 = n64 != 1n (* FIRE *)
let p7 = tup == (3, 4) (* FIRE *)
let p9 = 1 == 2 || s != s (* FIRE *)

(* Mutable operands: identity is defined there ("physical modification of
   e1 also affects e2", repr.mli) — a sentinel array, a shared buffer. *)
let n12 = by != by
let n13 = arr == [| 2 |]
let n14 = Float.Array.make 1 0. == Float.Array.make 1 0.

(* Functions: [==] is the one comparison that does not raise, so it is
   the remedy invalid-function-comparison points to. *)
let n15 = fn == fn

(* The identity fast path before a structural test, on operands typed
   [string] (an operand typed through [String.equal]'s [String.t] is an
   abbreviation head and stays clean regardless). *)
let s2 = "other"
let n16 = s == s2 || String.equal s s2
let n17 = s != s2 && not (String.equal s2 s)

type r = { name : string }

let n18 x y = x.name == y.name || x.name = y.name

(* A fast path guarding a test of other operands is no fast path; a [!=]
   before [||] is not the idiom either. *)
let p10 = s == s2 || String.equal s "x" (* FIRE *)
let p11 = s != s2 || String.equal s s2 (* FIRE *)
let p12 x y = x.name == y.name || x.name = x.name (* FIRE *)

(* Immediate operands: physical comparison is exact there. *)
let n1 = 1 == 2
let n2 = 'a' != 'b'
let n3 = true == false
let n4 = () == ()

(* Unknown immediacy stays clean: variables, user types, abbreviations,
   parameterized predefs. *)
let n5 a b = a == b

type t = A | B

let n6 = A == B

type alias = string

let n7 (x : alias) (y : alias) = x == y
let n8 = Some s == Some s
let n9 = [ 1 ] == [ 1 ]

(* Shadowed operators and partial applications. *)
let n10 (a : string) b =
  let ( == ) _ _ = false in
  a == b

let n11 (a : string) = Stdlib.( == ) a
