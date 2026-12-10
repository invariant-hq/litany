(*---------------------------------------------------------------------------
   Copyright (c) 2026 Invariant Systems. All rights reserved.
   SPDX-License-Identifier: ISC
  ---------------------------------------------------------------------------*)

(** The [units] command: builds the workspace and enumerates its units exactly
    as [check] does, and serializes the roster. [--save FILE] writes the
    canonical unit file ([Litany.Adapter.Unit_file.encode] — csexp,
    byte-deterministic, lossless for any path bytes), the one interface any
    build system targets and [litany check --units] consumes; [--dump] (the
    default action) pretty- prints the same document as human s-expressions.
    Inside dune no dune is spawned and the build tree is read as it stands. *)

val cmd : int Cmdliner.Cmd.t
