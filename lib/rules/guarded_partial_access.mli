(*---------------------------------------------------------------------------
   Copyright (c) 2026 Invariant Systems. All rights reserved.
   SPDX-License-Identifier: ISC
  ---------------------------------------------------------------------------*)

(** A partial accessor guarded by a test of the same value.

    Reports [Option.is_some s]/[s <> None] guarding [Option.get s], [s <> []]
    guarding [List.hd s], [List.mem_assoc k l] guarding [List.assoc k l], and
    [Hashtbl.mem t k] guarding [Hashtbl.find t k] (functor instances included),
    in an [if] condition, a [when] guard, or the left operand of [&&], when the
    subject is an identifier or an immutable field path. Anchored at the test.
    No fix. *)

val rule : Litany.Rule.t
(** [rule] is [guarded-partial-access]. *)
