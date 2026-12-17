(* Fixture for manual-option-map: positives carry the FIRE marker; every
   other binding is a negative lookalike from the spec plus adversarial
   extras. *)

let render v = string_of_int v

(* The match form: the general lambda rewrite. *)
let p1 o = match o with Some x -> Some (x + 1) | None -> None (* FIRE *)

(* Reversed case order; the rebuild is [f x]: the tighter Option.map f. *)
let p2 o = match o with None -> None | Some v -> Some (render v) (* FIRE *)

(* The function form, parameterized: report only. *)
let p3 f = function Some x -> Some (f x) | None -> None (* FIRE *)

(* The identity rebuild: the match is the scrutinee itself. *)
let p4 o = match o with Some x -> Some x | None -> None (* FIRE *)

(* An applied scrutinee: the fix parenthesizes it. *)
let p5 m =
  (* FIRE *) match List.assoc_opt 1 m with
  | Some x -> Some (x * 2)
  | None -> None

(* Argument position: the parser's location for a parenthesized match
   includes the author's parentheses, and the application replacement is
   not self-delimiting — the fix restores the pair or the call
   re-associates as [(Option.is_some Option.map) ...]. *)
let p6 o =
  Option.is_some
    (match o with Some x -> Some (x + 1) | None -> None) (* FIRE *)

(* negative: a guard *)
let n1 p o = match o with Some x when p x -> Some x | _ -> None

(* negative: a wildcard None arm — clean in v1 (recorded extension) *)
let n2 f o = match o with Some x -> Some (f x) | _ -> None

(* negative: the Some arm does not rebuild Some — Option.bind territory *)
let n3 f o = match o with Some x -> f x | None -> None

(* negative (adversarial): user Some/None constructors *)
module UserOpt = struct
  type t = Some of int | None

  let keep v = match v with Some x -> Some x | None -> None
end

(* negative: a deep payload pattern *)
let n5 o = match o with Some (Some x) -> Some x | None -> None
[@@warning "-8"]

(* negative: an exception arm is not a value case *)
exception E

let n6 f =
  match f () with Some x -> Some x | None -> None | exception E -> None

(* negative (adversarial extra): an aliased payload is a different shape *)
let n7 o = match o with Some _x as s -> s | None -> None

(* A fix-site scope where [Option] is not the standard library's: the
   map rewrite would call the local [Option.map], so the fix spells
   [Stdlib.Option.map]. *)
module Shadowed = struct
  module Option = struct
    let map _ o = o
  end

  let s1 o = match o with Some x -> Some (x + 1) | None -> None (* FIRE *)
end

(* A comment the rewrite would delete withholds the fix. *)
let c1 o = match o with Some x -> Some (x + 1) | (* no *) None -> None (* FIRE *)

(* A coerced payload is a transformation, not the identity: the
   scrutinee has the narrow type, so the fix maps the coercion. *)
type narrow = [ `A ]
type wide = [ `A | `B ]

let k1 (o : narrow option) : wide option =
  match o with Some x -> Some (x :> wide) | None -> None (* FIRE *)

(* A unary minus is [( ~- )] applied, but its slice is [-], which names
   subtraction: the fix keeps the application. *)
let u1 o = match o with Some x -> Some (-x) | None -> None (* FIRE *)
let u2 o = match o with Some x -> Some (-.x) | None -> None (* FIRE *)

(* A parenthesis in a character literal closes nothing. *)
let g _ o = o
let h _ = Some 1
let l1 = match (g '(') @@ (h ')') with Some x -> Some (x + 1) | None -> None (* FIRE *)

(* [Option.map (fun x -> E) o] reads [E] before it knows the type of [x]: an
   [E] that needs it keeps its match. *)
type r = { a : int; c : int }
type s = { a : string }
type never = |

let d1 (o : r option) = match o with Some x -> Some x.a | None -> None (* FIRE *)
let d2 (o : (a:int -> b:int -> int) option) =
  match o with Some x -> Some (x ~b:1 ~a:2) | None -> None (* FIRE *)

let d3 (o : < m : 'a. 'a -> 'a > option) =
  match o with Some x -> Some (x#m 1, x#m "") | None -> None (* FIRE *)

let d4 (o : (int, never) result option) =
  match o with Some x -> Some (match x with Ok v -> v) | None -> None (* FIRE *)

let d5 (o : ((int -> int) -> int) option) (f : ?k:int -> int -> int) =
  match o with Some x -> Some (x f) | None -> None (* FIRE *)

let d6 (o : ((int -> string, unit, string) format -> int -> string) option) =
  match o with Some x -> Some (x "%d") | None -> None (* FIRE *)

(* A variable that the match's types give labels or a format: a label left
   out past the first, a function the scrutinee types, a formal label the call
   leaves out. A labelled function of the unit is a variable too. *)
let d11 (o : (x:int -> y:int -> z:int -> int) option) =
  match o with Some f -> Some (f ~x:1 ~z:3) | None -> None (* FIRE *)

let h (_ : (int -> string, unit, string) format -> int -> string) = Some 1
let d12 k = match h k with Some x -> Some (k "%d" x) | None -> None (* FIRE *)
let d13 (o : (a:int -> int) option) = match o with Some f -> Some (f 1) | None -> None [@@warning "-6"] (* FIRE *)
let lab ~l = l + 1
let e5 o = match o with Some x -> Some (lab x) | None -> None [@@warning "-6"] (* FIRE *)

(* A match of values is polymorphic, and so is what it binds. *)
let idf : ('a -> 'a) option = None
let d7 = match idf with Some f -> Some (f, 1) | None -> None (* FIRE *)
let d8 () = match idf with Some f -> Some (f 1, f "") | None -> None (* FIRE *)
let d14 = ((match Some 1 with Some x -> Some (x, x) | None -> None), fun y -> y) (* FIRE *)
let _ = (snd d14 1, snd d14 "")

let d15 =
  let p = match Some 1 with Some x -> Some (x, x) | None -> None (* FIRE *) in
  (p, fun y -> y)

let _ = (snd d15 1, snd d15 "")

type poly = { v : 'a. ('a -> 'a) * (int * int) option }

let d16 = { v = ((fun y -> y), match Some 1 with Some x -> Some (x, x) | None -> None) } (* FIRE *)

(* A type or an attribute outside [E] would be lost: no fix. *)
let d9 o = match o with Some (x : int) -> Some [ x ] | None -> None (* FIRE *)
let d10 o = match[@warning "-4"] o with Some x -> Some (x + 1) | None -> None (* FIRE *)

(* These read the same on their own. *)
let e1 (o : r option) = match o with Some x -> Some (x.c, { a = "" }.a) | None -> None (* FIRE *)
(* A call is no value, so neither is the match that holds one: binding it
   loses nothing. *)
let e2 l = let r = match l with Some x -> Some (ref x) | None -> None in r (* FIRE *)
let e3 f o = match o with Some x -> Some (f x : int) | None -> None (* FIRE *)
let e4 o = match o with Some x -> Some (Printf.sprintf "%d" x, [ x ]) | None -> None (* FIRE *)
