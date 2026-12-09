(*---------------------------------------------------------------------------
   Copyright (c) 2026 Invariant Systems. All rights reserved.
   SPDX-License-Identifier: ISC
  ---------------------------------------------------------------------------*)

(** Uses of a ["%identity"] external declared outside the stdlib.

    Reports, once per declaration per unit at its first use, identifier
    expressions whose value description is an [external] with the ["%identity"]
    primitive and different argument and result types — [Obj.magic] under
    another name — when the declaration is not in a stdlib compilation unit
    ([Obj.magic] itself is [unsafe-obj-magic]'s). House policy ([Restriction],
    off even under [all], cherry-picked). No fix. *)

val rule : Litany.Rule.t
(** [rule] is [unsafe-identity-external]. *)
