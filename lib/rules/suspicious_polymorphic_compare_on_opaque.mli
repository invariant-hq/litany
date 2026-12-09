(*---------------------------------------------------------------------------
   Copyright (c) 2026 Invariant Systems. All rights reserved.
   SPDX-License-Identifier: ISC
  ---------------------------------------------------------------------------*)

(** Polymorphic comparison at types whose representation is not canonical.

    Reports applications of [Stdlib]'s comparison primitives ([=], [<>], [<],
    [>], [<=], [>=], [compare], [min], [max]) and structural membership
    functions ([List.mem], [List.assoc], [List.assoc_opt], [List.mem_assoc])
    whose subject's type proves an opaque head: [Hashtbl.t], [Buffer.t],
    [Dynarray.t], [Seq.t], a [Set.Make] or [Map.Make] instance (cross-unit, or
    bound in the linted unit by a plain alias or functor application), or a
    [list], [array], [option], or tuple of one. Balanced-tree shape, bucket
    layout and spare capacity depend on history, so structural comparison
    answers about representation, not contents; on a [Seq.t] it raises.

    Shadowed operators, the modules' own [equal]/[compare], abbreviation heads,
    physical equality, partial applications, and comparisons with a closed
    literal ([[]], [None]) stay clean; instances behind an inline signature
    ascription are a recorded false negative. No fix: the remedy needs the
    author's choice of comparison. *)

val rule : Litany.Rule.t
(** [rule] is [suspicious-polymorphic-compare-on-opaque]. *)
