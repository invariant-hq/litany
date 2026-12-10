(*---------------------------------------------------------------------------
   Copyright (c) 2026 Invariant Systems. All rights reserved.
   SPDX-License-Identifier: ISC
  ---------------------------------------------------------------------------*)

(** First sets: sets of expression heads.

    An expression's head is the constructor of its [exp_desc]. A pattern's first
    set holds every head an expression it matches can have ([Pat] computes it);
    the engine calls an expression callback only at the heads its rule declares
    ([Rule.expr ?first]). Internal: rule code names [Pat.first], never this
    module. *)

type t
(** The type for sets of heads. *)

val all : t
(** [all] holds every head: the set of a pattern that cannot know its node's
    head ([Pat.__], a type-directed or non-expression pattern). *)

val empty : t
(** [empty] holds no head. *)

val union : t -> t -> t
(** [union s s'] holds the heads of [s] and of [s']. *)

val ident : t
(** The singleton sets of the heads [Pat]'s combinators test. *)

val constant : t
val let_ : t
val function_ : t
val apply : t
val match_ : t
val try_ : t
val tuple : t
val construct : t
val record : t
val field : t
val ifthenelse : t
val sequence : t

val count : int
(** [count] is the number of heads: [index e] is in \[[0];[count - 1]\]. *)

val index : Typedtree.expression -> int
(** [index e] is the rank of [e]'s head. *)

val mem : int -> t -> bool
(** [mem i s] is [true] iff the head of rank [i] is in [s]. *)
