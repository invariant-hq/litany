(*---------------------------------------------------------------------------
   Copyright (c) 2026 Invariant Systems. All rights reserved.
   SPDX-License-Identifier: ISC
  ---------------------------------------------------------------------------*)

(** The adapter-supplied enumeration of units.

    A roster is what an adapter hands the core: the list of candidate units —
    each a source path with its artifact paths and optional project metadata
    ({!Entry}) — plus the directory the compiler ran in and whether the run is
    vouched for. It is the value the unit file serializes ([Adapter.Unit_file]),
    and the only channel through which any build system reaches the core.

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

(** The type for library visibility. *)
type visibility =
  | Public  (** Reachable by consumers outside the workspace. *)
  | Private  (** Internal to the workspace. *)
  | Unknown
      (** Metadata absent or unresolvable — an adapter that cannot answer says
          so, it never guesses. Treated as [Public] wherever root policy
          applies: exports of a library of unknown visibility are dead-code
          roots, never candidates. *)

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
    source:string ->
    ?cmt:string ->
    ?cmti:string ->
    ?preprocessed_source:string ->
    ?interface_source:string ->
    ?library:string ->
    ?visibility:visibility ->
    ?kind:kind ->
    unit ->
    t
  (** [v ~source ()] is an entry for the unit whose editable source is [source].
      All paths are adapter-supplied and are used verbatim — never resolved
      against recorded artifact paths.

      - [cmt], [cmti]: the unit's artifacts. Litany 1.0 admits implementation
        units only, so an entry without [cmt] — including one naming no artifact
        at all — loads as [Unit.Skip.Missing_artifact], the skip taxonomy's own
        word for it, never an error; the fields are optional so the unit-file
        grammar and future interface-only support need no new constructor.
      - [preprocessed_source]: the built preprocessed source ([<m>.pp.ml]) for
        units the compiler read from a built pp file — the anchor of the Derived
        witness. Defaults to none, meaning the unit is expected to join Direct.
      - [interface_source]: the unit's paired interface source ([.mli]) — the
        second editable file of a unit whose [source] is an implementation. Text
        rules ([Rule.source]) run over it too; nothing else reads it. Defaults
        to none. An interface-only unit names its [.mli] as [source], never
        here.
      - [library]: the owning library's name. [kind]: the owning stanza's kind.
        Both default to none; project rules need both on every entry. An absent
        [kind] is derived on read ({!kind}). [visibility]: the owning library's
        visibility; defaults to [Unknown]. *)

  val source : t -> string
  (** [source e] is the editable source path — the file the user edits, the one
      findings anchor in. *)

  val cmt : t -> string option
  (** [cmt e] is the path of the unit's [.cmt], if named. *)

  val cmti : t -> string option
  (** [cmti e] is the path of the unit's [.cmti], if named. Its decode is
      demand-gated: nothing reads it unless a selected rule needs interface
      annotations. *)

  val preprocessed_source : t -> string option
  (** [preprocessed_source e] is the built preprocessed source path, if the
      compiler read one. *)

  val interface_source : t -> string option
  (** [interface_source e] is the paired interface source path ([.mli]), if the
      adapter named one. Read once at load ([Unit.load]) for the text lane;
      never witness-checked — text findings anchor in the exact bytes read. *)

  val library : t -> string option
  (** [library e] is the owning library's name, if known. *)

  val visibility : t -> visibility
  (** [visibility e] is the owning library's visibility. [Unknown] is treated as
      [Public] wherever root policy applies. *)

  val kind : t -> kind option
  (** [kind e] is the owning stanza's kind, if known: the declared kind
      ({!declared_kind}) when the adapter supplied one, else the kind dune's
      object directory names in the artifact's path ({!kind_of_object_dir} of
      [cmt], else of [cmti]) — kind is a fact of every lane whose artifacts sit
      in dune object directories. [None] only when neither names one: such an
      entry is silent to kind-gated rules, and a roster of only such entries
      withholds them. *)

  val interface_only : t -> bool
  (** [interface_only e] is [true] iff [e] is an interface-only module: its
      source is an [.mli] and it names no [.cmt]. Admission decides whether its
      [.cmti] is fresh ([Unit.interface_only]). *)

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
