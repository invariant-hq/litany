(*---------------------------------------------------------------------------
   Copyright (c) 2026 Invariant Systems. All rights reserved.
   SPDX-License-Identifier: ISC
  ---------------------------------------------------------------------------*)

(** Uses of the stdlib's accesses that skip the bounds check.

    Reports every identifier expression resolving to an [unsafe_get],
    [unsafe_set], [unsafe_blit], [unsafe_blit_string] or [unsafe_fill] of the
    stdlib's arrays, float arrays, bytes, strings, bigarrays and immutable
    arrays, [Labels] variants included, at the identifier. House policy
    ([Restriction]: off even under [all], cherry-picked). No fix. *)

val rule : Litany.Rule.t
(** [rule] is [unsafe-unchecked-access]. *)
