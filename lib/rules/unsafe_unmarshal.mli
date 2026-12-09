(*---------------------------------------------------------------------------
   Copyright (c) 2026 Invariant Systems. All rights reserved.
   SPDX-License-Identifier: ISC
  ---------------------------------------------------------------------------*)

(** Uses of the untyped unmarshaling functions.

    Reports every identifier expression resolving to
    [Stdlib.Marshal.from_channel], [from_string], [from_bytes], or
    [Stdlib.input_value], at the identifier. House policy ([Restriction]: off
    even under [all], cherry-picked). No fix. *)

val rule : Litany.Rule.t
(** [rule] is [unsafe-unmarshal]. *)
