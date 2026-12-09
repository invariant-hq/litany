(*---------------------------------------------------------------------------
   Copyright (c) 2026 Invariant Systems. All rights reserved.
   SPDX-License-Identifier: ISC
  ---------------------------------------------------------------------------*)

(** Pure places: an identifier, or a chain of field accesses over one.

    The "same subject" test shared by [suspicious-iteration-mutation],
    [quadratic-list-append]'s loop cell, [quadratic-string-concat-fold]'s loop
    cell, and [guarded-partial-access]. A place involves no application and no
    dereference, so two occurrences of one place denote the same value as long
    as nothing assigns the path between them. Identity is the resolved [Path.t]
    of the root (a same-spelled rebinding is a different place) and the label
    names of the chain (one root has one record type, so equal names are equal
    labels). *)

type t
(** The type for places. *)

val of_expr :
  ?immutable:bool -> Litany.Unit.t -> Typedtree.expression -> t option
(** [of_expr u e] is [e]'s place when [e] is an identifier or a field path
    [x.f.g] over one, and [None] otherwise. With [~immutable:true] a path
    through a [mutable] field is no place either. *)

val same : t -> t -> bool
(** [same a b] is [true] iff [a] and [b] are the same place. *)

val matches : Litany.Unit.t -> t -> Typedtree.expression -> bool
(** [matches u p e] is [true] iff [e] is the place [p]. *)

val dot : t -> string -> t
(** [dot p f] is the place [p.f]. *)
