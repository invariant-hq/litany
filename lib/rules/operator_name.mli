(*---------------------------------------------------------------------------
   Copyright (c) 2026 Invariant Systems. All rights reserved.
   SPDX-License-Identifier: ISC
  ---------------------------------------------------------------------------*)

(** Value names that are operators or keywords.

    Shared by [eta-reducible-forwarding], [manual-eta-lambda] and
    [manual-option-map], which replace a function by the name of its callee. An
    operator's name is an expression only in parentheses, and what the author
    wrote may not be its name: the [-] of [-x] is [( ~- )]. *)

val is_operator : string -> bool
(** [is_operator name] is [true] iff the value name [name], without its module
    path, is an operator: a symbolic one ([+], [*], [.%()]), a binding operator
    ([let*], [and+]), or one of the keywords [mod], [land], [lor], [lxor],
    [lsl], [lsr], [asr] and [or]. *)

val written : Longident.t -> string
(** [written lid] is [lid], a value's, as an expression: an operator in
    parentheses ([List.( @ )]), and a name that is also a keyword with the
    prefix that makes it one ([\#method]). [lid] holds no functor application.
*)
