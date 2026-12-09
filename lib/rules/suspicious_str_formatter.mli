(*---------------------------------------------------------------------------
   Copyright (c) 2026 Invariant Systems. All rights reserved.
   SPDX-License-Identifier: ISC
  ---------------------------------------------------------------------------*)

(** References to [Format.str_formatter], the initial domain's buffer
    formatter.

    Reports each identifier resolving to [Stdlib.Format.str_formatter] or
    [Stdlib.Format.flush_str_formatter] in Library-kind units: a buffer shared
    by every caller, whose interleaved users corrupt each other and whose
    contents survive exceptions — verified, OCaml 5.5.0 arm64 non-flambda: an
    interleaved writer's flush steals the other writer's prefix, and the
    corruption surfaces in the innocent writer. [str_formatter] is the initial
    domain's while [flush_str_formatter] flushes the current domain's, so on a
    spawned domain the print-then-flush pair returns [""] — verified, OCaml
    5.5.2. [Format.asprintf] is the replacement. Identity is the declaration
    UID — aliases and [open]s fire, a shadowing local [Format] never does. Units
    without kind metadata and executables stay silent. No fix. *)

val rule : Litany.Rule.t
(** [rule] is [suspicious-str-formatter]. *)
