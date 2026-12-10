(*---------------------------------------------------------------------------
   Copyright (c) 2026 Invariant Systems. All rights reserved.
   SPDX-License-Identifier: ISC
  ---------------------------------------------------------------------------*)

(** The adapter-supplied enumeration of units.

    A roster is what an adapter hands the core: the list of candidate units —
    each its artifact paths, optionally its source, and optional project
    metadata ({!Entry}) — plus the directory the compiler ran in and whether the
    run is vouched for. It is the value the unit file serializes
    ([Adapter.Unit_file]), and the only channel through which any build system
    reaches the core.

    A roster is an enumeration, never a proof: per-unit freshness witnesses gate
    every join ([Unit.load]), so a stale or wrong roster costs only skips, never
    findings. Trust enters exactly once, as the {!vouched} bit: the build that
    made the artifacts is known to have succeeded — litany ran it and it exited
    0, dune ran litany as an action after its dependencies built, or the caller
    said so ([--built]). What no local check can prove rests on it: that a
    preprocessed input was made from the current source, and that the entries
    are the whole unit universe project rules quantify over. A vouched roster
    that carries {!Entry.library} and {!Entry.kind} for every entry is
    {!project_capable}.

    This module is inert data with no compiler-libs and no IO; adapters
    construct rosters, the driver and engine consume them. *)

(** {1:entries Entries} *)

(** The type for stanza kinds — which kind of build product owns the unit.
    [Test] has a producer: the dune walk lane ([Adapter]) mints [Test] rows from
    test-stanza ownership, so trees with tests keep project capability; the
    kind-gated rules fold it into "not [Library]", which is exactly the gate
    they mean. *)
type kind = Library | Executable | Test

val kind_of_object_dir : string -> kind option
(** [kind_of_object_dir path] is the stanza kind dune's object directory names
    in [path]: [Some Library] when a segment is [.NAME.objs], [Some Executable]
    when it is [.NAME.eobjs] (dune's directory for the whole executable family —
    [executable], [test] and their plurals; kind-gated rules fold [Executable]
    and [Test] together), [None] when no segment is an object directory. The
    innermost such segment wins. *)

val kind_to_string : kind -> string
(** [kind_to_string k] is ["lib"], ["exe"], or ["test"] — the unit-file codec's
    [kind] field vocabulary ([Adapter.Unit_file]). *)

val kind_of_string : string -> kind option
(** [kind_of_string s] is the codec's inverse: [Some k] iff [s] is
    {!kind_to_string}[ k] for some [k]. *)

(** One candidate unit: paths plus optional project metadata. *)
module Entry : sig
  type t
  (** The type for roster entries. *)

  val v :
    ?source:string ->
    ?cmt:string ->
    ?cmti:string ->
    ?interface_source:string ->
    ?library:string ->
    ?kind:kind ->
    unit ->
    t
  (** [v ()] is an entry for one unit. All paths are adapter-supplied and are
      used verbatim.

      - [cmt], [cmti]: the unit's artifacts. An entry without [cmt] is an
        interface-only module when it names a [cmti] (and, if it states a
        source, that source is an [.mli]); otherwise it loads as
        [Unit.Skip.Missing_artifact].
      - [source]: the unit's origin, the file the user edits, when the adapter
        states it (a unit file does). Defaults to none: the artifact decides —
        the compiler's input is [compile_dir / cmt_sourcefile], and its origin
        is found from that ([Unit.load]).
      - [interface_source]: the unit's interface source ([.mli]) when the
        adapter states it. Defaults to none: the [.mli] beside the origin, when
        the entry names a [cmti].
      - [library]: the owning library's name. [kind]: the owning stanza's kind.
        Both default to none; project rules need both on every entry. An absent
        [kind] is derived on read ({!kind}). *)

  val source : t -> string option
  (** [source e] is the origin the adapter stated, if any. *)

  val name : t -> string
  (** [name e] names [e] before it is loaded: its stated source, else its [cmt],
      else its [cmti]. *)

  val cmt : t -> string option
  (** [cmt e] is the path of the unit's [.cmt], if named. *)

  val cmti : t -> string option
  (** [cmti e] is the path of the unit's [.cmti], if named. Its decode is
      demand-gated: nothing reads it unless a selected rule needs interface
      annotations. *)

  val interface_source : t -> string option
  (** [interface_source e] is the interface source path ([.mli]) the adapter
      stated, if any. *)

  val library : t -> string option
  (** [library e] is the owning library's name, if known. *)

  val kind : t -> kind option
  (** [kind e] is the owning stanza's kind, if known: the declared kind
      ({!declared_kind}) when the adapter supplied one, else the kind dune's
      object directory names in the artifact's path ({!kind_of_object_dir} of
      [cmt], else of [cmti]) — kind is a fact of every lane whose artifacts sit
      in dune object directories. [None] only when neither names one: such an
      entry is silent to kind-gated rules, and a roster of only such entries
      withholds them. *)

  val interface_only : t -> bool
  (** [interface_only e] is [true] iff [e] is an interface-only module: it names
      no [.cmt] but a [.cmti] (and a stated source, if any, is an [.mli]).
      Admission decides whether its [.cmti] is fresh ([Unit.interface_only]). *)

  val declared_kind : t -> kind option
  (** [declared_kind e] is the kind the adapter supplied, without derivation —
      what a unit file records. *)

  val pp : Format.formatter -> t -> unit
  (** [pp ppf e] formats [e] for debugging. The output is not stable. *)
end

(** {1:rosters Rosters} *)

type t
(** The type for rosters. *)

val v :
  ?vouched:bool -> ?scope:string -> compile_dir:string -> Entry.t list -> t
(** [v ~compile_dir entries] is a roster enumerating [entries], in the adapter's
    order — consumers must not depend on that order; the engine's output order
    is its own law.

    - [vouched] says the build that made the entries' artifacts is known to have
      succeeded. Defaults to [false]; only the lane may say [true] — a build
      litany ran that exited 0, a dune action whose dependencies built the
      artifacts, or the caller's [--built].
    - [compile_dir] is the directory the compiler ran in when it built the
      entries' artifacts, as a path usable from litany's working directory (the
      entries' paths are). A unit's recorded load path is relative to it
      ([Unit.load]); the artifact does not record it — its [cmt_builddir] is
      fictitious under dune — so the lane states it: the build context root
      ([_build/default]) for the dune adapter, the unit file's
      [(compile-dir ...)] form.
    - [scope], when given, is the subtree the entries are limited to: the roster
      is not the whole workspace, and whole-workspace rules do not run over it
      ({!project_capable}). A dune rule in a subdirectory's [dune] file reads
      such a roster. Defaults to the whole workspace. *)

val entries : t -> Entry.t list
(** [entries r] is [r]'s entries, in the order given to {!v}. *)

val vouched : t -> bool
(** [vouched r] is [true] iff the run vouches for the build that made [r]'s
    artifacts. *)

val with_vouched : bool -> t -> t
(** [with_vouched b r] is [r] with {!vouched} set to [b] — the lane's word,
    given after the roster is read (a unit file says nothing of it). *)

val compile_dir : t -> string
(** [compile_dir r] is the directory the compiler ran in, as supplied to {!v}.
*)

val scope : t -> string option
(** [scope r] is the subtree [r] is limited to, if it is not the whole workspace
    ({!v}). *)

val project_capable : t -> bool
(** [project_capable r] is [true] iff [vouched r], [r] is the whole workspace
    ([scope r = None]), and every entry carries [library] and [kind]. Project
    rules run only on project-capable rosters; below that the summary reads
    [roster: none (project rules unavailable)]. *)

val pp : Format.formatter -> t -> unit
(** [pp ppf r] formats a summary of [r] — entry count, the voucher, metadata
    coverage — for debugging. The output is not stable. *)
