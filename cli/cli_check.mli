(*---------------------------------------------------------------------------
   Copyright (c) 2026 Invariant Systems. All rights reserved.
   SPDX-License-Identifier: ISC
  ---------------------------------------------------------------------------*)

(** The [check] command: joins each candidate unit's source with its compiled
    artifact, runs the selected rules over every admitted unit, and renders the
    report — exit 0 when every selected rule judged every unit the run was asked
    about and no finding is open, 1 when not clean (an open finding, a skipped
    unit, a withheld rule, a rule that raised, a failed build), 2 when litany
    could not run. A failed [dune build @check] is not a refusal: its output
    prints on standard error, every unit that passes admission is judged, the
    rest are named as not judged, project rules do not run, and the exit is 1 at
    best. [--root DIR] enters [DIR] before reading anything, so the run is the
    same from any working directory. The workspace-root [litany] file is read
    first ([Cli_config]): its selection feeds the same resolution as
    [--select]/[--ignore] (a given flag replaces the file's corresponding
    lists), its per-path blocks become the engine's report filter, and its rule
    blocks configure rules' declared option schemas — every config mistake is a
    positioned refusal, exit 2. [--list-units] prints the admission listing
    instead of running rules. [PATH…] arguments, relative to the root, restrict
    the findings printed, counted, and fixed to those paths; every unit is
    still judged, what was not judged is reported wherever it is, and a path
    that names nothing is a refusal.

    [--fix] applies the findings' safe fixes ([--unsafe] adds the unsafe ones;
    suppressed and expected findings are never fixed; a fix whose result does
    not reparse is a fixer bug — file untouched, exit 1). Under the dune
    adapter, convergence spans builds: after a pass that applied fixes the
    driver rebuilds, re-joins, and re-lints, picking up deferred conflict
    losers, capped at 3 passes with per-pass summary lines; a post-fix build
    failure stops fixing with the applied-fix list and the exact stderr line
    [files were modified; git diff shows the applied fixes], then judges what
    the failed build left (exit 1). Under [--units] or [--built] exactly one
    pass runs, ending with the rebuild-to-converge message. At render, every
    admitted source is re-checked against its analysis-time bytes; a unit the
    user edited mid-run is demoted to a modified-during-run skip, not judged,
    rather than reported. *)

val cmd : catalog:Litany.Rule.t list -> int Cmdliner.Cmd.t
