(*---------------------------------------------------------------------------
   Copyright (c) 2026 Invariant Systems. All rights reserved.
   SPDX-License-Identifier: ISC
  ---------------------------------------------------------------------------*)

(** Adapters: how build systems reach the core.

    An adapter produces one value — a {!Roster.t} — and nothing of it crosses
    into the core: a finding's validity never depends on who produced the
    artifact, because per-unit witnesses gate every join. The built-in adapters
    are {!Dune} (the zero-config default) and {!Unit_file} — the codec of the
    one interface any other build system targets. [litany unit] inside the build
    is the degenerate one-unit case: its argv is the roster, assembled by the
    driver without this module.

    Adapters are the IO shore of the input side: {!Dune} spawns the build and
    reads the build tree, while {!Unit_file} is a pure codec and the driver does
    its reading and writing. Each adapter also states the directory the compiler
    ran in ({!Roster.compile_dir}), against which every unit's recorded load
    path is anchored: dune's build context root, or a unit file's [compile-dir]
    form. Whether the run is vouched ({!Roster.vouched}) is the lane's word: a
    build {!Dune.roster} ran and that exited 0, a dune action, or the caller's
    [--built]. *)

(** {1:unit_file The unit file} *)

(** The unit-file codec: the serialization of a roster.

    Canonical s-expressions (csexp) — atoms are length-prefixed raw bytes, so
    any filename round-trips losslessly, and csexp is the ecosystem's machine
    format (the merlin protocol, a build system's own reports). A file is one
    [(litany-units 1)] version header, an optional [(compile-dir <dir>)] form,
    then one form per unit:

    {v
    (unit (source lib/foo.ml) (cmt _build/default/lib/.foo.objs/byte/foo.cmt)
          (cmti ...) (intf-source lib/foo.mli) (library foo) (kind lib))
    v}

    Only one of [cmt]/[cmti] is required in a [unit] form; unknown fields are
    errors — the schema is closed. [source] states the unit's origin, the file
    findings anchor in; without it the artifact decides ({!Unit.load}), as for a
    dune roster, which saves none. Forms of earlier releases are decode errors
    naming them: [(complete ...)] (a unit file names artifacts, and whether a
    run may rely on the build that made them is said once, by
    [litany check --units FILE --built]), [pp-source] (the artifact names the
    compiler's input) and [public] (every library is public unless the
    configuration says [(closed-world true)]). A file that supplies [library]
    and [kind] for every unit, read under [--built], is a project-capable
    roster: project rules work outside dune. A [unit] form without [kind]
    decodes without a declared kind (and encodes back without one); its
    {!Roster.Entry.kind} is the kind its artifact's dune object directory names,
    if any. With no object directory in its path it has no kind, and a file none
    of whose units has one withholds the kind-gated rules — a run that is not
    clean.

    [(compile-dir DIR)] names the directory the producer's compiler ran in,
    relative to the directory litany runs in, like every path of the file: each
    unit's recorded load path is anchored there ({!Roster.compile_dir}). Absent,
    it is [.] — the directory litany runs in, where a build that compiles in
    place ran its compiler. A dune roster saves [(compile-dir _build/default)].
*)
module Unit_file : sig
  type error = {
    offset : int;  (** Byte offset of the offending form or atom. *)
    reason : string;  (** What was expected there. *)
  }
  (** The type for decode errors — malformed csexp, a missing or unknown field,
      a version this Litany does not read. *)

  val decode : string -> (Roster.t, error) result
  (** [decode bytes] is the roster [bytes] serializes, or the first error. The
      roster is not vouched ({!Roster.vouched}): the file says nothing of the
      build, the caller's [--built] does. Stale entries surface as skips at join
      time, never as findings. *)

  val encode : Roster.t -> string
  (** [encode r] is [r] as unit-file bytes, decodable by {!decode} to an equal
      roster but for the voucher, which no file carries. The bytes are
      canonical: field order fixed, one form per line, byte-identical across
      runs for equal rosters. [litany units --save] writes it; [--dump]
      pretty-prints the human sexp form instead.

      Raises [Invalid_argument] if two entries of [r] state the same source path
      — such a roster has no serialization {!decode} accepts. *)

  val pp_error : Format.formatter -> error -> unit
  (** [pp_error ppf e] formats [e] with its byte offset for the refusal message.
  *)
end

(** {1:dune The dune adapter} *)

(** The built-in default: zero config under dune.

    One subprocess per check pass: [dune build --root . @check] (skipped by
    [--built]; [@check] materializes cmt/cmti without linking), with the linted
    root as working directory and dune's root pinned there, so a workspace
    nested under another dune project never root-walks to the outer one. The
    spawn's output is captured, not streamed: it is printed only when the build
    fails. The capture is bounded in memory — at most 8 MiB of transcript is
    retained (beyond it the printed copy is cut and says so) — and the spawn is
    deliberately unbounded in time: a legitimate build may be arbitrarily long,
    and answers to Ctrl-C. Beside a running watch server the build {e forwards}:
    a secondary dune hands the request to the lock holder instead of fighting
    it, so a check pass composes with a live [dune build --watch]; another dune
    holding the lock outside watch mode makes the build fail like any other
    failure.

    Everything else is read from the build tree dune already materialized — no
    [dune describe], no lock, no second subprocess. The artifact walk of the
    default context is the enumeration; each unit's stanza is recovered from its
    object directory's name ([.NAME.objs] a library, [.NAME.eobjs] an
    executable-family stanza, tests included — dune's own naming, not a guess),
    which gives the entry its library name and kind. No entry states a source:
    each artifact names its compiler input, and the loader pairs it with its
    origin by the rules {!Unit.load} states — dune's conventions among them
    ([x.pp.ml] made from [x.ml], [copy_files#] copies). The compile directory is
    the context root, [_build/default]: dune runs every compiler action there
    ([(chdir _build/default (run ocamlc ...))], probed with [dune rules]), so
    each unit's recorded load path — its own library directories, its
    dependencies wherever they are installed, the standard library — is relative
    to it. After a green [@check] the walk finds every stanza's units, [(test)]
    stanzas included. A wholly missing default context refuses ([No_build_tree])
    — never an empty roster; under [--built] on a dirty but existing tree a
    never-built module is {e absent} (not skipped), which is why [--built] is
    the caller's word that the build succeeded — the default (forwarded,
    near-instant beside a watch) build closes that gap itself. A stale walk
    costs witness-gated skips, never findings.

    Two dune-generated shapes are excluded from the roster wholesale: units
    whose stanza directory sits inside a dot directory ([.NAME.inline-tests]
    runner harnesses — admitting them mints duplicate-source entries), and the
    per-stanza executable alias module ([dune__exe.ml-gen], compilation unit
    [Dune__exe] for every executable-family stanza) whose name collides by
    construction and which carries nothing the project rules need. Library alias
    modules stay: library names are unique per workspace. *)
module Dune : sig
  (** The type for dune-adapter refusals: litany could not run here. Each maps
      to exit 2 with the documented remedy; nothing runs after one. A build that
      fails is not a refusal (see {!build}). *)
  type error =
    | Dune_missing
        (** No dune on PATH while a build was asked for. Remedy: [--built] over
            a build tree that was built, or [--units] for artifacts built
            elsewhere. *)
    | No_check_alias of string
        (** The named context is not merlin-enabled, so [@check] does not exist
            there. Remedy: lint the default context. *)
    | No_build_tree of string
        (** The context's build tree is missing — a never-built tree under
            [--built], or a workspace that renamed its default context. Refused
            rather than reported as an empty roster: silence would read as
            cleanliness. Remedy: build first, or drop [--built]. *)

  (** The type for what the build step did. *)
  type build =
    | Not_run  (** [build:false]: no dune was spawned; nothing vouches. *)
    | Succeeded  (** [dune build @check] exited 0. *)
    | Failed
        (** [dune build @check] exited non-zero, for any reason — a unit that
            does not compile, another dune holding the build lock. Its output
            has been printed on standard error. The roster is read from the
            build tree as the failed build left it, and is not vouched: the unit
            set is not established. *)

  val roster :
    ?progress:Progress.t ->
    ?build:bool ->
    root:string ->
    unit ->
    (Roster.t * build, error) result
  (** [roster ~root ()] is the roster of the dune workspace at [root] — with
      ownership metadata from the build tree's own layout and the context root
      as its compile directory, vouched iff the build ran and exited 0 — and
      what the build step did. [build] (defaults to [true]) runs
      [dune build @check] first; [false] reads the tree as it is, unvouched —
      the caller vouches ({!Roster.with_vouched}) when it knows the build
      succeeded ([--built], a dune action), and needs no dune on PATH. Only the
      build spawns dune; its output (stdout and stderr together) is captured and
      printed on standard error only when the build fails — a successful build,
      forwarded to a watch server or not, prints nothing. The roster read itself
      takes no lock and asks dune nothing, so it runs beside a live watch
      server.

      After a {!Failed} build the roster is the build tree as the failed build
      left it, not vouched (so project rules do not run), and empty when the
      failed build left no build tree; per-unit witnesses decide which of its
      units can be judged.

      Entries are paths relative to [root]: the caller reads them from [root]
      (the check command enters [root] before it asks).

      [progress] names each of the two stretches this function spends its time
      in — the build, the build-tree read — on the caller's meter, and keeps its
      clock moving while dune runs. Defaults to a meter that draws nothing. *)

  val read : root:string -> context:string -> (Roster.t, error) result
  (** [read ~root ~context] is the roster of the build context [context]
      (root-relative, e.g. [_build/default]) of the workspace at [root], read as
      it stands: no dune is spawned and nothing vouches for it. The in-action
      lane reads its enclosing context this way: dune ran the action after the
      rule's dependencies built. [No_build_tree] when the context is missing. *)

  val pp_error : Format.formatter -> error -> unit
  (** [pp_error ppf e] formats [e]'s refusal message with its remedy. *)

  val context_root : string -> string option
  (** [context_root artifact] is the dune build context root holding the
      artifact path [artifact] — the [_build/<ctx>] (or, in a sandboxed action,
      [_build/.sandbox/<hash>/<ctx>]) prefix of its absolute path, the innermost
      [_build] deciding — or [None] when the path lies under no [_build]. It is
      the compile directory of a dune-built artifact: dune runs the compiler at
      the context root and keeps every artifact of the context beneath it.
      [litany unit] anchors its one unit's load path there. *)
end
