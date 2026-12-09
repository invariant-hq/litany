(*---------------------------------------------------------------------------
   Copyright (c) 2026 Invariant Systems. All rights reserved.
   SPDX-License-Identifier: ISC
  ---------------------------------------------------------------------------*)

(** Canonical names of [Stdlib.Repr]'s comparison declarations, by compiler
    minor.

    OCaml 5.4 added [Stdlib.Repr], which declares its own [external]s and
    [val]s ([repr.mli]) rather than re-exporting [Stdlib]'s: a use of
    [Repr.equal] carries a different declaration UID from [Stdlib.(=)], so a
    rule naming only the [Stdlib] operators never sees it. The comparison rules
    append these lists to their own.

    A version seam: on 5.3 the module does not exist and every list is empty —
    naming it there would fail the rule suites' literal audit (the [Stdlib]
    unit is in hand and the name denotes nothing in it). The legs are
    [stdlib_repr_53.ml] and [stdlib_repr_54.ml], selected by a copy rule in
    [dune]. Internal to [litany_rules] — not rule-author surface. *)

val equal : string list
(** [Repr.equal], the structural equality ([Stdlib.(=)]'s twin). *)

val compare : string list
(** [Repr.compare] ([Stdlib.compare]'s twin). *)

val min : string list
(** [Repr.min] ([Stdlib.min]'s twin). *)

val max : string list
(** [Repr.max] ([Stdlib.max]'s twin). *)

val phys_equal : string list
(** [Repr.phys_equal] ([Stdlib.(==)]'s twin). *)
