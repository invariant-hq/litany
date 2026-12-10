(*---------------------------------------------------------------------------
   Copyright (c) 2026 Invariant Systems. All rights reserved.
   SPDX-License-Identifier: ISC
  ---------------------------------------------------------------------------*)

(** Items and their limit.

    What [long-function] and [deep-nesting] share: which bindings they measure,
    where a finding about one stands, and the one option both take. *)

val measured : Litany.Ctx.t -> Typedtree.value_binding -> bool
(** [measured c vb] is [true] iff [vb] is an item ({!Litany.Ctx.item}: a
    structure-level binding, each member of a [let rec … and …] apart, reached
    through modules, functors, [include] and constraints) whose location is not
    ghost. A [binding] callback that asks this first sees each item exactly
    once. *)

val name : Typedtree.value_binding -> string * Location.t
(** [name vb] is the name [vb] binds and its location, the anchor of a finding
    about the item: the variable of [let f …] or of an alias [let (… as f)],
    else ["this binding"] at the whole pattern ([let () = …], a tuple). *)

val with_limit :
  name:string -> (int option -> Litany.Rule.t) -> int option -> Litany.Rule.t
(** [with_limit ~name rule limit] is [rule limit] declaring the option schema
    [(limit <n>)], [n] a non-negative integer, given exactly once. A form
    without it is refused at the rule's name, naming the option; [rule None] is
    the unconfigured rule, which reports nothing. *)
