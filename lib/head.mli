(*---------------------------------------------------------------------------
   Copyright (c) 2026 Invariant Systems. All rights reserved.
   SPDX-License-Identifier: ISC
  ---------------------------------------------------------------------------*)

(** Heads: what a typed finding stands on, and whether the user wrote it.

    A typed node's head is the constructor of an expression, pattern or
    structure item ([Texp_apply], [Tpat_var], [Tstr_value], …), or the sort of a
    node that has none: a value binding, a declaration (value, type,
    constructor, label, extension constructor), a module binding, a core type,
    or a declared name. The pre-PPX parse of the unit's source has heads too,
    and the type checker of this compiler minor types each parse head to a known
    set of typed heads ({!table}): [Pexp_apply] to [Texp_apply], [Pexp_ident] to
    [Texp_ident] or [Texp_instvar], a [let] whose pattern holds a constructor to
    [Texp_match], a format string to [Texp_construct]. A typed node is the
    user's when the parse has, at its span, a node whose head types to its own.
    An extension node types to nothing but the compiler's two built-ins
    ([[%extension_constructor]], [[%atomic.loc]]): a node a rewriter wrote at
    the span of the extension it expanded is not the user's, ghost or not.

    Internal: the engine's emit contract reads it ([Engine]); rules never do. *)

type t
(** The type for typed heads. *)

(** {1:anchors Anchors}

    A finding carries a location, not a node; the location alone cannot say
    which node it was taken from (a rewriter may give a generated node a user
    node's span). The dispatch can: each kind's [anchor] is the head of the node
    spanning [start] to [stop] found in the value the callback was given,
    outermost first, and failing that among the dispatched node's enclosing
    nodes ([frame]), nearest first. [None] when no node there has that span. The
    engine closes an anchor over its node only when a callback returns findings,
    and calls it only for a typed finding that reaches the check, so a dispatch
    that returns nothing costs nothing. *)

type 'a anchor = 'a -> Ctx.frame -> start:int -> stop:int -> t option
(** The type for a dispatch kind's anchors. *)

val expression : Typedtree.expression anchor
(** [expression e] searches [e] and the nodes below it. *)

val pattern : Typedtree.pattern anchor
(** [pattern p] searches [p] and the nodes below it. *)

val value_binding : Typedtree.value_binding anchor
(** [value_binding vb] searches [vb] and the nodes below it. *)

val type_declarations : Typedtree.type_declaration list anchor
(** [type_declarations ds] searches the group's declarations. *)

val let_expression :
  (Location.t * Asttypes.rec_flag * Typedtree.value_binding list) anchor
(** [let_expression (loc, _, vbs)] is the [Texp_let] at [loc], else searches
    [vbs]. *)

val let_item :
  (Location.t * Asttypes.rec_flag * Typedtree.value_binding list) anchor
(** [let_item (loc, _, vbs)] is the [Tstr_value] at [loc], else searches [vbs].
*)

val module_binding : Rule.Module_binding.t anchor
(** [module_binding mb] is the name at [Rule.Module_binding.name_loc], else the
    binding at [Rule.Module_binding.loc] — a [Texp_struct_item] for a
    [let module]. *)

val export : Unit.Export.t anchor
(** [export x] is the declared name at the row's implementing declaration
    ([Unit.Export.implementation]). *)

(** {1:table The parse's heads} *)

type table
(** The type for the heads of a parse, by span. *)

val table : Parsetree.structure -> table
(** [table str] is, for each span of [str], the typed heads its nodes type to.
*)

val corresponds : table -> start:int -> stop:int -> t -> bool
(** [corresponds tbl ~start ~stop h] is [true] iff a node of [tbl]'s parse
    spanning from [start] to [stop] types to [h]. *)
