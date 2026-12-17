(*---------------------------------------------------------------------------
   Copyright (c) 2026 Invariant Systems. All rights reserved.
   SPDX-License-Identifier: ISC
  ---------------------------------------------------------------------------*)

(** The [explain] command: one rule's full documentation — header (name,
    summary), policy line (group, stability, since, fix promise, default state),
    then the rule's Markdown doc verbatim, all from [Litany.Rule] metadata. A
    tombstone alias resolves with the selection surface's rename note on
    standard error. Every other name the report page prints in brackets
    ([Litany.Render.names]: not-judged and its causes, withheld, unused-allow)
    prints what it means and what to do. An unknown name is a refusal with a
    did-you-mean over all of them. *)

val cmd : catalog:Litany.Rule.t list -> int Cmdliner.Cmd.t
