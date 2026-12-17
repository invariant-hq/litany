(*---------------------------------------------------------------------------
   Copyright (c) 2026 Invariant Systems. All rights reserved.
   SPDX-License-Identifier: ISC
  ---------------------------------------------------------------------------*)

(** Value names that are operators.

    Shared by [eta-reducible-forwarding], [manual-eta-lambda] and
    [manual-option-map], which replace a function by the name of its callee. An
    operator's name is an expression only in parentheses, and what the author
    wrote may not be its name: the [-] of [-x] is [( ~- )]. *)

val is_operator : string -> bool
(** [is_operator name] is [true] iff the value name [name], without its module
    path, is an operator: a symbolic one ([+], [*], [.%()]), a binding operator
    ([let*], [and+]), or one of the keywords [mod], [land], [lor], [lxor],
    [lsl], [lsr], [asr] and [or]. *)
