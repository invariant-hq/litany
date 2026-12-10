(*---------------------------------------------------------------------------
   Copyright (c) 2026 Invariant Systems. All rights reserved.
   SPDX-License-Identifier: ISC
  ---------------------------------------------------------------------------*)

(** Items nested deeper than the configured limit.

    Measures, for each item ({!Item_size.measured}), the greatest depth of any
    of its expressions. Depth grows by one in each branch of an [if] (an
    [else if] stays at its parent's depth), in the guard and right-hand side of
    each case of a [match], [function] or [try] with two or more cases, and in
    the body of a loop; nothing else adds depth — function literals, the item's
    own parameters among them, [let], sequences, applications — and ghost nodes
    add nothing. An item over [(limit <n>)] is reported at its name, with the
    first line of each construct on its deepest path. Inert until configured; no
    fix. *)

val rule : Litany.Rule.t
(** [rule] is [deep-nesting]. *)
