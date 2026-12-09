(*---------------------------------------------------------------------------
   Copyright (c) 2026 Invariant Systems. All rights reserved.
   SPDX-License-Identifier: ISC
  ---------------------------------------------------------------------------*)

(** A collection mutated by the callback iterating over it.

    Reports [Hashtbl.iter]/[Hashtbl.fold] (functor instances included) and the
    [Dynarray] iterators whose literal [fun] callback mutates the same table
    (same variable or field path) or changes the same array's length, at the
    iterator, in one of three cells: a [Dynarray] length change (raises), a
    [Hashtbl] gaining or losing other bindings (unspecified traversal), or the
    visited binding replaced or removed (unspecified, works on 5.5;
    [Hashtbl.filter_map_inplace] is the remedy). No fix. *)

val rule : Litany.Rule.t
(** [rule] is [suspicious-iteration-mutation]. *)
