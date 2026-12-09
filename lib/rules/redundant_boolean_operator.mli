(*---------------------------------------------------------------------------
   Copyright (c) 2026 Invariant Systems. All rights reserved.
   SPDX-License-Identifier: ISC
  ---------------------------------------------------------------------------*)

(** Boolean operators with a neutral constant operand.

    Reports applications of [Stdlib.(&&)] or [Stdlib.(||)] to exactly two
    unlabeled arguments where exactly one operand is the operator's neutral
    literal ([true] for [&&], [false] for [||]), on either side: dropping the
    operator preserves the value and what runs. The absorbing literal, which
    makes the operation constant, is suspicious-literal-condition's finding.
    Shadowed operators and two-constant operations stay clean. No automatic fix
    in this release — the promise flips to [Sometimes] when the simplification
    fix lands. *)

val rule : Litany.Rule.t
(** [rule] is [redundant-boolean-operator]. *)
