(*---------------------------------------------------------------------------
   Copyright (c) 2026 Invariant Systems. All rights reserved.
   SPDX-License-Identifier: ISC
  ---------------------------------------------------------------------------*)

(** Where a rule's node sits.

    Every node callback ({!Rule.expr}, {!Rule.pattern}, …) receives a context
    first: the unit, the nodes that enclose the dispatched one, and the
    structure-level binding that contains it. The engine keeps the enclosing
    nodes during its one walk of the unit, so a rule that needs to know where a
    node is (inside a loop, under an [if] condition, the operand of [not]) reads
    them here instead of walking the unit again.

    A context is valid only during the callback it is passed to: the engine
    reuses it for the next node. Read it before returning; never keep it. *)

(** Enclosing nodes. *)
module Node : sig
  (** The type for the typed-tree nodes the engine's walk passes through. Ghost
      nodes — the parser's and the type checker's own, such as the
      [Texp_function] of [let f x = …] — are included; their location says which
      they are ([loc_ghost]). *)
  type t =
    | Expression of Typedtree.expression
    | Pattern : 'k Typedtree.general_pattern -> t
        (** Value and computation patterns alike. *)
    | Case : 'k Typedtree.case -> t
        (** A [match], [try], or [function] case: its pattern, guard and
            right-hand side are below it. *)
    | Value_binding of Typedtree.value_binding
    | Binding_op of Typedtree.binding_op  (** A [let*]/[and*] binding. *)
    | Structure_item of Typedtree.structure_item
    | Module_binding of Typedtree.module_binding
    | Module_expr of Typedtree.module_expr
    | Class_expr of Typedtree.class_expr
    | Class_field of Typedtree.class_field
end

type t
(** The type for contexts. *)

val unit : t -> Unit.t
(** [unit c] is the unit being judged. *)

val ancestors : t -> Node.t list
(** [ancestors c] is the nodes enclosing the dispatched node, nearest first, up
    to the unit's root structure (excluded). The dispatched node itself is not
    among them: an expression callback's first ancestor is its parent. Each call
    builds the list afresh, so a rule asks at the nodes that need it, after its
    cheap tests.

    Per kind: a {!Rule.let_group} or {!Rule.type_decl} group's ancestors are
    those of the expression or structure item that holds it, so a group at the
    unit's top level has none; {!Rule.module_binding}'s are those of the
    binding's structure item or [let module] expression. {!Rule.export} and
    {!Rule.attribute} callbacks have no position in the typed tree: [[]]. *)

val item : t -> Typedtree.value_binding option
(** [item c] is the structure-level value binding that contains the dispatched
    node, if any: the binding of a [let] item of the unit's structure or of a
    structure reached from it through modules, functors, [include] and
    constraints, never through an expression (the bindings of a
    [let module … = struct … end in] inside a function belong to the item that
    holds the function). Each member of a [let rec … and …] group is its own
    item. A structure-level binding is its own item; [None] outside every such
    binding (a [;;] expression, a class, a module expression). *)

(**/**)

(* Engine plumbing, not rule-author surface: the engine builds one context
   per unit and moves it along its walk. The frames are the ancestor list
   before it is built — one block per entered node, nothing else. *)

type frame =
  | Root
  | Expression of Typedtree.expression * frame
  | Pattern : 'k Typedtree.general_pattern * frame -> frame
  | Case : 'k Typedtree.case * frame -> frame
  | Value_binding of Typedtree.value_binding * frame
  | Binding_op of Typedtree.binding_op * frame
  | Structure_item of Typedtree.structure_item * frame
  | Module_binding of Typedtree.module_binding * frame
  | Module_expr of Typedtree.module_expr * frame
  | Class_expr of Typedtree.class_expr * frame
  | Class_field of Typedtree.class_field * frame

val v : Unit.t -> t
val frame : t -> frame
val set_frame : t -> frame -> unit
val set_item : t -> Typedtree.value_binding option -> unit

(**/**)
