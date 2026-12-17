(*---------------------------------------------------------------------------
   Copyright (c) 2026 Invariant Systems. All rights reserved.
   SPDX-License-Identifier: ISC
  ---------------------------------------------------------------------------*)

(** Canonical names and their resolution to declaration UIDs.

    Identity, not spelling: semantic matching in Litany compares the declaration
    [Shape.Uid.t] a use site carries against the UID a {e canonical name}
    denotes. This module owns the three pieces of that story: the name grammar
    ({!Name}), resolution of a name to the UIDs use sites actually carry
    ({!Resolver}), and the per-unit identity view matching consults ({!Scope}).

    Resolution is signature walking over [.cmi] files, each mechanism verified
    against compiled fixtures: read the defining compilation unit's [cmi_sign]
    and walk items by name — [Sig_value] yields [val_uid] ([Sig_type] yields
    [type_uid] in the type namespace); [Sig_module] descends [Mty_signature],
    hops [Mty_alias] to its target (the aliased unit's cmi when the head is a
    persistent unit, the enclosing signature for a local alias), expands
    [Mty_ident] via [Sig_modtype], and descends [Mty_functor] results for
    functor-body names. External use sites carry exactly the UID stored in the
    defining unit's cmi, with or without an [.mli], so the walk cannot disagree
    with them. The interface read for a unit is the one its compiler found: the
    first file along the unit's own recorded load path, with the CRC the unit
    imported ({!Resolver}). No [Load_path] and no compiler-libs global state is
    touched, no [Env] is rebuilt ({!Scope.resolves} reads only the summary a
    [.cmt] keeps of each typing environment), and only [.cmi] files — which
    installed dependencies always have — are read.

    Documented limits of the matching relation (verified against compiled
    fixtures): a module ascription ([module M : S = List]) mints fresh UIDs —
    [M.length] and [List.length] are distinct identities, each nameable, neither
    matching the other; all instances of a functor application share the functor
    body's interface UIDs, so a canonical name into a functor body matches every
    instance; a functor parameter typed [module type of M] receives M's
    signature with M's declaration UIDs, so uses of the parameter match
    canonical names into M for every instantiation (an explicitly written
    parameter signature mints parameter-local UIDs and stays distinct); values
    not exported through an [.mli] are unreachable by canonical name. *)

(** {1:names Canonical names} *)

(** Canonical names.

    The grammar — the leaf admits a parenthesized-operator form because symbolic
    operator names may themselves contain dots, which a plain dotted split
    cannot carry:

    {v
    name      ::= (uident ".")+ leaf
    uident    ::= an OCaml capitalized identifier
    leaf      ::= lident | "(" symbol ")"
    lident    ::= an OCaml lowercase identifier
    symbol    ::= an OCaml symbolic operator name, verbatim (may contain ".")
    v}

    Every component before the leaf is a module name and the first is a
    compilation unit as spelled at use sites ([Stdlib], not [Stdlib__List]).
    Operators must use the parenthesized-operator form — [Stdlib.(=)],
    [Base.(|.)] — with no whitespace inside the parentheses; the bare form
    [Stdlib.=] is rejected as malformed. A name has at least two components: a
    bare [lident] or [uident] is malformed. *)
module Name : sig
  type t
  (** The type for canonical names. Values are well-formed by construction. *)

  type error =
    | Malformed of { input : string; at : int; reason : string }
        (** The type for name-grammar errors: [input] does not parse at byte
            offset [at]; [reason] says what was expected. *)

  val of_string : string -> (t, error) result
  (** [of_string s] is [Ok n] if [s] parses under the grammar above and
      [Error e] otherwise. The rule test suites treat any rule mentioning a
      malformed name as a failing test; [Pat.ident] raises on the same
      condition. *)

  val to_string : t -> string
  (** [to_string n] is [n]'s canonical rendering — the parse input with the
      parenthesized-operator leaf form. [of_string (to_string n)] is [Ok n]. *)

  val modules : t -> string list
  (** [modules n] is [n]'s module components, outermost first:
      [["Stdlib"; "Option"]] for [Stdlib.Option.map]. *)

  val leaf : t -> string
  (** [leaf n] is [n]'s last component, an operator bare: ["map"], ["&&"]. *)

  val is_operator : t -> bool
  (** [is_operator n] is [true] iff [n]'s leaf is an operator symbol. *)

  val equal : t -> t -> bool
  (** [equal n n'] is [true] iff the names' components are equal. *)

  val compare : t -> t -> int
  (** [compare n n'] orders names lexicographically by component. The order is
      compatible with {!equal}. *)

  val pp : Format.formatter -> t -> unit
  (** [pp ppf n] formats [n] as {!to_string}. *)

  val pp_error : Format.formatter -> error -> unit
  (** [pp_error ppf e] formats [e] for rule authors, quoting the input and
      pointing at the offending offset. *)
end

(** Module paths — the module-shaped complement of {!Name}.

    The grammar is [uident ("." uident)*]: every component is a module name, and
    the first is a compilation unit as spelled at use sites. A single component
    denotes a whole compilation unit ([Str]); a dotted path denotes a module
    reached by signature walk from its head unit ([Stdlib.Obj]). Where a {!Name}
    denotes one declaration, a module path denotes a {e boundary}: the set of
    declarations reachable through the module — the relation
    {!Scope.matches_module} tests. *)
module Module_path : sig
  type t
  (** The type for module paths. Values are well-formed by construction. *)

  val of_string : string -> (t, Name.error) result
  (** [of_string s] is [Ok p] if [s] parses under the grammar above and
      [Error e] otherwise — the same positioned error shape as
      {!Name.of_string}, rendered by {!Name.pp_error}. *)

  val to_string : t -> string
  (** [to_string p] is [p]'s rendering — the parse input.
      [of_string (to_string p)] is [Ok p]. *)

  val pp : Format.formatter -> t -> unit
  (** [pp ppf p] formats [p] as {!to_string}. *)
end

(** References — the union of the two identity grammars.

    A reference is what configuration surfaces accept where a rule literal would
    pick one grammar itself: a [path] with a capitalized last component is a
    module path in the grammar of {!Module_path}; any other last component is a
    canonical value name in the grammar of {!Name}. Classification is by the
    last component's shape alone — an operator leaf is never module-shaped,
    since ['('] cannot occur in a module path. A reference is data, total to
    consume: [Pat.of_ref] turns one into the identity pattern it denotes without
    a failure case, where the raising combinators are sugar over literals. *)
module Ref : sig
  (** The type for references. Values are well-formed by construction. *)
  type t =
    | Value of Name.t
        (** A canonical value name, matched as [Pat.ident] matches it. *)
    | Module of Module_path.t
        (** A module boundary, matched as {!Scope.matches_module}. *)

  val of_string : string -> (t, Name.error) result
  (** [of_string s] classifies [s] by its last component and parses it under the
      matching grammar — the same positioned error shape as {!Name.of_string},
      rendered for configuration surfaces by {!pp_error}. *)

  val to_string : t -> string
  (** [to_string r] is [r]'s rendering — the parse input.
      [of_string (to_string r)] is [Ok r]. *)

  val pp : Format.formatter -> t -> unit
  (** [pp ppf r] formats [r] as {!to_string}. *)

  val pp_error : Format.formatter -> Name.error -> unit
  (** [pp_error ppf e] renders [e] naming the grammar its input was classified
      under — ["malformed module path"] for a module-shaped input,
      {!Name.pp_error}'s rendering otherwise. Configuration surfaces owe their
      users this classified rendering; {!Name.pp_error} always speaks the value
      grammar. *)
end

(** {1:resolving Resolving} *)

(** The interface files one process reads.

    A unit's names resolve through the [.cmi] files its compiler found, so the
    files are named by path, never by compilation unit name alone: one name maps
    to a different file in each load path that holds it (every multi-module dune
    executable has its own [Dune__exe]). This store memoizes, by path, what the
    process has read: each load-path directory's listing, each interface's
    stored CRC, and each interface's signature. A file is read at most once per
    process; later reads are lookups. It also keeps each name's resolution walk
    per load path, with the interfaces the walk consulted, for the units on that
    load path to share ({!Resolver.resolve}). A store is shared by every unit a
    process judges and is not safe for concurrent use — parallel workers each
    hold their own. *)
module Interfaces : sig
  type t
  (** The type for interface stores. *)

  val v : unit -> t
  (** [v ()] is an empty store. Creation performs no IO. *)

  type read = {
    unit_name : string;  (** The compilation unit looked up, e.g. [Stdlib]. *)
    file : string option;
        (** The first [.cmi] for [unit_name] along the load path, or [None] when
            no directory of the path holds one. *)
    crc : Digest.t option;
        (** The CRC stored in [file] (the digest the compiler wrote of the
            file's signature part, the one importers record), or [None] when
            there is no file or its CRC cannot be read. *)
  }
  (** The type for one interface lookup: what a unit's admission or resolution
      read, and what a later run re-checks before replaying a cached row. *)

  val recheck : t -> load_path:string list -> read list -> bool
  (** [recheck s ~load_path reads] is [true] iff every lookup of [reads], run
      again along [load_path] now, finds the same file with the same CRC — the
      cache's validity test for a row that read [reads]. A file that appeared
      earlier on the path, moved, or changed makes it [false]. *)
end

(** One unit's name resolution.

    A resolver belongs to one unit: it searches that unit's load path — the
    directories its compiler searched ([cmt_loadpath], visible entries then
    hidden, each relative entry anchored at the compile directory) — for
    [uncapitalize(unit) ^ ".cmi"], first hit wins, as the compiler's own lookup
    does. Nothing else is searched: the standard library and the [+unix]-style
    directories are on the path because the build named them.

    Two rules tie the files read to the unit's typing:

    - {e The import filter} ({!check_imports}): every interface the unit
      imported with a CRC must be the first [.cmi] of its name along the path
      and carry that CRC, or be on no directory of the path and listed at that
      CRC by an import found so. Admission refuses the unit otherwise.
    - {e Matching reads only imports.} A canonical name resolves through an
      interface only when the unit imported that compilation unit with a CRC: a
      name whose unit the unit does not import cannot occur in it, so the name
      matches nothing there and no file is read for it. The one exception is a
      fix's spelling check ({!Scope.resolves}), which asks about a name the
      source does not write yet: it reads the first interface along the path,
      exactly as the compiler would when it compiles the fixed source.

    Every lookup is recorded ({!reads}), so the files a unit's result depends on
    are known and a cached result can be re-checked against them. A resolver is
    not safe for concurrent use. *)
module Resolver : sig
  type t
  (** The type for one unit's resolvers. *)

  val v :
    Interfaces.t ->
    load_path:string list ->
    imports:(string * Digest.t option) list ->
    t
  (** [v s ~load_path ~imports] is the resolver of a unit whose anchored load
      path is [load_path] and whose recorded imports ([cmt_imports]) are
      [imports]. Files are read through [s]. Creation performs no IO. A resolver
      for no unit in particular (a literal audit) passes [~imports:[]]: matching
      then resolves nothing, and {!probe} still answers about the interfaces on
      [load_path]. *)

  val check_imports :
    t -> own:string -> (unit, [ `Missing of string | `Stale of string ]) result
  (** [check_imports r ~own] is the import filter: [Ok ()] iff for each
      [(name, Some crc)] of [r]'s imports the first [name.cmi] along its load
      path exists and carries [crc], or no directory holds it and the cmi of
      another import that passes this way lists [(name, Some crc)]. The compiler
      records every entry of the crcs list of each cmi it read as an import,
      looked up or not: an installed library's private module, whose cmi dune
      puts in the library's [.private/] directory on no load path, is listed by
      the public cmis that expose its types. The compiler found no file for it,
      and resolution finds none either. Otherwise the first failing import in
      name order: [`Missing name] when no directory holds the file,
      [`Stale name] when the file found carries another CRC or its CRC cannot be
      read. The stored CRC is read without unmarshalling the signature.

      Two kinds of import are not checked. Imports without a CRC (dune's alias
      modules under [-no-alias-deps]: the compiler read no file for them). And
      [own], the unit's own compilation unit: the compiler never looks its
      interface up along the load path — it writes it, or reads it beside its
      output ([-o]) — so the load path need not hold it (an in-place
      [ocamlc -c dir/a.ml] puts [a.cmi] in [dir/], off the path). *)

  val load_path : t -> string list
  (** [load_path r] is the anchored load path [r] searches. *)

  val reads : t -> Interfaces.read list
  (** [reads r] is every lookup [r] has performed so far — the import filter's
      and resolution's — one per compilation unit name, sorted by name. *)

  val resolve : t -> Name.t -> Shape.Uid.t list
  (** [resolve r n] is the declaration UIDs [n] denotes — the interface UID from
      the defining unit's cmi, in a list because tombstoned re-exports can add
      aliases later. It is [[]] when resolution fails: a unit on the way that
      [r]'s unit does not import with a CRC (no file is read for it), a name
      absent from the walked signature, an opaque step ([Papply], a first-class
      module), or a cmi that cannot be read. An unresolved name makes patterns
      that mention it match nothing — a workspace without [Base] must not error
      on a rule mentioning [Base.*]; the rule test suites alone harden this into
      a failure.

      A cmi that passed the import filter and still cannot be read (its CRC is
      intact, its signature is not) also resolves to [[]] — matching against
      bytes Litany cannot decode would be a guess — and the failure is recorded
      in {!read_failures} of this resolver, whichever unit read the file first:
      the driver surfaces it as this unit's degradation, never as a clean run.
      Signatures are read once per process, and a name's walk along one load
      path is shared by the units on it ({!Interfaces}): a unit that may consult
      every interface the walk consulted takes its answer, one that may not
      resolves [n] to [[]], and both record the reads their own walk would have.
  *)

  val read_failures : t -> (string * string) list
  (** [read_failures r] is the (cmi path, reason) pairs of every interface [r]'s
      resolution needed and could not read, in discovery order, one entry per
      file. Reasons are fixed one-line strings (deterministic bytes). *)

  val resolve_type : t -> Name.t -> Shape.Uid.t list
  (** [resolve_type r n] is {!resolve} in the {e type} namespace: the same
      module walk, with the leaf looked up among the signature's type
      declarations ([Sig_type], yielding the declaration's [type_uid]) instead
      of its values. The name grammar is unchanged — [Stdlib.result],
      [Fix.Outer.t] — and the two namespaces never mix: a value name resolves to
      nothing here, a type name to nothing under {!resolve}. Predefined types
      ([option], [list], [bool], …) are not declared in any cmi and resolve to
      [[]] here; their identity is the predefined path, which
      {!Scope.matches_type} owns. Failure modes and memoization as {!resolve}.
  *)

  val probe : t -> Name.t -> [ `Resolved | `Absent_unit | `Unresolved ]
  (** [probe r n] classifies [n]'s value-namespace resolution through the first
      interfaces along [r]'s load path, imported or not, for literal audits
      ([Pat.Registry]): [`Resolved] — [n] denotes a declaration; [`Absent_unit]
      — [n]'s defining unit has no readable cmi on the path, so nothing can be
      said about [n] (a workspace without [Base] must not fail an audit over a
      rule mentioning [Base.*]); [`Unresolved] — the defining unit's signature
      is in hand and [n] denotes nothing in it: the typo signal the rule harness
      hardens into a failing test. *)

  val probe_type : t -> Name.t -> [ `Resolved | `Absent_unit | `Unresolved ]
  (** [probe_type r n] is {!probe} in the {e type} namespace ({!resolve_type}),
      with one addition: a predefined type's [Stdlib] spelling ([Stdlib.option],
      …) is [`Resolved] — its identity is the predefined path no cmi declares,
      which {!Scope.matches_type} owns. *)
end

(** {1:scopes Per-unit scopes} *)

(** The identity view one unit is matched under.

    Rule authors never construct or query a scope: the loader builds it
    ([Unit.load]) and [Pat]'s matching consumes it — it is public so [ident]
    states the whole identity relation in one domain.

    A scope pairs the unit's resolver with the linted unit's own intra-unit
    equivalence: inside the defining unit itself, use sites carry implementation
    UIDs, so each canonical (interface) UID the linted unit implements is
    extended with that unit's [cmt_declaration_dependencies] reverse image. The
    filter is load-bearing and is the loader's obligation when it builds the
    [intra] function: only [Definition_to_declaration] pairs whose
    {e definition} side is an [Item] of the linted unit with [Impl] provenance
    and whose declaration side is an [Item] with [Intf] provenance (of any unit
    — an [.mli] that [include]s a foreign signature declares its values under
    the foreign unit's interface UIDs) may be admitted. Ascriptions record pairs
    whose definition side is a foreign [Intf] item; admitting them would
    silently rewrite foreign identities, and the filter refuses them on the
    definition side alone. A definition UID of the linted unit occurs only in
    that unit's own tree, so the extension affects matching only inside the unit
    and only for its own definitions. *)
module Scope : sig
  type t
  (** The type for per-unit identity scopes. *)

  val v :
    resolver:Resolver.t ->
    intra:(Shape.Uid.t -> Shape.Uid.t list) ->
    local:Types.signature ->
    t
  (** [v ~resolver ~intra ~local] is the scope resolving names through
      [resolver], extending each resolved UID [u] with [intra u] — the same-unit
      definition UIDs implementing [u] under the filter above — and resolving
      type heads the linted unit itself binds through [local], the unit's own
      signature (its implementation's [str_type] — {!matches_type}'s local-alias
      hop). Units without an [.mli], and canonical UIDs no definition of the
      linted unit implements, have [intra u = []]; a scope for no unit in
      particular (a resolution audit, matching external artifacts alone) passes
      [local = []], under which the head walk stops at persistent units. *)

  val matches : t -> Name.t -> Shape.Uid.t -> bool
  (** [matches sc n uid] is [true] iff [uid] is one of the resolver's UIDs for
      [n] or of their intra-unit extensions. This is the per-node identity test:
      after the first call for [n], an array read at the name's id and a UID
      equality against a 1–2 element set, no IO, no allocation. *)

  val resolves :
    t -> Env.t -> modules:string list -> leaf:string -> Name.t -> bool
  (** [resolves sc env ~modules ~leaf n] is [true] iff the value spelled
      [modules] then [leaf] — [["Option"]] and ["map"] for [Option.map], [[]]
      and ["&&"] for [&&] — written where [env] is the typing environment,
      resolves to a declaration UID that {!matches} [n]. This is the use-site
      direction {!matches} lacks: there the compiler already resolved a written
      identifier; here the identifier is not written yet (a fix is about to
      write it), so the compiler's lookup is replayed over [env]'s {e summary} —
      the construction log a [.cmt] keeps of every typing environment — newest
      entry first: a value or module binding shadows everything older, an [open]
      contributes the opened module's signature at its position (dune's
      [-open Lib__] alias module included, so a library's own [option.ml]
      shadows [Stdlib.Option] here exactly as it does for the compiler), and a
      module head found nowhere is the persistent unit of that name. The value
      must come from the interface of the unit that declares it: an [include]
      and a [module type of] copy a declaration with its UID, and the copy may
      stand for another value. One step reads the load path instead of the
      summary: at the initial [Stdlib] open, a unit of the head's name in a
      directory before [Stdlib]'s shadows [Stdlib]'s member, as the compiler's
      initial environment has it — an unwrapped library's sibling [option.ml] —
      since the summary records that shadow only when the sibling was compiled
      before the unit, and a fix naming it will be compiled after. Only
      [Env.summary] is read: no environment is rebuilt, no load path or global
      state is touched, and the signatures consulted are the summary's own
      declarations plus the first cmis along the unit's load path — imported or
      not, since the fix will make the compiler read them — and [n] itself
      resolves the same way here. Those lookups are recorded in the resolver's
      {!Resolver.reads} like any other.

      Proof-shaped: every step the walk cannot see through — an opened or
      aliased module whose signature cannot be read, a functor, a local named
      module type, an unbound-name marker — answers [false]. A [false] means
      "not proven to resolve to [n]", never "proven different". *)

  val denotes : t -> Env.t -> Longident.t -> Shape.Uid.t -> bool
  (** [denotes sc env lid uid] is [true] iff [lid], written where [env] is the
      typing environment, is the constructor or record label [uid]: the one
      [lid] means where no type is expected, the newest of its name. Read and
      proof-shaped as {!resolves} is. *)

  val declares : t -> Env.t -> Path.t -> Shape.Uid.t -> bool
  (** [declares sc env p uid] is [true] iff the value at path [p], read where
      [env] is the typing environment, is the declaration [uid] itself: [p]'s
      module is, through aliases alone, the interface of the unit that declares
      [uid]. A module that only has the same interface ([module type of List])
      answers [false], and so does a path to a value the unit binds. *)

  val resolves_nil : t -> Env.t -> bool
  (** [resolves_nil sc env] is [true] iff [[]], written where [env] is the
      typing environment, is the predefined empty list: no type, exception or
      open newer in [env]'s summary declares a constructor [[]]. The
      constructor-namespace counterpart of {!resolves}, read the same way and
      proof-shaped the same way: an open whose signature cannot be read answers
      [false]. Type-directed disambiguation, which can pick the predefined [[]]
      past a shadow, is not replayed: such a site answers [false]. *)

  val matches_module : t -> Module_path.t -> Shape.Uid.t -> bool
  (** [matches_module sc p uid] is [true] iff [uid] is inside the module [p]
      denotes — a reference reaching through the module. A single-component [p]
      is a whole compilation unit and matches every UID carrying that unit name
      ([Pat.from_unit]'s relation — no cmi is read, so a vendored unit with no
      cmi on the load path still bounds identities). A dotted [p] resolves by
      the {!Resolver}'s signature walk from its head unit: module aliases hop to
      their targets — a persistent alias target is a unit boundary, so
      [Stdlib.Obj] matches every declaration of [Stdlib__Obj] — and in-signature
      submodules contribute their value declaration UIDs, transitively, functor
      results included (functor-body interface UIDs match every instance, as
      {!matches} documents). Value declarations are the boundary: constructors,
      labels, and types of a forbidden module are not value references and stay
      outside it. A path that fails to resolve — a missing cmi, a name absent
      from the walked signature, an opaque step — matches nothing, exactly as
      {!matches}; unreadable cmis are recorded in {!read_failures} identically.
      Per call after the first for [p]: UID and unit-name equalities against the
      memoized boundary. *)

  val read_failures : t -> (string * string) list
  (** [read_failures sc] is {!Resolver.read_failures} of the scope's resolver —
      the engine's channel: after analyzing a unit it reads the failures its
      matching demanded through here and reports them as that unit's degradation
      notes. Rules never consult it. *)

  val matches_type : t -> Name.t -> Path.t -> bool
  (** [matches_type sc n p] is [true] iff the type-constructor path [p] — a
      [Types.Tconstr] head — denotes the canonical type [n]. Type use sites
      carry paths, not declaration UIDs, so this relation is path-shaped where
      {!matches} is UID-shaped: either [n] is [Stdlib.x] for a predefined type
      [x] ([option], [list], [bool], …) and [p] is its predefined path, or
      walking [p] through its head unit's cmi ([Sig_type], as
      {!Resolver.resolve_type}) yields a UID in [n]'s resolution.

      A head module bound {e in the linted unit itself} by a plain alias
      ([module M = List]) or a functor application
      ([module SM = Map.Make (String)]) resolves through the scope's [local]
      signature ({!v}) to the underlying declaration, and the walk continues as
      above — functor applications keep the functor body's interface UIDs (the
      documented {!matches} behavior), so [SM.t] reaches [Stdlib.Map.Make.t]'s
      [type_uid]. The head binding is located by ident stamp ([Ident.same]),
      never by name, so when [include] leaves several same-named bindings in the
      unit's signature each use resolves to exactly the binding it was typed
      through. An {e ascribed} local module resolves exactly as its written
      signature does: a named module type carries that module type's interface
      UIDs (a [Map.S]-ascribed instance still matches [Stdlib.Map.Make.t] — [S]
      is [Make]'s own result signature); an inline signature mints unit-local
      identities that match no canonical name.

      Documented limits: abbreviations are not expanded — the head constructor
      is compared exactly as the type checker inferred it; and a path whose head
      is neither a persistent unit nor a [local] module binding of the linted
      unit — a type declared in the linted unit, or a module local to an
      expression — matches no canonical name; the intra-unit extension does not
      apply, because there is no use-site UID to extend to. Per call after the
      first for [n]: a predefined-ident equality, or a memoized-signature walk
      of the path. *)

  val abstract_equality : t -> Path.t -> (Path.t * string) option
  (** [abstract_equality sc p] is [Some (a, f)] when the type-constructor path
      [p], walked as {!matches_type} walks it, reaches a declaration read from a
      cmi that is abstract there (no manifest, no constructors or labels, not
      immediate) in a signature that also exports a value [f], ["equal"] or else
      ["compare"]; [a] is [p]. A variant or record declaration reached the same
      way is looked into one level: the first field whose type's head (through
      the predefined [list], [array] and [option]) is such a type declared in
      the same signature answers, [a] being that head spelled under [p]'s
      prefix; fields typed in another module are not followed. [None] otherwise,
      including for declarations the linted unit makes itself. *)
end
