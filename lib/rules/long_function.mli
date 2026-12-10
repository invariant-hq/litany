(*---------------------------------------------------------------------------
   Copyright (c) 2026 Invariant Systems. All rights reserved.
   SPDX-License-Identifier: ISC
  ---------------------------------------------------------------------------*)

(** Items longer than the configured limit.

    Counts, for each item ({!Item_size.measured}), the lines from its first to
    its last that hold a character neither blank nor inside a comment, read from
    the unit's editable source ({!Litany.Source.code_lines}), and reports an
    item over [(limit <n>)] at its name. An item with no parameter, no function
    literal (ghost or not) and no non-ghost [if], [match], [try] or loop is data
    and is not measured. Inert until configured; no fix. *)

val rule : Litany.Rule.t
(** [rule] is [long-function]. *)
