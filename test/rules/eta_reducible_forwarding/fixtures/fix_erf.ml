(* Fixture for eta-reducible-forwarding: each FIRE marker sits on a
   binding that only forwards its parameters, in order, to a single
   identifier callee; every other binding is a negative from the spec
   plus the omitted-label adversarial. Warnings 6 (omitted labels in a
   total application) and 39 (unused rec) are what two negatives
   exhibit and are disabled for this library alone (see the fixture
   dune). *)

let my_id x = x
let my_add3 a b c = a + b + c
let labeled_add ~x ~y = x + y
let step x = x + 1
let g_opt ?(d = 0) x = x + d
let make_h () x = x + 1

(* A one-parameter forward. *)
let wrapper x = my_id x (* FIRE *)

(* Three parameters, in order. *)
let xx p q r = my_add3 p q r (* FIRE *)

(* An operator called prefix is a forward like any other. *)
let my_plus x y = ( + ) x y (* FIRE *)

(* Every kind of operator name: the message must write each in
   parentheses, the only form in which it is an expression. *)
module Ops = struct
  let ( + ) = Stdlib.( + )
  let ( mod ) = Stdlib.( mod )
  let ( or ) = Stdlib.( || )
  let ( let* ) x f = Option.bind x f (* FIRE *)
  let ( and+ ) a b = (a, b)
  let ( .%() ) a i = Array.get a i (* FIRE *)
end

open Ops

let op_mod x y = ( mod ) x y (* FIRE *)
let op_land x y = ( land ) x y (* FIRE *)
let op_lor x y = ( lor ) x y (* FIRE *)
let op_lxor x y = ( lxor ) x y (* FIRE *)
let op_lsl x y = ( lsl ) x y (* FIRE *)
let op_lsr x y = ( lsr ) x y (* FIRE *)
let op_asr x y = ( asr ) x y (* FIRE *)
let op_or x y = ( or ) x y (* FIRE *)
let op_mul x y = ( * ) x y (* FIRE *)
let op_pow x y = ( ** ) x y (* FIRE *)
let op_deref x = ( ! ) x (* FIRE *)
let op_let x f = ( let* ) x f (* FIRE *)
let op_and a b = ( and+ ) a b (* FIRE *)
let op_index a i = ( .%() ) a i (* FIRE *)
let op_dot_plus x y = Ops.( + ) x y (* FIRE *)
let op_dot_mod x y = Ops.( mod ) x y (* FIRE *)
let op_dot_let x f = Ops.( let* ) x f (* FIRE *)

(* Names that only start like an operator. *)
let modulo x = x + 1
let letter x = x + 1
let via_modulo x = modulo x (* FIRE *)
let via_letter x = letter x (* FIRE *)

(* A raw identifier is a name only with its escape. *)
let \#method x = x + 1
let via_raw x = \#method x (* FIRE *)

module Raw = struct
  let \#val x = x + 1
end

let via_raw_dot x = Raw.\#val x (* FIRE *)

(* The message names the callee as written: [Inner.twice] resolves
   through the open, and the message says [twice]. *)
module Inner = struct
  let twice x = 2 * x
end

open Inner

let doubled x = twice x (* FIRE *)

(* negative: an operator applied infix names an operation, it does not
   forward a call. *)
let my_add x y = x + y

(* negative: an annotated parameter pins the type — [my_id] is
   ['a -> 'a], the wrapper [int -> int]. *)
let int_id (x : int) = my_id x

(* Against a monomorphic callee the annotation cannot change the type:
   [step] is [int -> int] already. *)
let step_int (x : int) = step x (* FIRE *)

(* negative: so does a constraint on the body. *)
let int_id2 x : int = my_id x

(* negative: and a coercion on an argument. *)
type narrow = [ `A ]
type wide = [ `A | `B ]

let widen x = my_id (x :> wide)
let narrow_a : narrow = `A

(* rec with a distinct callee: the forwarding proof stands. *)
let rec go x = step x (* FIRE *)

(* Adversarial: a partial forward is still eta-reducible — the type is
   the callee's remaining arrows. *)
let partial x = my_add3 x (* FIRE *)

(* Argument reuse: positional identity fails. *)
let good_wrapper x = my_add x x

(* Reordered: not a forward. *)
let flipper x y z = my_add3 y z x

(* Labeled application refuses. *)
let labeled_wrapper a b = labeled_add ~x:a ~y:b

(* The probe-pinned erasure case: the application commits [?d], and the
   omission in the argument list refuses the shape. *)
let opt_wrapper x = g_opt x

(* Extra argument: count mismatch. *)
let extra x y = my_add3 x y 0

(* The callee is not an identifier: forcing it once per call differs. *)
let forced x = (make_h ()) x

(* The callee is the binding: [let rec self = self] is illegal and the
   wrapper is not a wrapper. *)
let rec self x = self x

(* Adversarial: labels omitted in a total application still carry the
   callee's labels — refused, exactly like the spelled-out form. *)
let omitted a b = labeled_add a b

let all () =
  wrapper 1 + xx 2 3 4 + my_add 5 6 + go 7 + partial 8 9 10 + good_wrapper 11
  + flipper 12 13 14 + labeled_wrapper 15 16 + opt_wrapper 17 + extra 18 19
  + forced 20 + self 21 + omitted 22 23 + my_plus 24 25 + int_id 26
  + int_id2 27 + step_int 30 + doubled 31
  + match widen narrow_a with `A -> 28 | `B -> 29
