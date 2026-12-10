(*---------------------------------------------------------------------------
   Copyright (c) 2026 Invariant Systems. All rights reserved.
   SPDX-License-Identifier: ISC
  ---------------------------------------------------------------------------*)

(** The [litany] command line, over any catalog: the cmdliner group and the
    process exit. All wiring lives in the [Cli_*] modules; this module only
    assembles the group over the catalog it is given and evaluates it.

    The stock binary is [Litany_cli.main Litany_rules.all]. A binary with rules
    of its own passes [Litany_rules.all @ My_rules.all] and gets every command,
    the [litany] file, and the exit contract over that catalog
    ([doc/manual/adding-rules.md]). *)

val main : ?name:string -> Litany.Rule.t list -> unit
(** [main ?name catalog] runs the command line over [catalog] and exits the
    process with the command's code. [name] is the program name in help and in
    cmdliner's errors; it defaults to ["litany"]. Litany's own diagnostics keep
    their [litany:] prefix.

    A name or tombstone alias claimed by two rules of [catalog] is a refusal
    naming both, exit 2, before any command runs. *)
