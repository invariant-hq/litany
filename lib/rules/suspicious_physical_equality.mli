(*---------------------------------------------------------------------------
   Copyright (c) 2026 Invariant Systems. All rights reserved.
   SPDX-License-Identifier: ISC
  ---------------------------------------------------------------------------*)

(** Physical comparisons with a value the operand itself allocates.

    Reports two-argument applications of [Stdlib.(==)] and [Stdlib.(!=)] (and
    [Repr.phys_equal]) when either operand is, as written, a [fun], a
    [Stdlib.(^)] application, or a tuple, record, constructor application, or
    polymorphic variant with a non-constant component: a new block is
    physically equal to nothing else, so [==] is always false and [!=] always
    true. Immutable constant blocks (which native code shares), constant
    constructors, [[@@unboxed]] constructors, variables, array literals,
    shadowed operators, and partial applications stay clean. No fix. *)

val rule : Litany.Rule.t
(** [rule] is [suspicious-physical-equality]. *)
