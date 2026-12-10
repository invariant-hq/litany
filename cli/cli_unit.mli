(*---------------------------------------------------------------------------
   Copyright (c) 2026 Invariant Systems. All rights reserved.
   SPDX-License-Identifier: ISC
  ---------------------------------------------------------------------------*)

(** The [unit] command: the one-unit in-build gate.
    [litany unit NAME --cmt PATH --source PATH] lints exactly one unit — its
    argv is the roster: no subprocess, no lock, no workspace query — printing
    the report page on standard output, exit 1 when not clean (dune parses
    embedded locations from failing actions only). The default rule set runs
    and the workspace [litany] file is deliberately not read: the invocation is
    a build rule and must mean the same thing on every checkout. A unit that
    cannot be admitted is reported as not judged at its source, naming the
    skip, and exits 1 — a one-unit gate that silently skipped would read as
    clean.

    Under dune the whole-workspace in-build lane is one user-written
    [litany check] rule ([doc/manual/build-integration.md]); this command is the
    per-module gate for build systems that wire one rule per unit. *)

val cmd : catalog:Litany.Rule.t list -> int Cmdliner.Cmd.t
