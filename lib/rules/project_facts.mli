(*---------------------------------------------------------------------------
   Copyright (c) 2026 Invariant Systems. All rights reserved.
   SPDX-License-Identifier: ISC
  ---------------------------------------------------------------------------*)

(** Facts and the solver shared by the cross-module rules.

    [dead-code] and [unused-export] read one graph: a node per value
    declaration, edges from each declaration (or a unit's module level) to
    the declarations its definition uses, read from the typed tree. One
    private module owns the facts, their collection and the reachability
    both rules interpret. Support module of [litany_rules], not a rule and
    not re-exported.

    Every payload is plain data — strings, [Shape.Uid.t], [Location.t] — so
    facts are Marshal-safe as [Litany.Rule.project] requires. *)

type unit_id = { dir : string; name : string }
(** A unit's identity: its object directory and its compilation unit name.
    Two units may share a name (two executables each with a [main.ml]). *)

type decl = {
  uid : Shape.Uid.t;
  name : string;  (** Dotted path from the unit's top level. *)
  anchor : Location.t option;
      (** [Some] for a candidate: the location is not ghost and lies in the
          unit's origin — its [.ml], or its [.mli] for an export row — and
          is rewritten to the adapter's path. *)
  root : bool;
      (** It carries an allow for [dead-code] (in either file, or on a
          module around it), or it is a library export in the open world. *)
  exported : bool;  (** It is a library's export. *)
}
(** The type for one value declaration: a definition of the implementation
    (module level, through submodules) or an export row of the interface. *)

type target = {
  unit_name : string;
  dir : string option;
      (** The directory of the interface the compiler read for
          [unit_name], when the unit's lookups recorded one. *)
  uid : Shape.Uid.t;
}
(** The type for the declaration a use names. *)

type t = {
  unit : unit_id;
  decls : decl list;
  same : (Shape.Uid.t * Shape.Uid.t) list;
      (** (interface item, definition) pairs of the unit's own interface
          check: one declaration. *)
  uses : (Shape.Uid.t option * target) list;
      (** (user, used): the user is a declaration of the unit, or [None] for
          its module level. *)
}
(** The type for one unit's facts. *)

val collect : closed_world:bool -> Litany.Unit.t -> t list
(** [collect ~closed_world u] is [u]'s facts, one record. Uses are the
    [Texp_ident]s and binding operators of the implementation, generated
    ones included, each attributed to the module-level declaration whose
    definition holds it; a binding that names nothing is the module level. An inclusion check other
    than the unit's against its own interface (an ascription, a functor
    application, packing a first-class module) is a use of each definition
    it required, by the declaration that holds the check when the module's
    signature is in view, else by the module level. Values declared in a
    functor's body or an application's argument are not declarations: what
    they use is used by the module level. [closed_world] keeps library
    exports from being roots. *)

type finding = {
  anchor : Location.t;
  name : string;
  user : string option;
      (** For a dead declaration, one dead declaration that uses it. *)
}

val solve : t list -> finding list * finding list
(** [solve facts] is the dead declarations and the unused exports of the
    universe [facts]. Roots are every unit's module level and every root
    declaration; a declaration is dead when no root reaches it. An unused
    export is a live exported declaration every user of which lies in its
    own unit. Only candidates are reported, once per declaration: at the
    interface item when it is one, else at the definition. *)
