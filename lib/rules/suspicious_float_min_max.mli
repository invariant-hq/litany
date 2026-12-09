(*---------------------------------------------------------------------------
   Copyright (c) 2026 Invariant Systems. All rights reserved.
   SPDX-License-Identifier: ISC
  ---------------------------------------------------------------------------*)

(** Polymorphic [min]/[max] passed as a function at type [float].

    Reports [Stdlib.min]/[Stdlib.max] (and [Stdlib.Repr]'s, from OCaml 5.4)
    passed as an unlabeled application argument where its instantiated type
    takes [float] ([Array.fold_left max 0. errors]): the polymorphic versions
    are unspecified on [nan], and a fold drops a [nan] unless it comes last.
    Direct calls and uses at other types stay clean. Unsafe fix to
    [Float.max]/[Float.min]. *)

val rule : Litany.Rule.t
(** [rule] is [suspicious-float-min-max]. *)
