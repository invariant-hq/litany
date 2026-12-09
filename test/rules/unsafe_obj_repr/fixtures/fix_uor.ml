(* Fixture for unsafe-obj-repr: positives carry the FIRE marker; every
   other line is a negative. *)

type t = A | B of int

(* The review's six, each at its identifier. *)
let r (v : t) = Obj.repr v (* FIRE *)
let o (x : Obj.t) : t = Obj.obj x (* FIRE *)
let f (x : Obj.t) = Obj.field x 0 (* FIRE *)
let s (x : Obj.t) (y : Obj.t) = Obj.set_field x 0 y (* FIRE *)
let tg (x : Obj.t) = Obj.tag x (* FIRE *)
let sz (x : Obj.t) = Obj.size x (* FIRE *)

(* The representation peers. *)
let blk (x : Obj.t) = Obj.is_block x (* FIRE *)
let int (x : Obj.t) = Obj.is_int x (* FIRE *)
let dup (x : Obj.t) = Obj.dup x (* FIRE *)
let nb () = Obj.new_block 0 1 (* FIRE *)

(* First-class references, opened uses, module aliases. *)
let first_class : t -> Obj.t = Obj.repr (* FIRE *)

let opened (x : Obj.t) =
  let open Obj in
  size x (* FIRE *)

module M = Obj

let via_alias (x : Obj.t) = M.tag x (* FIRE *)

(* Obj.magic is unsafe-obj-magic's. *)
let magic (x : int) : string = Obj.magic x

(* Measurement and constants stay clean. *)
let words (x : Obj.t) = Obj.reachable_words x
let closure_tag = Obj.closure_tag

(* Inert uses of Obj.repr (2026-12 review): an identity test across
   types and a size measurement read and cast nothing. *)
let same_block (v : t) (w : int list) = Obj.repr v == Obj.repr w
let other_block (v : t) (x : Obj.t) = x != Obj.repr v
let size_of (v : t) = Obj.reachable_words (Obj.repr v)

(* A repr feeding anything else still fires, under == or not. *)
let tag_eq (v : t) =
  Obj.tag (* FIRE *)
    (Obj.repr v) (* FIRE *)
  == 0

let sized (v : t) =
  Obj.reachable_words
    (Obj.dup (* FIRE *)
       (Obj.repr v)) (* FIRE *)

(* A later use of an alias is a different identity. *)
let use (v : t) = first_class v

(* A shadowing local Obj mints its own identities. *)
module Shadow = struct
  module Obj = struct
    let repr x = x
  end

  let same (x : int) = Obj.repr x
end
