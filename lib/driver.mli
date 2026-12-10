(*---------------------------------------------------------------------------
   Copyright (c) 2026 Invariant Systems. All rights reserved.
   SPDX-License-Identifier: ISC
  ---------------------------------------------------------------------------*)

(** The check driver: the engine pass, the [--fix] convergence loop, the
    admission listing, the report surfaces, and their supporting lanes (the
    result-cache wiring and the process workers).

    This is driver machinery, not SDK vocabulary — reachable as [Driver], never
    re-exported by [open Litany]: [bin/] is thin composition — cmdliner terms,
    flag validation, adapter selection — while the run itself lives here with
    the library. Behavior is governed by [doc/dev/design.md] (Fixes); the exit
    codes are the stable contract of {!section:exit}. *)

(** {1:exit Exit contract and refusals}

    Three statuses. 0: the run is vouched, every selected rule judged every unit
    the run was asked about, and no finding is open. 1: not clean — an open
    finding, something was not judged (a skipped unit, a withheld rule, a rule
    that raised on a unit, a failed build), or nothing vouches for the build. 2:
    litany could not run — bad arguments, a configuration that does not parse,
    an adapter refusal, an internal error outside a rule. One stated exception:
    a corrections-lane run that wrote a correction exits 0 ({!type:fix}). The
    codes live here because they are the driver's results
    ({!Engine.Report.exit_code} already owns 0/1); the cmdliner-facing mapping
    (eval-code folding, the documented exits table) stays in [bin/]. *)

val exit_ok : int
(** Exit 0: clean — vouched, everything asked was judged, and no finding is
    open. *)

val exit_unclean : int
(** Exit 1: not clean — an open finding, or something was not judged. *)

val exit_refusal : int
(** Exit 2: Litany could not run — adapter refusal, unusable invocation, or an
    internal error outside a rule. *)

val refuse : ('a, Format.formatter, unit, int) format4 -> 'a
(** [refuse fmt ...] prints [litany: <message>] on standard error and is
    {!exit_refusal}. Nothing runs after a refusal is printed; the caller returns
    the code. *)

(** The type for how a run ended: it completed, or it refused mid-flight (the
    adapter could not re-read the roster after a fix pass). *)
type stop = Completed | Refused

val exit_of : stop -> bug:bool -> Engine.Report.t -> int
(** [exit_of stop ~bug rep] is the run's exit code. A [Refused] stop is
    {!exit_refusal}: litany could not run to the end. A [Completed] stop with
    [bug] (a fixer constructed an invalid fix anywhere in the run) is
    {!exit_unclean} — a rule that constructs invalid fixes must not hide behind
    a later clean pass; otherwise the code is the report's own
    ([Engine.Report.exit_code]). Every return of {!run_check} but the
    corrections lane's stated exception passes through this function. *)

val under_build : string -> bool
(** [under_build path] is [true] iff [path] has a [_build] component — the path
    test behind the driver's build-scoped fix refusal ([--fix] never writes into
    a build tree), which stays at its call site. *)

(** {1:cache Result-cache wiring} *)

(** The result-cache wiring: key derivation over {!Cache.Key}'s components, the
    {!Engine.Unit_cache} adapter, run statistics, and the end-of-run sweep.

    The cache is advisory and driver-owned. This module computes the digests the
    cache domain refuses to compute itself — cmt, cmti, config, and binary — and
    decides which entries are keyable at all: an entry without a cmt, or with an
    artifact that cannot be read, is never cached and simply recomputes. The
    components are populated as:

    - [cmt_digest], [cmti_digest]: BLAKE128 of the artifacts — the cmti is a
      real semantic input: interface-demanding rules ([missing-printer],
      [suspicious-unused-module-binding]) and the project rules' fact collection
      read it;
    - [source], [interface_source]: what the entry states of the unit's files;
    - [compile_dir]: the roster's compile directory, against which the unit's
      recorded paths are anchored;
    - the entry's roster metadata (library, kind: project facts bake the root
      policy in and kind-gated rules read the same fields);
    - [config_fingerprint]: the raw bytes of the workspace [litany] file (or
      empty); [vouched]: admission consults it, so it keys;
    - [selected_rules]: the configured selection's rule names;
    - [binary_digest]: BLAKE128 of the running executable.

    The files the artifact pairs with are not components: the artifact names
    them, and knowing them takes the decode a hit must not perform. A stored row
    carries the artifact's [cmt_sourcefile] and [cmt_source_digest] and the path
    and BLAKE128 of the origin and interface source it paired with; a load
    replays it only when {!Unit.rejoin} pairs and admits the same files with the
    same bytes now. The interfaces a unit read are the last input: a stored
    payload records them ({!Engine.Unit_cache.reads}), and a load replays it
    only when {!Naming.Interfaces.recheck} finds every one unchanged along the
    unit's load path. Otherwise it is a miss and the recompute re-stores it. *)
module Result_cache : sig
  type t
  (** The type for one run's cache context: the workspace handle plus the
      run-constant key components and the hit/miss/store counters. Shared with
      forked workers, whose copies are merged back with {!absorb_counts}. *)

  type check = {
    sourcefile : string;  (** The artifact's [cmt_sourcefile]. *)
    recorded : string;  (** The artifact's [cmt_source_digest]. *)
    origin : string * string;
        (** The origin's path and the BLAKE128 of its bytes. *)
    interface : (string * string) option;
        (** The interface source's path and the BLAKE128 of its bytes. *)
  }
  (** The type for what a stored row was computed from beyond its key. *)

  val check_of_unit : Unit.t -> check
  (** [check_of_unit u] is the [check] of a row computed from [u]. *)

  val setup :
    cache_dir:string option ->
    no_cache:bool ->
    root:string ->
    rules:Rule.t list ->
    t option
  (** [setup ~cache_dir ~no_cache ~root ~rules] is the run's cache context, or
      [None] when the run is uncached: [no_cache] was passed, no cache location
      resolves ({!Cache.resolve_root} over [cache_dir], [LITANY_CACHE_DIR], the
      XDG fallbacks), or the running binary cannot be digested. Reads the
      [litany] file under [root] for the config fingerprint — byte-identical to
      what the config loader ([Cli_config] in [bin/]) parses. *)

  val unit_cache :
    t ->
    interfaces:Naming.Interfaces.t ->
    compile_dir:string ->
    vouched:bool ->
    snapshots:(string, Source.t) Hashtbl.t ->
    baselines:(string, string) Hashtbl.t ->
    checks:(Roster.Entry.t, check) Hashtbl.t ->
    Engine.Unit_cache.t
  (** [unit_cache t ~interfaces ~compile_dir ~vouched ~snapshots ~baselines
       ~checks] is the engine adapter for one pass over a roster compiled in
      [compile_dir]; [interfaces] is the pass's interface store, through which
      stored rows' reads are re-checked. On a hit the driver's [load] never
      runs, so the adapter fills the driver's per-unit tables itself from the
      bytes the rejoin read: the render/revalidation snapshot, the fix-baseline
      digest (BLAKE128, the loader's) and the
      row's [check]. [store] keeps the [check] the driver's [load] recorded for
      the entry ({!check_of_unit}). Key derivation is memoized per pass. Stored
      bytes that do not decode, or whose recorded reads or pairing no longer
      hold, count as a miss, never a hit — they cannot replay, and the recompute
      re-stores the entry. *)

  val absorb_counts :
    t -> hits:int -> misses:int -> stores:int -> Cache.Key.t list -> unit
  (** [absorb_counts t ~hits ~misses ~stores keys] folds a worker's counters and
      hit keys into [t] — the parent's side of the shard wire. *)

  val counts : t -> int * int * int
  (** [counts t] is [(hits, misses, stores)] so far — a worker's side of the
      wire. *)

  val hit_keys : t -> Cache.Key.t list
  (** [hit_keys t] is the keys this run's loads hit — the worker's side of the
      wire; the parent's sweep stamps them. *)

  val finish : t -> stats:bool -> unit
  (** [finish t ~stats] runs the end-of-run sweep — stamping this run's hits,
      evicting entries unread past [Cache.max_age], collecting orphaned
      workspaces — and, when [stats], prints one summary line on standard error
      ([litany: cache: H hits, M misses, S stored, E evicted]). Standard output
      never varies with cache state; the stats line is diagnostic and opt-in. *)
end

(** {1:parallel Process workers} *)

(** The check driver's process workers: shard the roster over [N] forked
    children, wire per-unit payloads back, and replay them through one parent
    assembly pass.

    Mechanism (chosen by benchmark — [doc/dev/design.md] (Result_cache and
    parallelism)): worker processes, never domains — the compiler's parser front
    end ([Lexer]/[Docstrings]) is module-global state and crashes
    deterministically under concurrent parse, which the emit contract's
    corroboration demands on nearly every unit. Fork + pipe: a child is the same
    binary image, so the Marshal wire cannot decode across layouts; results
    cross once per shard.

    Sharding is size-weighted (each entry goes to the least-loaded shard by
    accumulated cmt bytes — a benchmarked refinement over round-robin, whose
    slowest shard was the wall) and order-preserving within a shard. The
    assignment is unobservable: the parent replays per-entry payloads through
    the engine's single assembly pass over the full roster, so the page is
    byte-identical across every [-j] value — the same property, discharged by
    the same code path, as the cache's warm-vs-cold identity.

    A crashed or garbled child loses exactly its shard: the parent reports it on
    standard error, its entries become skips the page names as not judged, every
    other shard's results land, and the exit law is the report's own. *)
module Parallel : sig
  val default_jobs : unit -> int
  (** [default_jobs ()] is the default worker count:
      [Domain.recommended_domain_count ()] — the runtime's estimate of usable
      cores. *)

  val check :
    progress:Progress.t ->
    jobs:int ->
    cache:Result_cache.t option ->
    rules:Rule.t list ->
    catalog:Rule.t list ->
    keep:(path:string -> rule:string -> bool) option ->
    roster:Roster.t ->
    (Engine.Report.t * (string, Source.t) Hashtbl.t) option
  (** [check ~progress ~jobs ~cache ~rules ~catalog ~keep ~roster] runs the
      sharded lane and is the report plus the path→source snapshot table (render
      excerpts and end-of-run revalidation), or [None] when the lane does not
      apply ([jobs < 2] after clamping to the entry count) — the caller then
      runs the serial lane. Children load and store through [cache] exactly as a
      serial run would; their counters and hit keys are folded back into [cache]
      for the parent's sweep and stats. Each child reports its finished units to
      [progress] over one shared non-blocking pipe, which the parent drains
      while it waits on each shard's result. *)
end

(** {1:run The run} *)

val findings_fingerprint : (string * Finding.t) list -> string
(** [findings_fingerprint findings] is a stable digest of the finding multiset —
    (rule name, anchor path, byte span, message) per finding, order-independent,
    duplicates counted. The [--fix] convergence loop fingerprints each pass's
    kept findings and stops honestly when a pass reproduces an earlier pass's
    fingerprint: two passes with equal fingerprints present the same lint state
    to the fix planner, so applying again could only reproduce the repeat — a
    repeat of the immediately preceding pass means the applied fixes resolved
    nothing, a repeat of an earlier one means antagonistic fixes are undoing
    each other. *)

val listing :
  Roster.t ->
  build_failed:bool ->
  rules:Rule.t list ->
  keep:(path:string -> rule:string -> bool) option ->
  int
(** [listing roster ~build_failed ~rules ~keep] is the [--list-units] surface
    and its exit code: load every entry, print units and skips in (source,
    artifact) order, then the counted summary and the roster's line. The roster
    line reads [complete] only when the roster is project-capable and no entry
    was skipped; a project-capable roster with skips reads [incomplete], naming
    the count. The code is {!exit_unclean} when the build failed or an entry the
    run would be asked about ({!Engine.asked} over [rules] and [keep]) was
    skipped — the run would not judge it — and {!exit_ok} otherwise. *)

(** The report formats. [Text] is the report page on stdout — the page humans
    read and the page dune's diagnostic parser accepts from a failing action
    ({!Render.text}: one page, not a human one and a machine one); the two
    machine formats render the report page only — the fix narration and the
    admission listing speak the text surface, so the composition root refuses
    them under [--fix] and [--list-units] up front. *)
type format = Text | Json | Github

val color : unit -> bool
(** [color ()] is whether a report page printed now may carry ANSI styling:
    standard output is a terminal, [NO_COLOR] is unset, and [TERM] is not
    [dumb]. Into a pipe — or into dune, which captures an action's output to a
    file — the page is plain bytes, so styling never reaches a parser. *)

type fix = { unsafe : bool; corrections : string option }
(** The type for the fix posture: [Some { unsafe; corrections }] applies fixes
    after each pass, [unsafe] extending application to behavior-changing fixes.
    An unsafe-without-fix run is unrepresentable.

    [corrections] selects the fix sink. [None] writes the sources directly — the
    terminal lanes only: inside dune litany never writes a source, and the
    composition root refuses [--fix] at every in-dune vantage but the
    corrections one. [Some dir] is that lane, the sandboxed dune action (dune
    lang 3.23 sandboxes every user rule): no source is written — each file's
    fixes run the same in-memory pipeline ({!Apply.correct} under the admission
    digest baseline, freshly re-checked against the real source bytes) and the
    fixed bytes land at [dir/<source path>.corrected], [dir] being the sandbox
    mirror of the build context root, so dune pairs each corrected file with the
    source it corrects at action teardown, shows the diff, fails the build, and
    registers promotion — [dune promote] is the writer, and the next build
    re-lints. The run is one pass and the exit contract shifts: at least one
    correction written → exit 0 whatever the report says (dune processes
    corrections only from actions that exit 0, and the diffs already fail the
    build); none written → the normal law. The proposal note always names
    [(corrections produce)]: litany cannot see the invoking stanza, and without
    that field dune discards the corrected files silently. *)

val run_check :
  progress:Progress.t ->
  rebuild:
    (unit -> (Roster.t * Adapter.Dune.build, Adapter.Dune.error) result) option ->
  format:format ->
  jobs:int option ->
  cache:Result_cache.t option ->
  Roster.t ->
  build_failed:bool ->
  rules:Rule.t list ->
  catalog:Rule.t list ->
  keep:(path:string -> rule:string -> bool) option ->
  paths:string list ->
  fix:fix option ->
  explain_withheld:bool ->
  int
(** [run_check ~progress ~rebuild ~format ~jobs ~cache roster ~build_failed
     ~rules ~catalog ~keep ~paths ~fix ~explain_withheld] is the run, and its
    exit code under {!exit_of}. The run-spanning invariant: each pass is a
    complete run over a current roster, and a re-run continues converging —
    nothing carries between invocations but the tree itself.

    [build_failed] says the build that produced [roster] failed
    ({!Adapter.Dune.Failed}): the run judges every unit that passes admission,
    marks its report ({!Engine.Report.with_build_failure}) so the page says the
    build failed and the exit is {!exit_unclean} at best, and does not rebuild —
    a [--fix] run then applies one pass, like a lane without a build.

    [paths], when not empty, restricts the findings printed, counted, and fixed
    to those whose file is one of [paths] or under one of them
    ({!Engine.Report.restrict}); [""] is the whole tree. Every unit is judged as
    without them, and what was not judged is never restricted.

    [progress] is the run's meter ({!Litany.Progress}): the driver counts each
    pass over the roster into it — a [--fix] pass is labelled by its number, a
    rebuild between passes shows as a phase — and clears the line before
    anything is printed. A meter that does not draw makes every call a no-op, so
    the run is byte-identical with and without one.

    [jobs] is the requested worker count ([None] defaults to the machine's core
    estimate); the decision — defaulting and the [--fix] serial clamp — lives
    here, beside the invariant it guards, so a thin bin composing this driver
    can never send a fix run down the sharded lane (an explicit [jobs > 1] under
    [fix] is noted on standard error and ignored).

    [rebuild] is the build capability: how litany re-runs this roster's build,
    when it can (the shell dune adapter lane). A lane converges iff it knows its
    build — [None] (the unit-file, [--built], and in-action lanes) runs exactly
    one pass and says so; the illegal converge-without-build combination is
    unrepresentable.

    Without [fix]: one engine pass (sharded when the worker count exceeds 1),
    end-of-run revalidation (each admitted source re-read at render; a unit
    whose bytes changed since analysis is demoted to a modified-during-run skip,
    not judged), then the report page in [format] — plus the withheld
    explanation when [explain_withheld]. With [fix]: apply the findings' fixes
    after each pass; with [rebuild] convergence spans builds — rebuild, re-join,
    re-lint, deferred conflict losers picked up on later passes, capped at 3
    passes. Convergence must observe progress: a pass whose finding multiset
    reproduces an earlier pass's ({!findings_fingerprint}) stops the loop with
    the repeat named — no-progress or oscillating fixes — and never advises a
    re-run that cannot converge. A post-fix build that fails stops applying
    fixes: the applied-fix list and the exact stderr line scripts grep for
    ([files were modified; git diff shows the applied fixes]) print, then one
    last pass judges the roster the failed build left, without fixing, and its
    page and exit stand. A roster of which nothing was judged is not clean like
    any other: the page names every cause. An empty roster is the honest empty
    report, exit 0 unless its build failed. *)
