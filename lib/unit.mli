(*---------------------------------------------------------------------------
   Copyright (c) 2026 Invariant Systems. All rights reserved.
   SPDX-License-Identifier: ISC
  ---------------------------------------------------------------------------*)

(** Admitted units: a source file joined with the artifact the compiler proved
    against it.

    A unit is the [.cmt] the compiler emitted paired with its origin, the
    editable source it was made from, admitted only under a freshness
    {!Witness}: the digest the compiler recorded of the bytes it read equals the
    digest of the bytes on disk, and every interface the compiler typed it
    against is still the one on the unit's own load path (the import filter,
    {!load}). {!type:t} has no other constructor, so a typed finding on
    unverified code is unrepresentable — this is the whole replacement for
    evidence bureaucracy, and it holds or fails identically whoever ran the
    build. A candidate that fails admission is a {!Skip} with an enumerated
    reason, listed in the summary; silence is never ambiguous.

    The two checks cover the unit's bytes and the interfaces it read. The rest
    of what typed it — the command line ([-open], flags), the set of modules the
    build made visible, the preprocessor edge — is the build's to keep current;
    no local check proves it.

    Litany 1.0 admits implementation units only: every unit has a typedtree
    {!implementation}; the [.cmti], when present, is a companion whose decode is
    demand-gated. Entries without a [.cmt] skip as [Skip.Missing_artifact].

    Rules receive units in their callbacks and read them through the accessors
    here; loading ({!load}) is the driver's business. Substrates beyond the
    typedtree — the pre-PPX {!parsetree}, the interface {!interface} — are
    decoded on first access and cached, so a run pays only for what its selected
    rules subscribe to. *)

(** {1:witness Freshness witnesses} *)

(** The proof a unit was admitted under. *)
module Witness : sig
  (** The type for witness kinds. *)
  type kind =
    | Direct
        (** The digest of the origin, the file the user edits, equals
            [cmt_source_digest]. *)
    | Copied
        (** The compiler read a copy of the origin made by the build
            ([copy_files#]): its first line is [# 1 "ORIGIN"], the rest is the
            origin's bytes exactly, and its digest equals [cmt_source_digest].
        *)
    | Derived
        (** The compiler read a file the build derived from the origin (a
            [.pp.ml]): its digest equals [cmt_source_digest], and the run is
            vouched (see {!Unit.load}). *)

  type t
  (** The type for freshness witnesses. *)

  val kind : t -> kind
  (** [kind w] is [w]'s kind. *)

  val anchor : t -> string
  (** [anchor w] is the path of the file whose digest matched
      [cmt_source_digest] — the origin for [Direct], the compiler's input for
      [Copied] and [Derived]. A generated unit's anchor is its input, in the
      build tree. *)

  val source_digest : t -> string
  (** [source_digest w] is the 16-byte raw digest of the origin captured at join
      time — for [Copied] and [Derived] units too, where the anchor digest is
      the input's. It is the write baseline for fixes: an edit is discarded, not
      written, if the file's digest no longer equals it at write time.  The
      write-time comparison is admission's ([Digest0]). *)

  val pp : Format.formatter -> t -> unit
  (** [pp ppf w] formats [w] for debugging. The output is not stable. *)
end

(** {1:skip Skips} *)

(** Admission failures, enumerated.

    Every candidate unit is admitted or is exactly one of these, counted and
    listed in the run summary — a skip is a per-unit non-result, never an error
    that stops the run. Whether a skip additionally aborts the run is policy
    above the loader: a non-empty roster in which every unit skips escalates to
    a refusal — all [Wrong_magic] under one foreign compiler generation naming
    both versions, any other mix with the skip breakdown and a remedy per kind.
*)
module Skip : sig
  (** The type for skip reasons. *)
  type t =
    | Stale
        (** The recorded source digest does not match the bytes of the file the
            compiler read — the source changed since. A rebuild refreshes the
            artifact. *)
    | Stale_import of string
        (** The import filter failed on the named compilation unit: the first
            interface for it along the unit's load path carries another CRC than
            the one the unit was typed against (or its CRC cannot be read) — the
            interface changed since. A rebuild refreshes the artifact. *)
    | Missing_import of string
        (** The import filter failed on the named compilation unit: no directory
            of the unit's load path holds an interface for it — the artifact
            moved, or the interface was deleted, since the compile. *)
    | Wrong_magic of { found : string; expected : string }
        (** The artifact was written by a different compiler version: magic
            [found] where this Litany reads [expected]. Detected before any
            decode; a cheap counted skip (~0.2 ms), the common case in shared
            build stores. *)
    | Missing_source
        (** The unit's origin, or the compiler input admission must read, does
            not exist or cannot be read. *)
    | Missing_artifact
        (** No admissible artifact: the entry names no [cmt] (nor, for an
            interface-only module, a [cmti]), or it does not exist, or is a
            dangling symlink — normal in artifact directories. *)
    | Unvouched
        (** The unit's compiler input is not its origin but a file the build
            derived from it (a [.pp.ml]), and the run is not vouched
            ({!Roster.vouched}): that the input was made from the current origin
            is the build's guarantee, and nothing local can check it. *)
    | Unreadable of string
        (** The artifact failed to decode after a good magic number —
            truncation, corruption. The string is a one-line detail for the
            summary. A rebuild rewrites the artifact. *)
    | Partial_or_packed
        (** The cmt records a partial implementation or a packed module — shapes
            with no whole typedtree to lint. Not observed in real corpora but
            handled, per the taxonomy's contract that decode never crashes the
            run. *)
    | Modified_during_run
        (** The source's digest changed between join and a later re-check (the
            fix loop re-verifies before every write). *)

  val message : t -> string
  (** [message sk] is the summary phrase for [sk] — the fact, never a remedy:
      e.g. ["stale — the source changed since the compiler read it"]. Remedy
      wording is the driver's, keyed on the constructor — only the driver knows
      which adapter ran, so no dune or command-line vocabulary appears here. For
      [Wrong_magic], known magic numbers render as compiler versions
      (["built by OCaml 5.6; this litany reads 5.5"]); unknown magics render
      verbatim. Stable across patch releases; parsed by no one. *)

  val slug : t -> string
  (** [slug sk] is [sk]'s stable machine name — ["stale"], ["wrong-magic"],
      ["stale-import"], ["missing-import"], ["missing-source"],
      ["missing-artifact"], ["unvouched"], ["unreadable"],
      ["partial-or-packed"], ["modified-during-run"]. The JSON [reason]
      vocabulary and the summary grouping key: unlike {!message}, parsed by
      consumers; append-only across releases. *)

  val rank : t -> int
  (** [rank sk] is [sk]'s declaration-order index — the sort key under which
      summary listings group skips by reason, so counts render in taxonomy order
      rather than alphabetically. *)

  val same_generation : string -> string -> bool
  (** [same_generation m m'] is [true] iff magic numbers [m] and [m'] belong to
      the same compiler generation. One generation writes two magics — cmi and
      cmt numbers move in lockstep, and a [.cmt] whose module has no [.mli]
      leads with its embedded cmi block's magic — so a store built by one
      foreign compiler surfaces both ([Caml1999Innn] beside [Caml1999Tnnn]).
      Magics of that standard shape compare by generation number, ignoring the
      cmi/cmt letter; anything else compares byte-equal. The wholesale-mismatch
      escalation's equality over [Wrong_magic.found] — the refusal-side
      counterpart of admission accepting both of this compiler's magics. *)

  val pp : Format.formatter -> t -> unit
  (** [pp ppf sk] formats {!message}. *)
end

(** {1:units Units} *)

type t
(** The type for admitted units. A value of this type is the proof that its
    source and artifact matched under a freshness witness at load time. *)

val load :
  interfaces:Naming.Interfaces.t ->
  compile_dir:string ->
  vouched:bool ->
  Roster.Entry.t ->
  (t, string * Skip.t) result
(** [load ~interfaces ~compile_dir ~vouched e] pairs [e]'s artifact with its
    origin and admits it under a freshness witness and the import filter, or is
    the skip that names why not, with the path the unit is reported under: its
    origin once the artifact has said what it is, else {!Roster.Entry.name}.
    This is the loader — the one place artifact bytes are read and
    Marshal-decoded, exactly once per unit per run.

    Admission, in order: the artifact's magic number is checked before any
    decode ([Skip.Wrong_magic]); the cmt is decoded ([Skip.Unreadable]); a
    partial implementation or a packed module is [Skip.Partial_or_packed].

    {e Pairing.} The compiler's input is [compile_dir / cmt_sourcefile] — the
    path given on the compiler's command line ([cmt_builddir] is never read).
    The origin is the entry's stated source ({!Roster.Entry.source}) when it
    states one — of the input's own basename it is the input's twin, under
    another name the input was made from it. Otherwise: the same relative path
    under the source root (litany's working directory) if that file exists; else
    dune's conventions — an input [x.pp.ml] was made from [x.ml] ([.pp.mli] from
    [.mli]); an input whose first line is [# 1 "PATH"], [PATH] of the input's
    own basename, was copied from [PATH] ([copy_files#], [copy#]), and is
    [Skip.Stale] unless its remaining bytes are exactly [PATH]'s — the origin
    changed since the build (a directive naming another file, a generator's
    own, names no origin). Else the unit is {e generated}: its
    input is its only file, it is reported at that build-tree path, and it is
    facts-only ({!generated}).

    {e The witness.} [Direct] when the origin's digest equals
    [cmt_source_digest]. [Copied] when the copy's does and the copy holds the origin's bytes. [Derived] when the input
    was made from the origin — a [.pp.ml], or a stated origin under another name
    — and the input's digest equals [cmt_source_digest], {e and} [vouched] holds
    ([Skip.Unvouched] otherwise): nothing local can check that the input was
    made from the current origin. A digest that matches nothing is [Skip.Stale].

    Last, the {e import filter}: the unit's load path is its own [cmt_loadpath],
    visible entries then hidden, each relative entry (the empty entry, the
    compiler's working directory, included) anchored at [compile_dir] — the
    directory the compiler ran in, a fact the lane supplies
    ([Roster.compile_dir]). For each [(name, Some crc)] of [cmt_imports] the
    first [name.cmi] along that path must exist and carry [crc]
    ({!Naming.Resolver.check_imports}), else [Skip.Missing_import] or
    [Skip.Stale_import] naming it. Imports without a CRC (alias modules under
    [-no-alias-deps]) and the unit's own interface (the compiler reads it beside
    its output, never along the path) are not checked. Interface files are read
    through [interfaces], the process's store, so a directory or file is read
    once whatever the number of units naming it.

    [vouched] is the lane's word that the build which made the artifact
    succeeded ({!Roster.vouched}): this run executed the build and it exited 0,
    dune ran litany as an action after its dependencies built, or the caller
    passed [--built].

    A [Copied] unit's tree is moved into its origin's coordinates: the directive
    line shifts every byte offset by its length, so each location naming the
    origin is shifted back, and the unit's findings, slices and fixes address
    the origin's bytes.

    The loaded unit's names resolve along that same load path, through the
    interfaces that passed the filter ({!scope}); its {!scope} extends that
    resolver with the intra-unit bridge built from this unit's own
    [cmt_declaration_dependencies], under the load-bearing filter documented at
    {!Naming.Scope}. *)

val interface_only :
  compile_dir:string ->
  vouched:bool ->
  Roster.Entry.t ->
  (string, string * Skip.t) result option
(** [interface_only ~compile_dir ~vouched e] is [None] unless [e] is an
    interface-only module ({!Roster.Entry.interface_only}: a [.cmti] and no
    [.cmt]). Such a module is not a unit this release lints (the engine records
    no row for it: neither judged nor skipped, like a companion interface) when
    its [.cmti] pairs and is fresh as {!load} pairs and admits an implementation
    — [Some (Ok origin)]. Otherwise it is the skip that names why, with the path
    it is reported under: [Skip.Missing_artifact] without a [.cmti], and the
    magic, decode, pairing and digest skips as in {!load}. *)

val rejoin :
  compile_dir:string ->
  vouched:bool ->
  Roster.Entry.t ->
  sourcefile:string ->
  recorded:string ->
  (Source.t * Source.t option * Witness.t) option
(** [rejoin ~compile_dir ~vouched e ~sourcefile ~recorded] is {!load}'s pairing
    and witness for [e] without decoding its artifact, given the artifact's
    [cmt_sourcefile] and [cmt_source_digest] as an earlier {!load} found them
    ({!compiled_from}): the origin's source, the interface source and the
    witness, or [None] when the unit would not be admitted on its bytes. The
    result cache re-checks a stored row with it: a hit performs no decode, and
    the files the artifact pairs with are not key components. *)

(** {1:queries Queries} *)

val path : t -> string
(** [path u] is [u]'s origin ({!load}), or its build-tree input when [u] is
    generated. Findings of [u] anchor only in this file. *)

val name : t -> string
(** [name u] is the compilation unit name the compiler recorded — ["Foo"] for
    [foo.ml]. *)

val source : t -> Source.t
(** [source u] is the origin's bytes read at load time — those the witness
    digested for [Direct], those the copy carries for [Copied]. *)

val interface_source : t -> Source.t option
(** [interface_source u] is the unit's interface source ([.mli]) — the entry's
    stated one, else the [.mli] beside the origin — read once at load time, or
    [None] when there is none, the unit is generated, or the file could not be
    read. It is the text lane's second file: source rules ([Rule.source]) run
    over it and their findings anchor in it; no other substrate derives from it.
    Unlike {!source} it is not witness-checked — a text finding is a claim about
    exactly the bytes read, so staleness cannot place it on unverified code; the
    driver's end-of-run revalidation re-reads it at render like any analyzed
    source. *)

val witness : t -> Witness.t
(** [witness u] is the proof [u] was admitted under. *)

val generated : t -> string option
(** [generated u] is [Some why] iff [u] is generated, [why] naming what
    classified it — ["no source file pairs with it"] when no origin pairs with
    its input ({!load}), ["path ends in .ml-gen"] (dune-generated alias
    modules), or ["line directive names lexer.mll"] when its digest-verified
    bytes carry an OCaml line directive [# N "file"] naming an [.mll] or [.mly]
    file — ocamllex/menhir output by the tools' own convention. Line directives
    naming [.ml] files (cppo, ppx dumps of hand-written sources) do not
    classify: those sources are editable and keep linting. Generated units admit
    normally; the engine gives them the facts-only outcome — no findings in
    files the user cannot edit ([Engine.Report.outcome]).

    The classification scan is lexical (raw bytes, no string/comment awareness),
    so a hand-written file that merely {e quotes} a directive line in a string
    literal classifies too; the marker exists so that reclassification is never
    anonymous: the engine notes it per unit in the report and [--list-units]
    prints it, making a swallowed finding traceable to its cause. Reasons are
    fixed deterministic bytes. *)

val preprocessed : t -> bool
(** [preprocessed u] is [true] iff [u]'s witness is [Derived] or its [cmt_args]
    carry [-pp] or [-ppx] (dune's [staged_pps] compiles the editable source
    under [-ppx], so such units join Direct but carry a post-expansion tree). In
    preprocessed units {!splice} is [None] and the engine downgrades [Safe]
    fixes to [Unsafe]. *)

(** {1:metadata Project metadata}

    The roster entry's ownership facts, re-exposed with type equations so
    project-rule [collect] callbacks read them without a roster argument. Every
    library is public: its exports may have consumers outside the workspace,
    unless the configuration says [(closed-world true)]. *)

(** The type for stanza kinds, equal to [Roster.kind]. *)
type kind = Roster.kind = Library | Executable | Test

val compiled_from : t -> string * string
(** [compiled_from u] is [u]'s artifact's [cmt_sourcefile] and
    [cmt_source_digest], for {!rejoin}. *)

val library : t -> string option
(** [library u] is the owning library's name, if known. *)

val kind : t -> kind option
(** [kind u] is the owning stanza's kind, if known. *)

(** {1:substrates Substrates}

    Each substrate is decoded at most once per unit, on first access, and cached
    in [u] — the demand gate: a run whose selected rules never touch a substrate
    never pays its decode. *)

val implementation : t -> Typedtree.structure
(** [implementation u] is the typedtree of [u]'s implementation — the compiler's
    own post-expansion tree, nothing wrapped. Total: admission guarantees it
    exists. Decoded with the cmt at load time. *)

val interface : t -> Typedtree.signature option
(** [interface u] is the typedtree of [u]'s interface, or [None] when the entry
    named no [.cmti]. Demand-gated: the cmti is read and decoded at the first
    call, then cached — roughly half of decode cost avoided when no selected
    rule needs interface annotations. An unreadable, wrong-magic, or {e stale}
    cmti is [None] with a counted degradation, not a skip of the whole unit: the
    decode is witness-checked against the paired interface source — the cmti's
    recorded source digest must match the {!interface_source} bytes read at load
    — so a cmti that no longer describes the [.mli] on disk degrades rather than
    feeding fabricated rows into interface-sourced analysis ({!exports}). The
    check needs both halves in hand: when the entry names no interface source,
    or the cmti records no source digest, the decode is accepted unchecked —
    stated here, not guessed around. Typed findings cannot anchor in the [.mli]
    (the emit contract owns them to the editable source; only the text lane's
    {!interface_source} findings anchor there, and those never read the cmti —
    the text lane lints the exact bytes it read, witness or no witness). *)

val parsetree : t -> Parsetree.structure option
(** [parsetree u] is the engine's own pre-PPX parse of {!source}, or [None] when
    the editable source does not parse as OCaml (cppo sources and kin — such
    units run typed rules only, with a summary note that attribute rules and
    attribute suppression are unavailable). Demand-gated and cached; the same
    parse serves attribute rules, suppression matching, and the emit contract's
    corroboration. *)

(** {1:slicing Source slicing} *)

val splice : t -> Typedtree.expression -> string option
(** [splice u e] is [e]'s original source text, wrapped in parentheses unless it
    is syntactically atomic — suitable for splicing into a fix replacement. The
    text is [e] as written, annotations included: a type constraint or coercion
    rides on the typedtree node's [exp_extra] while its [exp_loc] stays the
    inner expression's, so the slice extends over the outermost one —
    [(x :> wide)], never the bare [x] whose type the author widened. It is
    [None] when [u] is preprocessed or when [e]'s location does not slice
    cleanly out of {!source}; findings then ship without the fix rather than
    with a wrong one. *)

val text : t -> Typedtree.expression -> string option
(** [text u e] is [e]'s original source text exactly as written — no delimiting.
    Suitable only where the replacement position needs none: a lambda body or a
    [match] arm body, which extend to the end of their construct and cannot
    re-associate with what follows. Everywhere an operand position is possible,
    use {!splice}. [None] under the same conditions as {!splice}. *)

val parenthesized : t -> Typedtree.expression -> bool
(** [parenthesized u e] is [true] when [e]'s source slice starts with an opening
    delimiter and ends with a closing one — ['('] and [')'], or the [begin] and
    [end] keywords — because the parser gives a delimited expression a location
    that includes the delimiters the author wrote: in [check (o = None)] and
    [check begin o = None end] alike the comparison spans the delimiters. A fix
    replacing [e]'s whole location with text that is not self-delimiting must
    then parenthesize the replacement, or the enclosing grammar re-associates
    around it ([check (o = None)] rewritten bare becomes
    [check Option.is_none o], which parses as [(check Option.is_none) o]);
    {!delimited} does exactly that. The test is framing only, no pairing scan —
    [(a) = (b)] answers [true] — because a wrong [true] restores a harmless pair
    while a wrong [false] breaks the program. [false] whenever the slice is
    unavailable ({!splice}'s conditions). *)

val delimited : t -> Typedtree.expression -> string -> string
(** [delimited u e text] is [text] prepared to replace [e]'s whole location:
    wrapped in parentheses when [e] is {!parenthesized} and [text] is not
    syntactically atomic (an identifier, a literal, a bracketed form — the
    shapes {!splice} leaves bare), [text] unchanged otherwise. The one seam for
    fix replacements of an expression — an application, an operator expression,
    an [if], a [match] — whatever the author's delimiters enclosed; the fixed
    source parses where the original did. *)

val operand : t -> Typedtree.expression -> Fix.piece list
(** [operand u e] is [e] as written, for an operand position: the pieces
    {!splice} would write, the source bytes verbatim ({!Fix.src}) in
    parentheses unless atomic. When [e] does not slice ({!splice}'s
    conditions) the piece withholds the fix where the engine proves it. *)

val written : t -> Typedtree.expression -> Fix.piece
(** [written u e] is [e] as written, undelimited: {!text}'s piece, for the
    positions {!text} documents. *)

val delimit : t -> Typedtree.expression -> Fix.piece list -> Fix.piece list
(** [delimit u e pieces] is {!delimited} for pieces: [pieces] in parentheses
    when [e] is {!parenthesized} and [pieces] is not atomic: one atomic
    slice, one slice in parentheses, a value name that is not an operator,
    or [[]]. *)

val slice : t -> Location.t -> string option
(** [slice u loc] is the bytes of [u]'s editable source under [loc] — what a
    {!Fix.src} piece writes — or [None] under {!splice}'s conditions, an empty
    slice included. *)

val keeps_comments : t -> Location.t -> string -> bool
(** [keeps_comments u loc text] is [true] iff replacing the bytes under [loc]
    with [text] deletes no comment: every comment of [loc]'s source slice
    ([(* … *)], nesting counted, string and character literals skipped)
    reappears in [text], as many times as it occurred. A fix that splices
    sub-expressions keeps the comments inside them and loses those in the gaps
    between them — [if c (* why *) then true else false] rewritten to [c] — so a
    [Safe] fix replacing more than it splices asks this first and ships no fix
    when it is [false]. [false] also whenever the slice is unavailable
    ({!splice}'s conditions) or either text does not scan (an unterminated
    comment or string). *)

(** {1:identity Identity} *)

val resolves : t -> Env.t -> modules:string list -> Fix.name -> bool
(** [resolves u env ~modules n] is [true] iff [n], written qualified by
    [modules] where [env] is the typing environment, resolves to the
    declaration [n] names: for a value, [modules] then [n]'s leaf ([["Option"]]
    then [map]) under {!Naming.Scope.resolves}' relation; for {!Fix.nil}, [[]]
    unqualified under {!Naming.Scope.resolves_nil}'. The resolution is the
    compiler's, replayed over [env]'s summary: a local [module Option], a
    [let ( && ) = …], an [open] of a module providing either, and a dune
    library's own [option.ml] all make it [false].

    Proof-shaped: [false] means not proven — an open or alias the walk cannot
    read through answers [false] too. This is the engine's check before it
    offers a [Safe] fix; rules write {!Fix.name} pieces and never ask. *)

val spell : t -> Env.t -> Fix.name -> string option
(** [spell u env n] is the shortest spelling of [n] that {!resolves} in [env]:
    the leaf alone, then each longer suffix of the canonical path
    ([map], [Option.map], [Stdlib.Option.map]); an operator only bare, [[]] only
    as itself. [None] when none proves. *)

val scope : t -> Naming.Scope.t
(** [scope u] is the identity view [Pat] matches [u] under: [u]'s own resolver
    extended with [u]'s intra-unit equivalence (see {!Naming.Scope}). *)

val resolver : t -> Naming.Resolver.t
(** [resolver u] is [u]'s own resolver: its anchored load path, its imports, and
    the record of every interface lookup its admission and analysis performed so
    far ({!Naming.Resolver.reads}) — what [u]'s result depends on beyond its own
    files. Analysis can add lookups (a rule resolving a name); read them after
    the unit's analysis is complete. *)

(** {1:uses Use index} *)

val uses : t -> Shape.Uid.t -> Location.t list
(** [uses u uid] is the locations, in traversal order, of the identifier
    expressions of [u]'s implementation whose value description carries the
    declaration UID [uid] — every use of that declaration in the unit, however
    spelled: bare, qualified through a module path, or through an alias. It is
    [[]] when the unit never uses the declaration. The natural join key is the
    UID a variable pattern carries ([Pat.bound_var]), so "is this binding used,
    and where" is one query — the whole-unit visibility per-node rules otherwise
    lack, kept traversal-free on the rule side, and the seam per-unit fact
    collection builds on.

    Demand-gated like the other substrates: the first call traverses the
    implementation once and caches a UID-keyed index; later calls are lookups
    returning the cached lists, allocation-free. Value identifiers only. Ghost
    locations are included — a synthesized use is still a use.

    The bounded, subtree-scoped complement is [Pat.occurs]: an [Ident.same]
    occurrence test over one expression, no index. This index answers the
    whole-unit question by UID; [occurs] answers the local one by ident. *)

val implementations : t -> Shape.Uid.t -> Shape.Uid.t list
(** [implementations u uid] is the definition UIDs of [u]'s implementation that
    the artifact records as implementing the interface declaration [uid] — the
    intra-unit definition-to-declaration bridge ([cmt_declaration_dependencies]
    under the admission filter [Naming.Scope] documents, the same table {!scope}
    extends matching with). [[]] for units without an [.mli] and for
    declarations [u] does not implement. The {!uses} index is keyed by the UIDs
    use sites carry — inside the defining unit those are definition UIDs — so
    "is this interface-sourced export used in its own unit" is [uses u uid]
    joined with [implementations u uid] — the project-rule [collect] query. O(1)
    after load; the bridge is retained from the load-time decode. *)

val module_uses : t -> Ident.t -> Location.t list
(** [module_uses u m] is the locations, in traversal order, of the references in
    [u]'s implementation that mention the module bound as [m]: every [Path.t]
    stored anywhere in the implementation tree that the default iterator
    reaches, matched by [Ident.same] on any component position — root, [Pdot]
    prefix, and [Papply] arguments included — plus the result-type head paths of
    constructor and label descriptions at both expression- and pattern-side use
    sites (a qualified [M.C] or [M.field] stores no path of its own; its
    description's result type does), and the extension constructor's own tag
    path at those same sites (an exception's result type is the predef [exn];
    only the tag path carries the module it is spelled through). The carriers,
    as illustration of that rule rather than its statement: expression
    identifiers, module expressions ([Tmod_ident] — [open], [include], aliases,
    functor arguments, first-class-module packs), module types
    ([Tmty_ident]/[Tmty_alias]), type-constructor references ([Ttyp_constr]) and
    package types, class references, type- and pattern-level opens, and
    extension-constructor references and rebinds. [[]] when the unit never
    mentions the module.

    {b Completeness is load-bearing}: this query's consumers report absence, so
    a missed carrier manufactures a false positive — the inverse of the
    catalog's usual FN-safe direction. The fixture contract demands one use per
    carrier form above. Ghost locations count — a synthesized use is still a
    use. Demand-gated and cached like {!uses}; keyed by [Ident] rather than UID
    because module idents are unit-local and paths carry them directly. *)

(** {1:exports Export index} *)

(** Exported declarations. *)
module Export : sig
  (** The type for exported-declaration kinds. 1.0 indexes value, type, module,
      and exception declarations; module types, classes, and non-exception
      extension constructors ([type t += …]) contribute no rows. Every
      constructor has a tenant: [restricted-public-exception] fires on
      [Exception] rows, [restricted-export-name] polices [Value] and [Type] by
      kind, and dead-code roots span all four. *)
  type kind = Value | Type | Module | Exception

  type t
  (** The type for one exported declaration of a unit. *)

  val uid : t -> Shape.Uid.t
  (** [uid x] is the declaration UID of [x] — the identity use sites in other
      units carry, so the join key against {!Unit.uses} queries and {!Unit.deps}
      rows. Whose UID it is depends on the unit's source case, stated at
      {!Unit.exports}. *)

  val name : t -> string
  (** [name x] is [x]'s dotted path from the unit's top level — ["shout"],
      ["Asc.length"]. The unit qualifier is {!Unit.name}, left to the consumer.
  *)

  val kind : t -> kind
  (** [kind x] is [x]'s declaration kind. *)

  val loc : t -> Location.t
  (** [loc x] is the declaration's location as the signature records it — in the
      interface source for interface-sourced rows, in the implementation for
      derived rows. Exports are fact inputs for project rules; findings still
      anchor only in the editable source, per the emit contract. *)

  val implementation : t -> (Shape.Uid.t * Location.t) option
  (** [implementation x] is [x]'s declaration in the unit's implementation:
      its definition UID and the location of the name it declares — a [let]
      binder, an [external], a type's or an exception's name — in the
      editable source, where a finding about the row anchors. For a derived
      row it is the row's own UID; for an interface-sourced row, the
      definition the artifact pairs with the interface declaration
      ({!Unit.implementations}), never a declaration that only shares the
      name. [None] for module rows, and for a row whose definition no
      structure of the implementation declares that its root reaches through
      module bindings, [include]s and ascriptions (an [include] of another
      module, a functor's result). Computed with the rows. *)

  val pp : Format.formatter -> t -> unit
  (** [pp ppf x] formats [x] for debugging. The output is not stable. *)
end

val exports : t -> Export.t list
(** [exports u] is [u]'s exported declarations, in signature order, a module's
    row preceding its members'. The source is one of two cases:

    - {e Interface}: the entry named a [.cmti] and it decodes ({!interface} is
      [Some _]). Rows come from the interface's recorded signature — the same
      signature the unit's cmi carries — so UIDs are the unit's interface
      identities, exactly the UIDs use sites in other units carry, and locs
      point into the [.mli]. An [.mli] that [include]s a foreign signature
      declares values under the foreign unit's interface UIDs; rows report them
      as recorded. Interface-sourced rows inherit {!interface}'s witness check:
      a cmti whose recorded source digest no longer matches the interface
      source's bytes degrades, and rows fall to the Derived case below — never
      to fabricated interface rows.
    - {e Derived}: everything else. Rows come from the signature the compiler
      derived for the implementation. For a unit without an [.mli] these
      definition UIDs {e are} its exported identities — the derived cmi embeds
      them. For an mli-backed unit whose cmti the entry did not name, or whose
      cmti failed to decode or its witness check ({!interface}'s counted
      degradation), the derived rows over-approximate the export surface (values
      the [.mli] hides appear) and carry definition UIDs, not the interface
      identities foreign use sites carry — stated here, never guessed around.

    Module rows recurse into literal sub-signatures only ([Mty_signature]): a
    re-export [module L = List] is one Module row, the aliased contents stay the
    target unit's; named module types and functors are opaque. A module
    ascription mints fresh UIDs and rows report the minted identity, never the
    ascribee's.

    Demand-gated and cached like the substrates: the first call reads the
    already-decoded signature — decoding the cmti via {!interface} in the
    interface case — and later calls return the same list. Deterministic:
    signature order, pinned by the unit's own artifact. *)

(** {1:deps Outgoing references} *)

(** Cross-unit references. *)
module Dep : sig
  type t
  (** The type for one outgoing cross-unit reference. *)

  val unit_name : t -> string
  (** [unit_name d] is the referenced compilation unit's name as the artifact
      records it — ["Stdlib__List"], ["Fix_wit__Wit_sigs"]. *)

  val uid : t -> Shape.Uid.t
  (** [uid d] is the referenced declaration's UID — the join key against the
      target unit's {!Export.uid}s. Always a declaration the artifact's tables
      pin; references resolved only to a unit, never to a declaration, are not
      rows at all but names in {!Unit.unit_refs}. *)

  val pp : Format.formatter -> t -> unit
  (** [pp ppf d] formats [d] for debugging. The output is not stable. *)
end

val deps : t -> Dep.t list
(** [deps u] is [u]'s outgoing item-level cross-unit references — every foreign
    {e declaration} [u]'s own artifact records it touching — deduplicated by UID
    and sorted by unit name, then UID. Three recorded sources, one list:

    - {e Declaration dependencies}: both sides of every recorded pair whose UID
      belongs to another unit — the foreign interface items an [.mli] [include]
      declares through, the foreign definition a module ascription binds.
    - {e The use index}: the value identifiers of the implementation whose
      declaration UID belongs to another unit — {!uses}' own keys, the
      item-level rows a dead-code join matches against the target unit's
      exports.
    - {e Ident occurrences}: occurrence reductions the compiler resolved to
      foreign declaration UIDs (an alias chain contributes every step).

    Every row's {!Dep.uid} pins a declaration; references the artifact records
    only at unit granularity are {!unit_refs}, never rows here. Same-unit,
    predefined, and locally-minted identities never appear.

    Demand-gated and cached: the first call scans the two tables retained from
    the load-time decode — released once the rows are built — and builds the
    {!uses} index if no call has yet; later calls return the cached rows.
    Deterministic by the sort above, whoever ran the build. *)

val unit_refs : t -> string list
(** [unit_refs u] is the names of the compilation units [u]'s artifact records
    it referencing {e without pinning a declaration}, deduplicated and sorted —
    the unit-level residue of the {!deps} scan. Two sources: a reference the
    compiler resolved to a unit's own [Compilation_unit] identity, and each unit
    an {e unresolved} occurrence shape names — the compiler's own reduction is
    local, so a cross-unit projection like [List.length] stays unresolved in the
    artifact, naming its head unit ([Stdlib]) and no declaration. These names
    keep such references honest: a consumer reporting absence over {!deps} joins
    must treat a unit named here as touched. "Which units does [u] touch" is
    this list unioned with the {!deps} rows' {!Dep.unit_name}s. Same-unit names
    never appear; demand-gated and cached with {!deps} (one scan computes both).
*)
