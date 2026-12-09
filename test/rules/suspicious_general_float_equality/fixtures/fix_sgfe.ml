(* Fixture for suspicious-general-float-equality: positives carry the
   FIRE marker; every other case is a spec carve-out or negative plus
   one adversarial extra. *)

let x = Sys.time ()
let y = Sys.time ()

(* Plain float equality. *)
let p1 = x = y (* FIRE *)

(* Computed operands. *)
let p2 a b c = a +. b <> c (* FIRE *)

(* A non-anchor literal is exactly the classic bug. *)
let p3 weight = weight = 0.1 (* FIRE *)

(* nan through an alias is not the nan constant — identity, not
   dataflow: invalid-nan-comparison stays silent there and this rule
   owns the float comparison. *)
let p4 =
  let m = nan in
  x = m (* FIRE *)

(* negative: zero carve-outs, every spelling the lexer allows. *)
let n1 = x = 0.0
let n2 = x <> -0.0
let n3 = x = 0.
let n4 = x = 0x0p0

(* A literal with no exact double, a fraction or an exponent away from
   one, still fires. *)
let p5 = x = 6371007.181 (* FIRE *)
let p6 = x <> 1e-1 (* FIRE *)
let p7 = x = 0.3333333333333333 (* FIRE *)

(* Past the digits the exemption reads, the rule keeps firing. *)
let p8 = x = 1234567890123456789. (* FIRE *)

(* negative: every literal that denotes its double exactly is an anchor
   like zero — integers, dyadic fractions, exponents, hexadecimal. *)
let n14 = x = 1.
let n15 = x <> -2.
let n16 = x = 0.5
let n17 = x = 0.25
let n18 = x = 1e3
let n19 = x = 1_000.0
let n20 = x = 0x1p-3
let n21 = x = 2.5e-1
let n22 = x = 9007199254740992.

(* negative: infinity carve-outs, both modules. *)
let n5 = x = infinity
let n6 = x <> Float.neg_infinity

(* negative: nan constants are invalid-nan-comparison's — the exact
   partition, pinned in both fixtures. *)
let n7 = x = nan
let n8 = x <> Float.nan

(* negative: the blessed exact-comparison spelling. *)
let n9 = Float.equal x y

(* negative (adversarial): a shadowed operator resolves elsewhere. *)
let n10 =
  let ( = ) (a : float) (b : float) = a < b in
  x = y

(* negative: an abbreviation head is conservatively clean. *)
type celsius = float

let n11 (t : celsius) (u : celsius) = t = u

(* negative: orderings are meaningful on floats. *)
let n12 = x < y

(* negative (adversarial extra): physical equality is another
   operator, suspicious-physical-equality's question. *)
let n13 = x == y
