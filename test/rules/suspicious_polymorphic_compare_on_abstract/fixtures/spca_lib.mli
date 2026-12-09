(* Support unit for the suspicious-polymorphic-compare-on-abstract
   fixture: types abstract in this interface, some whose module exports
   its own equality. *)

type t
(** Abstract, with [equal] and [compare] below. *)

type w = Lit of int | Abs of t
(** A variant over the module's own abstract type. *)

val v1 : t
val v2 : t
val wrap : t -> w
val equal : t -> t -> bool
val compare : t -> t -> int

(** Only [compare] exported. *)
module Ordered : sig
  type t

  val v : t
  val compare : t -> t -> int
end

(** No equality exported. *)
module Bare : sig
  type t

  val v : t
end

(** Immediate: polymorphic comparison is integer comparison. *)
module Imm : sig
  type t [@@immediate]

  val v : t
  val equal : t -> t -> bool
end

(** An [equal] that answers element-wise, not with a [bool]. *)
module Lanes : sig
  type t

  val v : t
  val equal : t -> t -> bool list
end

(** A manifest type: its representation is public. *)
module Open : sig
  type t = int

  val v : t
  val equal : t -> t -> bool
end

(** A variant over another module's abstract type: not followed. *)
module Holder : sig
  type h = H of Ordered.t

  val v : h
  val equal : h -> h -> bool
end
