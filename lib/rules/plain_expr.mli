(*---------------------------------------------------------------------------
   Copyright (c) 2026 Invariant Systems. All rights reserved.
   SPDX-License-Identifier: ISC
  ---------------------------------------------------------------------------*)

(** When an expression can be typed somewhere else.

    Shared by the rules that turn a [match] into a call or an [if]. The type
    checker reads a program in order and uses what it already knows: in
    [match o with Some x -> Some x.a | None -> None] it knows [x] when it reads
    [x.a], and in [Option.map (fun x -> x.a) o] it does not. *)

val is :
  Litany.Unit.t ->
  ?bound:Ident.t * Types.type_expr ->
  Typedtree.expression ->
  bool
(** [is u ~bound:(x, ty) e] is [true] only if [e] has the same meaning where
    neither the type of [x], which the replaced pattern bound at [ty], nor the
    type expected of [e] is known. [e] is made of:

    - variables, constants, tuples, polymorphic variants, [if] and [fun] with
      variables for parameters;
    - constructors, fields and records whose name means the same with no type
      expected;
    - calls of a function named through a module ([M.f]) with any arguments, of
      which only the first may be a format;
    - calls of a variable with unlabelled arguments alone, all given, none a
      format.

    [x] is used at [ty] alone, so not as a polymorphic value. *)

val generalised : Litany.Ctx.t -> Typedtree.expression -> bool
(** [generalised c e] is [true] if [e], the node of [c], may make what holds it
    polymorphic: it is a value for the type checker, and between it and the
    nearest function around it lies a [let] whose bound expression's type has
    variables, a record with a polymorphic field, or a class field. A [match] of
    values can, a call cannot. A function is a value whatever its body is. *)

val rewrite :
  Typedtree.expression ->
  Litany.Fix.piece list ->
  title:string ->
  safe:bool ->
  Litany.Fix.t
(** [rewrite e pieces ~title ~safe] replaces [e] with [pieces]. Without [safe]
    the fix is {!Litany.Fix.downgrade}d and its title says it may not
    type-check. *)
