(*---------------------------------------------------------------------------
   Copyright (c) 2026 Invariant Systems. All rights reserved.
   SPDX-License-Identifier: ISC
  ---------------------------------------------------------------------------*)

(** Prefix and suffix tests spelled with [String.sub].

    Reports [String.sub s 0 n = p] where [n] is [p]'s length, and the suffix
    dual, which [String.starts_with]/[String.ends_with] state without the
    duplicated length, the allocation, or the [Invalid_argument] on a short [s].
    The fix is Safe under the comparison's own length guard (the pair is
    replaced when the guard is exactly [starts_with]'s domain, the guard kept
    when it is strict) and Unsafe without one. *)

val rule : Litany.Rule.t
(** [rule] is [manual-string-prefix]. *)
