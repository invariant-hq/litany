(*---------------------------------------------------------------------------
   Copyright (c) 2026 Invariant Systems. All rights reserved.
   SPDX-License-Identifier: ISC
  ---------------------------------------------------------------------------*)

(** Whole-channel reads sized by [in_channel_length].

    Reports [really_input_string ic (in_channel_length ic)] and its let-bound
    spelling: the length is meaningful only for an unchanging regular file, so
    the read fails on pipes and special files where [In_channel.input_all] reads
    to end of file. The fix is always Unsafe — the two differ exactly where the
    old form failed. *)

val rule : Litany.Rule.t
(** [rule] is [manual-input-all]. *)
