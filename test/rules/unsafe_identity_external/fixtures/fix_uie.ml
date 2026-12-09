(* Fixture for unsafe-identity-external: uses of a %identity external
   declared outside the stdlib, one finding per declaration per unit. *)

type token = int

(* The declaration itself is not a use. *)
external no_token : unit -> token = "%identity"

(* One use: the plain message. *)
let p1 = no_token () (* FIRE *)

(* Three uses of one cast, direct and first-class: one finding at the
   first, the count in its message. *)
external code : bool -> int = "%identity"

let p2 = code true (* FIRE *)
let n1 = code false
let n2 = List.map code [ true ]

(* Through an interface written [external], and through a module alias:
   one cluster. *)
let p3 = Fix_uie_dep.to_int Fix_uie_dep.v (* FIRE *)

module D = Fix_uie_dep

let n3 = D.to_int D.v

(* A local module's external. *)
let p4 =
  let module M = struct
    external of_int : int -> bool = "%identity"
  end in
  M.of_int 1 (* FIRE *)

(* Two type variables: Obj.magic itself, renamed. *)
external cast : 'a -> 'b = "%identity"

let p5 : int = cast 'a' (* FIRE *)

(* An interface that re-exports the cast through [val] hides the
   primitive. *)
let n4 = Fix_uie_dep.to_int_hidden Fix_uie_dep.v

(* Later uses of a value bound to a call are ordinary values. *)
let n5 = p1 + 1

(* The stdlib's own %identity externals belong to unsafe-obj-magic,
   unsafe-obj-repr, or nobody. *)
let n6 : int = Obj.magic 0
let n7 = Obj.repr 1
let n8 = Char.unsafe_chr 65

(* An identity from a type to itself casts nothing (Base's [id] kind). *)
external id : 'a -> 'a = "%identity"
external same_int : int -> int = "%identity"
external same_list : 'a list -> 'a list = "%identity"

let n11 = id 1
let n12 = same_int 1
let n13 = same_list [ 1 ]

(* Another primitive is not a cast. *)
external length : string -> int = "%string_length"

let n9 = length "abc"

(* A shadowing value of the same name is not the external. *)
let n10 =
  let code b = if b then 1 else 0 in
  code true
