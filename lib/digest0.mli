(*---------------------------------------------------------------------------
   Copyright (c) 2026 Invariant Systems. All rights reserved.
   SPDX-License-Identifier: ISC
  ---------------------------------------------------------------------------*)

(* The source digest, the one home of the witness predicate (internal): the
   loader's admission and the applier's fix-time write baseline both call
   it — accept and write agree by construction, not by keeping two copies
   in step.

   [cmt_source_digest] is the 16-byte raw BLAKE128 digest of the bytes the
   compiler read, the algorithm of the one compiler minor litany reads.

   Exposed as a plain (non-private) module so the witness logic is unit
   testable ([test/unit] reaches it as [Digest0]); it is not part
   of the gated [Unit] surface. *)

val digest : string -> string
(** [digest bytes] is the 16-byte raw BLAKE128 digest of [bytes] — the digest
    the compiler records and the loader stores as the fix-time write baseline
    ([Unit.Witness.source_digest]). *)

val matches : recorded:string -> string -> bool
(** [matches ~recorded bytes] is [true] iff [recorded] is [digest bytes]. *)
