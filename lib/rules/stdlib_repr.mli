(*---------------------------------------------------------------------------
   Copyright (c) 2026 Invariant Systems. All rights reserved.
   SPDX-License-Identifier: ISC
  ---------------------------------------------------------------------------*)

(** Canonical names of [Stdlib.Repr]'s comparison declarations.

    [Stdlib.Repr] declares its own [external]s and [val]s ([repr.mli]) rather
    than re-exporting [Stdlib]'s: a use of [Repr.equal] carries a different
    declaration UID from [Stdlib.(=)], so a rule naming only the [Stdlib]
    operators never sees it. The comparison rules append these lists to their
    own. Internal to [litany_rules] — not rule-author surface. *)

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
