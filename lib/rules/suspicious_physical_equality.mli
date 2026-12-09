(*---------------------------------------------------------------------------
   Copyright (c) 2026 Invariant Systems. All rights reserved.
   SPDX-License-Identifier: ISC
  ---------------------------------------------------------------------------*)

(** Physical comparisons whose operands are proved immutable and boxed.

    Reports two-argument applications of [Stdlib.(==)] and [Stdlib.(!=)] (and
    [Repr.phys_equal]) when at least one operand's type is proved immutable and
    boxed: a tuple, [string], [float], [int32], [int64], or [nativeint]. On
    those, whether equal values share one allocation is implementation-dependent
    ([repr.mli]), so the comparison rarely means what structural equality would.
    Mutable values ([bytes], arrays, [floatarray]), where identity is defined,
    and functions stay clean, as does the fast path [a == b || equal a b].

    Operands of unknown immediacy (type variables, abbreviations, user-defined
    types), shadowed operators, and partial applications stay clean. Physical
    identity can be intentional, so the rule offers no fix. *)

val rule : Litany.Rule.t
(** [rule] is [suspicious-physical-equality]. *)
