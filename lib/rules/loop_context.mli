(*---------------------------------------------------------------------------
   Copyright (c) 2026 Invariant Systems. All rights reserved.
   SPDX-License-Identifier: ISC
  ---------------------------------------------------------------------------*)

(** The lexical context of an expression: is it inside a loop, under which
    conditions, and how deep in an else-if chain.

    The parent context a rule callback does not carry, recovered by a
    [Tast_iterator] walk of the tree the engine dispatches
    ([Unit.implementation]) — the [redundant-option-comparison] [link_operand]
    method — pruned to expressions whose span encloses the target and decided by
    physical identity. Run it only at rare nodes: it walks the unit. Shared by
    the loop cells of [quadratic-list-append] and
    [quadratic-string-concat-fold], and by [guarded-partial-access]. *)

type t = {
  in_loop : bool;
      (** The target is lexically inside a [for] or [while] body, or inside a
          literal [fun] passed to an iterator: the [iter]/[iteri] of [List],
          [Array], [Seq], [String], [Bytes], [Dynarray], [List.iter2],
          [Array.iter2], [Seq.iter2], [Hashtbl.iter] (and its functor
          instances), [Queue.iter], [Stack.iter] — unlabeled applications only.
          A [fun] anywhere else inside a loop body stays in the loop. *)
  conditions : Typedtree.expression list;
      (** The conditions of every enclosing [if] (either branch) and the guard
          of every enclosing [when] case, innermost first. *)
  in_while_condition : bool;
      (** The target is inside the condition of a [while] loop. *)
  else_depth : int;
      (** When the target is the else branch of an [if] that is itself the else
          branch of an [if], and so on: the number of [if]s in that chain above
          the target ([0] when the target is no else branch). *)
}

val of_expr : Litany.Unit.t -> Typedtree.expression -> t option
(** [of_expr u e] is [e]'s context in [u]'s implementation, or [None] when [e]
    is not reached (a ghost-only path). *)

val exists : (Typedtree.expression -> bool) -> Typedtree.expression -> bool
(** [exists f e] is [true] iff [f] holds of [e] or of one of its
    sub-expressions. *)
