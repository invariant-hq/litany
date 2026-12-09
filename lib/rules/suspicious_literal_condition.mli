(*---------------------------------------------------------------------------
   Copyright (c) 2026 Invariant Systems. All rights reserved.
   SPDX-License-Identifier: ISC
  ---------------------------------------------------------------------------*)

(** [if] over a literal boolean condition, and [&&]/[||] made constant by a
    literal operand.

    Reports every [if] whose condition is the literal [true] or [false] (by
    predefined-constructor identity): one branch is dead and the conditional is
    a debugging leftover or an unfinished edit. Reports also every application
    of [Stdlib.(&&)] with a literal [false] operand and of [Stdlib.(||)] with a
    literal [true] operand, on either side, wherever it sits: the operation is a
    constant written to look like a test. The neutral literal ([x && true]) is
    redundant-boolean-operator's.

    Named flags ([let debug = true … if debug]), runtime conditions,
    [while true] (structurally not an [if]), two-literal operations without an
    absorbing operand, shadowed operators, and boolean matches deliberately do
    not fire. No automatic fix in this release — the promise flips to
    [Sometimes] when the collapse-to-live-branch rewrite lands. *)

val rule : Litany.Rule.t
(** [rule] is [suspicious-literal-condition]. *)
