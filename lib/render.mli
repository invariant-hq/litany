(*---------------------------------------------------------------------------
   Copyright (c) 2026 Invariant Systems. All rights reserved.
   SPDX-License-Identifier: ISC
  ---------------------------------------------------------------------------*)

(** Renderers: derived views of one report.

    Each renderer formats a [Engine.Report.t] for one consumer — the report page
    ({!text}: humans at a terminal and dune's diagnostic parser read the same
    bytes), editors and dashboards ({!json}), GitHub annotations ({!github}).
    Renderers are pure formatting: they read the report in its total order and
    may not reorder, filter, or depend on parallelism or cache state — the
    byte-determinism law is theirs too. Channel discipline (stdout vs stderr)
    and exit codes are the driver's; every contract here says what bytes go to
    the formatter, and the driver says where the formatter points. The dial a
    driver selects a renderer with is [Driver.format] — one constructor per
    renderer below. *)

(** {1:renderers Renderers} *)

val text :
  ?color:bool ->
  ?fixes:[ `Hint | `Applied of int | `Proposed of int ] ->
  ?notes_detail:bool ->
  source_of_path:(string -> Source.t option) ->
  Format.formatter ->
  Engine.Report.t ->
  unit
(** [text ~source_of_path ppf rep] formats [rep] as the report page: per finding
    one ocamlc-shaped block, then one summary line and the roster lines. The
    blocks are the exact grammar dune's vendored [ocamlc-loc] lexer accepts,
    validated against that lexer, so the page a failing dune action prints lands
    as dune diagnostics and reaches editors over dune RPC while a terminal reads
    the same bytes in full — there is one page, not a human one and a machine
    one.

    A finding's block is [File "<path>", line L, characters A-B:] (or
    [lines L-M] for a multi-line span; columns are the compiler's convention —
    0-based [pos_cnum - pos_bol], end-exclusive — emitted verbatim), then the
    excerpt — the quoted source line as [L | <line>] with the carets under the
    span on the next line, ocamlc's own shape, which is where the lexer skips an
    excerpt — then [Warning 0 [<rule-name>]: <msg>], the one form for every
    finding (the form whose rule name dune keeps as a structured field), the
    message's further lines indented, a fix line when a fix exists
    ([  fix (<applicability>): <what>], [<what>] the text the fix writes when it
    is one edit of one line and its title otherwise), and a hint line when a
    hint exists ([  hint: <sentence>]) — the parser folds both into the
    finding's message so editors show them with the diagnostic. Indented lines
    that would themselves read as a [File] header are defused (a forged header
    would truncate every later finding). Nothing precedes the first block — dune
    gates on the output starting with [File ].

    Then one summary line — the selected-rule count first
    ([Engine.Report.rules_selected]: the denominator that keeps [0 findings]
    honest about how many rules looked), units, findings with the fixable count
    (the safe fixes [--fix] applies, then how many more [--fix --unsafe] would
    apply) and the run's fix posture ([fixes]: [`Hint], the default, adds "run
    [litany check --fix]" as the fixable count's remedy; the driver passes
    [`Applied n] under [--fix], where the hint would advise what is already
    running — the fixable count still prints, followed by the applied-fix count,
    and [`Applied 0] prints "0 fixes applied": a fix pass that applied nothing
    must say so; [`Proposed n] is the corrections lane's same count with
    "proposed" for "applied" — fixes became dune corrections, and the page must
    not claim a source write the tree never saw), [build failed] or
    [not vouched] when the run has no voucher (the page then also carries an
    unlocated not-judged report of cause [build-failed] or [unvouched]), skips
    with reasons, facts-only counts, and the dropped, degraded, and accepted
    counts when non-zero (accepted findings, those an [allow] hides, are never
    rendered here: [Engine.Report.suppressed] retains them) — then roster lines
    when project rules were blocked ([Engine.Report.project_rules]: the
    run-level blocks — not-capable, incomplete — hold for every rule
    and print once; a collect failure blocks one rule and prints per rule) and
    when kind-gated rules were structurally silent
    ([Engine.Report.withheld_rules], one line each), per-unit degradations,
    per-unit informational notes ([Engine.Report.notes]), and rule failures.
    Every count on the summary line is [Engine.Summary] — the same aggregation
    the json trailer serializes. Dune's parser folds everything after the last
    severity line into the last finding's message, so the last diagnostic an
    editor shows carries the summary and roster lines with it; the terminal and
    dune's own console print the page verbatim.

    [source_of_path] supplies a unit's source for excerpts, consulted with
    [Unit.path] values as carried by the findings — [None] degrades that finding
    to header and message, never an error. The driver must serve bytes it can
    vouch for: re-read and compare against the unit's witness digest, or a
    retained snapshot; on mismatch, return [None] and let the finding degrade
    rather than excerpt bytes the run never saw. Line-anchored
    (offset-inconsistent) findings render without carets by contract, and
    findings in units the report marks offsets-degraded
    ([Engine.Report.degradations] rows carrying [Offsets]) render header and
    message only — corroboration was waived there, so offsets may count
    preprocessed bytes and an excerpt would witness bytes the finding never
    touched; a resolution-degraded unit's offsets are fully verified, so its
    excerpts render as usual.

    [color] enables ANSI styling of the severity word and the carets and
    defaults to [false]; the driver decides from the terminal. The [File] header
    is never styled — the lexer admits nothing but blanks before it — and with
    [color] off the page is LF-terminated plain bytes, byte-identical across
    runs. Golden-tested byte-for-byte against the vendored parser. *)

val json : Format.formatter -> Engine.Report.t -> unit
(** [json ppf rep] formats [rep] as JSON Lines: one finding object per line in
    report order, then one trailer object
    [{"summary": {schema, rules_selected, findings, fixable, fixable_unsafe,
     units, linted, facts_only, suppressed, not_judged, ignored,
     rules_withheld, build_failed, vouched, skipped: [{path, reason}],
     failures: [{rule, path, message}], degraded: [{path, note}], notes:
     [{path, note}], accepted: [{rule, file, line, col, end_line, end_col,
     message, reason}], dropped, roster, exit}}] —
    [schema] is the machine channel's version, [1] (additive keys do not bump
    it; a change to an existing key's meaning does). The scalar counts are
    [Engine.Summary], serialized field-for-field — the same aggregation the text
    page prints, so the machine channel carries the whole truth set:
    [rules_selected] the selection denominator, [fixable] the findings whose
    fix [--fix] applies and [fixable_unsafe] those only [--fix --unsafe]
    applies, [units] the linted and
    facts-only units with the [linted]/[facts_only] split beside it,
    [suppressed] the directive-hidden count ([accepted] lists those findings,
    each with its [allow]'s reason), [vouched] whether anything vouches
    for the build that made the artifacts. [skipped] lists each skipped unit
    with its reason slug ([Unit.Skip.slug] — the summary vocabulary: [stale],
    [wrong-magic], …); [failures] is the isolated rule failures
    ([Engine.Report.failures]) — the records the exit-3 law rides on, so a
    consumer that never parses the text page still sees why the exit code
    hardened; [degraded] the per-unit degradation notes and [notes] the per-unit
    informational notes; [dropped] the emit contract's dropped-finding count;
    [roster] is [Engine.Report.project_rules] structured — one
    [{rule, state, …}] object per selected project rule, [state] one of [ran],
    [unavailable], [incomplete] (with [blocking: [{path, reason}]]), or
    [collect-failed] (with [paths]) —
    and [exit] is [Engine.Report.exit_code]. Consumers read records; CI reads
    the trailer. Each line is one complete JSON value; nothing else is emitted —
    a clean report is the trailer line alone.

    A finding object carries [rule], [severity] (always [warning]), [file],
    [line]/[col]/[end_line]/[end_col] (the compiler's own convention: 1-based
    lines, 0-based end-exclusive byte columns, verbatim), [message], and when
    present [hint] and [fix] —
    [{title, replacement, applicability, edits: [{start, stop, text}]}], edit
    offsets in bytes of the editable source, [replacement] the text a one-edit
    fix writes (absent when the fix has several edits).

    JSON is UTF-8 and litany's paths and fix replacement text are raw bytes:
    every byte-string field ([file], [path], [replacement], edit [text]) is
    emitted lossily (invalid sequences replaced by U+FFFD) and, when the
    original was not valid UTF-8, a sibling [<field>_bytes] hex field carries
    the exact bytes — reversible, no invented escaping. Messages and titles are
    rule-authored prose and are emitted lossily without a twin. *)

(** {1:vocabulary The page's vocabulary} *)

val names : string list
(** [names] is every name the page prints in brackets that is not a catalog
    rule's: [not-judged], every not-judged cause ([Unit.Skip.slug] of each skip
    kind, [build-failed], [unvouched], [rule-raised]), [withheld] of the
    [roster:] lines, and the engine-owned [unused-allow]. *)

val explain : string -> string option
(** [explain name] is what [name] means and what to do about it, for each of
    {!names} — a header line [<name> — <summary>], a paragraph, and a
    [What to do:] line — and [None] for any other name. [litany explain]
    prints it. *)

(** {1:json_values JSON values} *)

val json_string : string -> string
(** [json_string s] is [s] as a JSON string literal — quoted, escaped, each
    invalid UTF-8 sequence replaced by U+FFFD — as {!json} writes its prose
    fields. The catalog's JSON ([litany rules --format json]) uses it. *)

val github : Format.formatter -> Engine.Report.t -> unit
(** [github ppf rep] formats [rep] as GitHub workflow commands — one
    [::warning file=…,line=…,col=…,endColumn=…,title=<rule>::<message>] line
    per finding, values escaped per the
    workflow-command rules (properties escape [% CR LF : ,]; the message escapes
    [% CR LF]). Columns are 1-based on this surface; a multi-line span carries
    [endLine] and no columns (GitHub rejects columns across lines). A finding's
    hint is appended to the message as [hint: <sentence>], then its fix as
    [fix (<applicability>): <what>], as on the text page. No summary or trailer
    — annotations are the entire output. *)
