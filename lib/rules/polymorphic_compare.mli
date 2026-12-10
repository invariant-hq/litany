(*---------------------------------------------------------------------------
   Copyright (c) 2026 Invariant Systems. All rights reserved.
   SPDX-License-Identifier: ISC
  ---------------------------------------------------------------------------*)

(** Polymorphic comparisons and the operand-type walk.

    The matching shared by [suspicious-polymorphic-compare-on-opaque] and
    [suspicious-polymorphic-compare-on-abstract]: which applications compare
    polymorphically, which operands they compare, and the walk through the
    containers the primitives descend into. The rules differ only in the head
    they look for. *)

type stdlib =
  | Opaque  (** A representation that is not the value it encodes. *)
  | Closure  (** A [Seq.t]: comparing it raises. *)

val stdlib_head : Litany.Unit.t -> Types.type_expr -> stdlib option
(** [stdlib_head u ty] is the stdlib head [ty] names, by declaration identity:
    [Hashtbl.t], [Buffer.t], [Dynarray.t], a [Set.Make] or [Map.Make] instance
    ({!Opaque}), or [Seq.t] ({!Closure}). Abbreviations are not expanded. *)

val find :
  Litany.Unit.t ->
  Typedtree.expression ->
  (Types.type_expr -> 'a option) ->
  'a option
(** [find u e head] is the first [head] answer over the types a polymorphic
    comparison at [e] walks, and [None] when [e] is none. [e] is one when
    [=], [<>], [<], [>], [<=], [>=], [compare], [min], or [max] resolves to
    its [Stdlib] declaration (or [Repr.equal], [Repr.compare], [Repr.min],
    [Repr.max] to its [Stdlib.Repr] one) applied
    to two arguments, or [List.mem], [List.assoc], [List.assoc_opt], or
    [List.mem_assoc] to its key and list; the operands are both arguments, or
    the key. When an operand is built only of literals, constructors, tuples
    and arrays over scalar leaves ([[]], [None], [[||]], [Int n]), the
    comparison stops where that operand ends and [find] is [None]. Each
    operand's type is tried with [head], then the arguments of [list],
    [array], [option] and the components of an unlabeled tuple, recursively;
    abbreviations are not expanded. *)

val first : Litany.Pat.first list
(** [first] is the first sets of the expressions {!find} answers at: a rule
    whose findings all come through [find] declares it
    ([Litany.Rule.expr ~first]). *)
