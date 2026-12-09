(*---------------------------------------------------------------------------
   Copyright (c) 2026 Invariant Systems. All rights reserved.
   SPDX-License-Identifier: ISC
  ---------------------------------------------------------------------------*)

(** Polymorphic comparison of another module's abstract type that ships its
    own equality.

    Reports the comparisons [suspicious-polymorphic-compare-on-opaque] matches
    ({!Polymorphic_compare.find}) whose operand type is, or holds in a [list],
    [array], [option] or tuple, a type the defining unit's cmi declares abstract
    (no manifest, not immediate) beside an [equal] returning [bool] or a
    [compare] returning [int]; a variant or record of the same module with a
    field of that type counts too. The message names the module's function.
    Nursery: types whose representation is plain data compare correctly and are
    noise the types cannot see. No fix. *)

val rule : Litany.Rule.t
(** [rule] is [suspicious-polymorphic-compare-on-abstract]. *)
