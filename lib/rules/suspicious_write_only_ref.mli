(*---------------------------------------------------------------------------
   Copyright (c) 2026 Invariant Systems. All rights reserved.
   SPDX-License-Identifier: ISC
  ---------------------------------------------------------------------------*)

(** Local references assigned but never read.

    Reports the variable of a local [let r = ref c in body] whose initial value
    [c] is a constant and whose every occurrence in [body] is a write
    ([r := v], [incr r], [decr r]); a [!r] in the right-hand side of an
    assignment to [r] counts as part of that write. Non-constant initial values
    (the [ref (Some x)] GC-root idiom), toplevel refs, and refs read anywhere
    stay clean. No automatic fix. *)

val rule : Litany.Rule.t
(** [rule] is [suspicious-write-only-ref]. *)
