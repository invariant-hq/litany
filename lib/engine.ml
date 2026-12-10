(*---------------------------------------------------------------------------
   Copyright (c) 2026 Invariant Systems. All rights reserved.
   SPDX-License-Identifier: ISC
  ---------------------------------------------------------------------------*)

module Report = struct
  type outcome = Linted | Facts_only | Skipped of Unit.Skip.t
  type failure = { rule : string; unit_path : string; message : string }

  type project_block =
    | Not_capable
    | Incomplete of (string * Unit.Skip.t) list
    | Ambiguous of (string * string list) list
    | Collect_failed of string list

  type degradation = Offsets | Resolution of { cmi : string; reason : string }

  (* One admitted unit's whole contribution to a report — the payload record,
     promoted to the report's substrate. [t] stores these rows and every
     reader below is a derivation over them, so a replayed unit, a demoted
     unit, and a fresh one are the same data answering the same questions. *)
  type contribution = {
    path : string;
        (** The path the unit is reported under ([Unit.path]): the artifact
            decides it, so a replayed row carries it. *)
    unit_name : string;
        (** The compilation unit name the compiler recorded — the ambiguity
            tabulation reads it on fresh and replayed rows alike. *)
    generated : string option;
        (** The generated marker: [Some why] is a facts-only unit. *)
    kept : (string * Finding.t) list;  (** (rule name, finding). *)
    audits : (string * Finding.t) list;
    suppressed : (string * string * Finding.t) list;
        (** (rule, reason, finding), emission order. *)
    notes : string list;
    dropped : int;
    degradations : degradation list;
    failures : (string * string) list;  (** (rule, message), sorted. *)
    facts : (string * string list) list;
        (** Project-rule facts by rule name, each fact one [Marshal] frame
            sealed by [Rule.project]'s constructor — bytes at the seam, so every
            payload channel and the report phase hand the same bytes. *)
    load_path : string list;  (** The unit's anchored load path. *)
    reads : Naming.Interfaces.read list;
        (** Every interface lookup the unit's admission and analysis performed
            ([Naming.Resolver.reads]): what the row depends on beyond the unit's
            own files, re-checked before a cached row replays. *)
  }

  type row = Skip of Unit.Skip.t | Unit of contribution

  (* The memoized flattened views: the substrate is [rows]; these exist so
     [iter_findings] stays allocation-free per call. Demoting rebuilds them. *)
  type view = {
    v_findings : (string * Rule.Severity.t * Finding.t) list;
    v_suppressed : (string * string * Finding.t) list;
  }

  type t = {
    rows : (string * row) list;  (** Roster order — the ledger. *)
    project_names : string list;
        (** The selected project rules, selection order. *)
    capable : bool;  (** [Roster.project_capable] at the run. *)
    project_findings : (string * Finding.t) list;
        (** (rule name, finding) as the report phase emitted them — raw: [keep],
            severity, and the block gate apply in the view. *)
    project_dropped : int;
    withheld_rules : (string * string) list;
        (** Kind-gated local rules structurally silent in this run — (rule,
            reason) pairs in selection order — silence enumerated, never read as
            cleanliness. *)
    failures : failure list;
    rules_selected : int;
    keep : path:string -> rule:string -> bool;
    asked : string -> bool;
        (** Whether the run was asked about a path: some selected rule's reports
            there survive [keep]. *)
    build_failed : bool;
    vouched : bool;
        (** [Roster.vouched] at the run: the build that made the artifacts is
            known to have succeeded. *)
    scope : string option;  (** [Roster.scope] at the run. *)
    severity_of : string -> Rule.Severity.t option;
    view : view Lazy.t;
  }

  (* The report's total order: (path, start offset, rule name, end offset,
     message). Once path and start are equal, [Finding.compare]
     reduces to exactly the end-offset-then-message tail, so it supplies
     it. *)
  let compare_keyed r1 f1 r2 f2 =
    let l1 = (Finding.loc f1).Location.loc_start
    and l2 = (Finding.loc f2).Location.loc_start in
    let c = String.compare l1.pos_fname l2.pos_fname in
    if c <> 0 then c
    else
      let c = Int.compare l1.pos_cnum l2.pos_cnum in
      if c <> 0 then c
      else
        let c = String.compare r1 r2 in
        if c <> 0 then c else Finding.compare f1 f2

  let compare_reported (r1, _, f1) (r2, _, f2) = compare_keyed r1 f1 r2 f2

  let compare_suppressed (r1, why1, f1) (r2, why2, f2) =
    let c = compare_keyed r1 f1 r2 f2 in
    if c <> 0 then c else String.compare why1 why2

  (* Two roster entries for one source path — two artifact copies of
     one unit — emit identical rows; sorting makes the copies adjacent and an
     identical report row is one row, not two. One closure, applied uniformly
     to every sorted view. *)
  let dedup_sorted ~compare sorted =
    List.rev
      (List.fold_left
         (fun acc x ->
           match acc with
           | prev :: _ when compare prev x = 0 -> acc
           | _ -> x :: acc)
         [] sorted)

  let outcome_of_row = function
    | Skip sk -> Skipped sk
    | Unit c -> (
        match c.generated with Some _ -> Facts_only | None -> Linted)

  let units rep = List.map (fun (p, row) -> (p, outcome_of_row row)) rep.rows

  (* {2 The project-rule disposition algebra}

     Everything derives from the rows, so the run's report gate and every
     consumer page read one function and cannot disagree. *)

  let skipped_pairs rows =
    List.filter_map (function p, Skip sk -> Some (p, sk) | _ -> None) rows

  (* Admitted units tabulated by compilation unit name: a name declared by
     two distinct paths makes every name-keyed cross-module join ambiguous,
     so the engine blocks every project [report] rather than let one report
     over a collapsed identity. Two rows with one path — two artifact copies
     of one unit — are one unit, never a duplicate. Names sorted; paths in
     roster order.

     Dune's generated per-stanza executable alias modules ([dune__exe.ml-gen],
     every one compilation unit [Dune__exe]) would trip this tabulation on any
     workspace with two multi-module executable or test stanzas — a guaranteed
     layout, so project rules would be blocked forever. Of the two candidate
     fixes (exclude the alias units from the roster, or path-key them out of
     this tabulation), exclusion at the roster is the chosen one and
     lives in the dune adapter: a path-keyed exemption here would readmit
     duplicate-named units whose name-keyed joins (the fact rows' unit-name
     targets, the solver's synthetic [link]/[all] nodes) stay exactly as
     ambiguous as this gate exists to refuse — qualifying identity by owner
     path everywhere is the eventual fix, deferred past 1.0.
     The tabulation itself is deliberately total: a real duplicate — two
     executables both named [main.ml] — still blocks, and any non-dune
     adapter that feeds duplicate alias units gets the same honest block
     instead of a silent exemption. *)
  let ambiguities rows =
    let paths_by_name : (string, string list) Hashtbl.t = Hashtbl.create 16 in
    List.iter
      (fun (p, row) ->
        match row with
        | Skip _ -> ()
        | Unit c ->
            let paths =
              Option.value
                (Hashtbl.find_opt paths_by_name c.unit_name)
                ~default:[]
            in
            if not (List.mem p paths) then
              Hashtbl.replace paths_by_name c.unit_name (paths @ [ p ]))
      rows;
    List.sort
      (fun (a, _) (b, _) -> String.compare a b)
      (Hashtbl.fold
         (fun name paths acc ->
           match paths with _ :: _ :: _ -> (name, paths) :: acc | _ -> acc)
         paths_by_name [])

  let collect_failed_units rows name =
    List.filter_map
      (fun (p, row) ->
        match row with
        | Unit c when List.mem_assoc name c.failures -> Some p
        | Unit _ | Skip _ -> None)
      rows

  let block_of ~capable ~rows name =
    if not capable then Some Not_capable
    else
      match skipped_pairs rows with
      | _ :: _ as blocking -> Some (Incomplete blocking)
      | [] -> (
          match ambiguities rows with
          | _ :: _ as dups -> Some (Ambiguous dups)
          | [] -> (
              match collect_failed_units rows name with
              | [] -> None
              | paths -> Some (Collect_failed paths)))

  let project_rules rep =
    List.map
      (fun name -> (name, block_of ~capable:rep.capable ~rows:rep.rows name))
      rep.project_names

  (* {2 The derived views} *)

  let make_view ~rows ~capable ~project_findings ~keep ~severity_of =
    lazy
      (let keep_finding name f =
         keep ~path:(Finding.loc f).Location.loc_start.pos_fname ~rule:name
       in
       let unit_rows =
         (* [keep] selects by the file a finding is in: the unit's own path
            for every lane but the interface text lane, whose findings carry
            the interface source's path. Audit findings are engine-owned
            warnings: no [Rule.t] backs them, so there is no group to
            derive severity from — warnings by definition. A row naming a
            rule outside the selected set cannot arise under the payload
            channels' contracts; dropped defensively rather than crash on a
            corrupt byte. *)
         List.concat_map
           (fun (_, row) ->
             match row with
             | Skip _ -> []
             | Unit c ->
                 List.filter_map
                   (fun (name, f) ->
                     match severity_of name with
                     | Some sev when keep_finding name f -> Some (name, sev, f)
                     | Some _ | None -> None)
                   c.kept
                 @ List.filter_map
                     (fun (name, f) ->
                       if keep_finding name f then
                         Some (name, Rule.Severity.Warning, f)
                       else None)
                     c.audits)
           rows
       in
       let project_rows =
         (* A project rule's findings stand only while nothing blocks it —
            demoting a unit blocks every project rule, so universal claims
            never outlive the universe they quantified over. *)
         List.filter_map
           (fun (name, f) ->
             if block_of ~capable ~rows name = None && keep_finding name f then
               match severity_of name with
               | Some sev -> Some (name, sev, f)
               | None -> None
             else None)
           project_findings
       in
       let v_findings =
         dedup_sorted ~compare:compare_reported
           (List.stable_sort compare_reported (unit_rows @ project_rows))
       in
       let v_suppressed =
         dedup_sorted ~compare:compare_suppressed
           (List.stable_sort compare_suppressed
              (List.concat_map
                 (fun (_, row) ->
                   match row with Skip _ -> [] | Unit c -> c.suppressed)
                 rows))
       in
       { v_findings; v_suppressed })

  let findings rep =
    List.map (fun (rule, _, f) -> (rule, f)) (Lazy.force rep.view).v_findings

  let iter_findings rep fn =
    List.iter
      (fun (rule, severity, f) -> fn ~rule ~severity f)
      (Lazy.force rep.view).v_findings

  let suppressed rep =
    List.map
      (fun (rule, reason, f) -> (rule, f, reason))
      (Lazy.force rep.view).v_suppressed

  let degradation_message = function
    | Offsets ->
        "editable source does not parse — attribute rules, attribute \
         suppression, and corroboration unavailable"
    | Resolution { cmi; reason } ->
        Printf.sprintf
          "canonical-name resolution degraded: unreadable cmi %s (%s) \
           \xe2\x80\x94 rules mentioning names it defines match nothing"
          cmi reason

  (* Every row carries its own claims: a unit whose resolution needed an
     unreadable cmi says so whichever unit read the file first. *)
  let degradations rep =
    List.concat_map
      (fun (p, row) ->
        match row with
        | Skip _ -> []
        | Unit c -> List.map (fun d -> (p, d)) c.degradations)
      rep.rows

  let degraded rep =
    List.map (fun (p, d) -> (p, degradation_message d)) (degradations rep)

  let notes rep =
    List.concat_map
      (fun (p, row) ->
        match row with
        | Skip _ -> []
        | Unit c ->
            (match c.generated with
              | Some why ->
                  [ (p, Printf.sprintf "generated (%s) — facts-only" why) ]
              | None -> [])
            @ List.map (fun n -> (p, n)) c.notes)
      rep.rows

  let withheld_rules rep = rep.withheld_rules
  let failures rep = rep.failures

  let dropped rep =
    List.fold_left
      (fun acc (_, row) ->
        match row with Skip _ -> acc | Unit c -> acc + c.dropped)
      rep.project_dropped rep.rows

  let rules_selected rep = rep.rules_selected
  let asked rep path = rep.asked path

  let not_judged rep =
    List.filter (fun (p, _) -> rep.asked p) (skipped_pairs rep.rows)

  let with_build_failure rep = { rep with build_failed = true }
  let build_failed rep = rep.build_failed
  let vouched rep = rep.vouched
  let scope rep = rep.scope

  (* The verdict: 0 only when the run is vouched, every selected rule judged
     every unit the run was asked about, and nothing is open. Everything the
     run did not judge — an asked skip, a rule that raised, a project rule
     that did not run, a kind-gated rule with nothing to gate on, a failed
     build — is as unclean as a finding, and so is a run nothing vouches for:
     the caller's next action differs, the page says which. *)
  let exit_code rep =
    let clean =
      (Lazy.force rep.view).v_findings = []
      && rep.vouched && rep.failures = [] && (not rep.build_failed)
      && not_judged rep = []
      && rep.withheld_rules = []
      && List.for_all (fun (_, block) -> block = None) (project_rules rep)
    in
    if clean then 0 else 1

  let remake rep ~rows ~project_findings =
    {
      rep with
      rows;
      project_findings;
      view =
        make_view ~rows ~capable:rep.capable ~project_findings ~keep:rep.keep
          ~severity_of:rep.severity_of;
    }

  (* End-of-run revalidation, pointwise on the ledger: demoting an admitted unit removes its whole contribution —
     findings, suppressed findings, notes, degradations — and, because every
     project-rule disposition derives from the rows, moves every project rule
     to [Incomplete] with the demoted unit among the blockers, dropping
     project findings from the page. Rule failures stay — they happened, and
     the bug must not go silent. *)
  let demote ~path skip rep =
    if List.mem_assoc path rep.rows then
      let rows =
        List.map
          (fun (p, row) ->
            if String.equal p path then
              (p, match row with Unit _ -> Skip skip | Skip _ -> row)
            else (p, row))
          rep.rows
      in
      remake rep ~rows ~project_findings:rep.project_findings
    else
      (* A path that is no unit's own but anchors findings — an interface
         source of the text lane: exactly those findings go, project
         findings included, no outcome or disposition touched. *)
      let elsewhere f =
        not (String.equal (Finding.loc f).Location.loc_start.pos_fname path)
      in
      let rows =
        List.map
          (fun (p, row) ->
            match row with
            | Skip _ -> (p, row)
            | Unit c ->
                ( p,
                  Unit
                    {
                      c with
                      kept = List.filter (fun (_, f) -> elsewhere f) c.kept;
                      audits = List.filter (fun (_, f) -> elsewhere f) c.audits;
                      suppressed =
                        List.filter
                          (fun (_, _, f) -> elsewhere f)
                          c.suppressed;
                    } ))
          rep.rows
      in
      remake rep ~rows
        ~project_findings:
          (List.filter (fun (_, f) -> elsewhere f) rep.project_findings)
end

(* One summary, derived once: the text page prints it and the json trailer
   serializes it field-for-field, so the human and machine channels cannot
   disagree on the truth set. *)
module Summary = struct
  type t = {
    rules_selected : int;
    linted : int;
    facts_only : int;
    units : int;
    findings : int;
    fixable : int;
    suppressed : int;
    not_judged : int;
    not_judged_by_reason : (string * int) list;
    ignored : int;
    rules_withheld : int;
    rule_failures : int;
    build_failed : bool;
    vouched : bool;
    dropped : int;
    degraded : int;
    exit_code : int;
  }

  let of_report rep =
    let linted = ref 0 and facts_only = ref 0 and skipped = ref 0 in
    List.iter
      (fun (_, outcome) ->
        match (outcome : Report.outcome) with
        | Report.Linted -> incr linted
        | Report.Facts_only -> incr facts_only
        | Report.Skipped _ -> incr skipped)
      (Report.units rep);
    let not_judged = Report.not_judged rep in
    let skips = Hashtbl.create 8 in
    List.iter
      (fun (_, sk) ->
        (* Grouped by the skip taxonomy's machine slug, in declaration-order
           rank — the vocabulary both renderers share. *)
        let key = (Unit.Skip.rank sk, Unit.Skip.slug sk) in
        Hashtbl.replace skips key
          (1 + Option.value (Hashtbl.find_opt skips key) ~default:0))
      not_judged;
    let findings = ref 0 and fixable = ref 0 in
    Report.iter_findings rep (fun ~rule:_ ~severity:_ f ->
        incr findings;
        if Finding.fix f <> None then incr fixable);
    {
      rules_selected = Report.rules_selected rep;
      linted = !linted;
      facts_only = !facts_only;
      units = !linted + !facts_only;
      findings = !findings;
      fixable = !fixable;
      suppressed = List.length (Report.suppressed rep);
      not_judged = List.length not_judged;
      not_judged_by_reason =
        List.map
          (fun ((_, slug), n) -> (slug, n))
          (List.sort compare
             (Hashtbl.fold (fun k n acc -> (k, n) :: acc) skips []));
      ignored = !skipped - List.length not_judged;
      rules_withheld =
        List.length
          (List.filter (fun (_, b) -> b <> None) (Report.project_rules rep))
        + List.length (Report.withheld_rules rep);
      rule_failures = List.length (Report.failures rep);
      build_failed = Report.build_failed rep;
      vouched = Report.vouched rep;
      dropped = Report.dropped rep;
      degraded = List.length (Report.degraded rep);
      exit_code = Report.exit_code rep;
    }
end

(* {1 Registry validation}

   Pure checks over the selected rule set. Duplicate names are refused before
   any unit loads; the fix promise is checked per emitted finding. *)

(* [duplicate_name rules] is the first rule name declared twice, in list
   order. *)
let duplicate_name rules =
  let seen = Hashtbl.create 16 in
  List.find_map
    (fun r ->
      let n = Rule.name r in
      if Hashtbl.mem seen n then Some n
      else begin
        Hashtbl.add seen n ();
        None
      end)
    rules

(* [breaks_promise r f] is [true] iff [r] promised [Never] and [f] carries a
   fix — a rule failure, checked here because only the engine sees both. *)
let breaks_promise rule finding =
  (match Rule.fix rule with
    | Fix.Never -> true
    | Fix.Sometimes | Fix.Always -> false)
  && Finding.fix finding <> None

(* {1 Kind index}

   The selected rules, partitioned once per run by the node kind their
   constructor subscribed them to — dispatch then pays O(rules subscribed to
   that kind) per node. Expression rules are further partitioned by head
   (their first sets, [Rule.expr ?first]), so an expression pays only for
   the rules that declared its head. Source callbacks are wrapped to take
   the context so every kind dispatches through the one [dispatch_all]. *)

type kinds = {
  exprs : (Rule.t * (Ctx.t -> Typedtree.expression -> Finding.t list)) list;
      (** Every expression rule, in [rules] order. *)
  by_head :
    (Rule.t * (Ctx.t -> Typedtree.expression -> Finding.t list)) list array;
      (** [by_head.(First.index e)] is the expression rules dispatched at [e],
          in [rules] order: all of them when first sets are disabled
          ([run ~first_sets:false]). *)
  patterns : (Rule.t * (Ctx.t -> Typedtree.pattern -> Finding.t list)) list;
  bindings :
    (Rule.t * (Ctx.t -> Typedtree.value_binding -> Finding.t list)) list;
  type_decls :
    (Rule.t * (Ctx.t -> Typedtree.type_declaration list -> Finding.t list)) list;
  let_groups :
    (Rule.t
    * (Ctx.t ->
      Location.t * Asttypes.rec_flag * Typedtree.value_binding list ->
      Finding.t list))
    list;
      (** The labelled [Let_group] callback uncurried over one payload value, so
          the one [dispatch_all] serves this kind too. *)
  module_bindings :
    (Rule.t * (Ctx.t -> Rule.Module_binding.t -> Finding.t list)) list;
  exports : (Rule.t * (Ctx.t -> Unit.Export.t -> Finding.t list)) list;
  attributes : (Rule.t * (Ctx.t -> Parsetree.attribute -> Finding.t list)) list;
  attr_names : string list option;
      (** The union of the attribute rules' declared interests
          ([Rule.attribute ?names]); [None] when any selected attribute rule
          declared none — the parse demand gate in [analyze]. *)
  sources : (Rule.t * (Ctx.t -> Source.t -> Finding.t list)) list;
}

(* [List.fold_right] keeps each field in [rules] order without a reversal
   pass; the match is exhaustive so a new rule kind fails to compile here
   instead of silently not dispatching. *)
let index_kinds ~first_sets rules =
  let by_head = Array.make First.count [] in
  List.fold_right
    (fun r k ->
      match Rule.callback r with
      | Rule.Expr (first, f) ->
          for i = 0 to First.count - 1 do
            if (not first_sets) || First.mem i first then
              by_head.(i) <- (r, f) :: by_head.(i)
          done;
          { k with exprs = (r, f) :: k.exprs }
      | Rule.Pattern f -> { k with patterns = (r, f) :: k.patterns }
      | Rule.Binding f -> { k with bindings = (r, f) :: k.bindings }
      | Rule.Type_decl f -> { k with type_decls = (r, f) :: k.type_decls }
      | Rule.Let_group f ->
          {
            k with
            let_groups =
              (r, fun u (loc, rf, vbs) -> f u ~loc rf vbs) :: k.let_groups;
          }
      | Rule.Module_binding f ->
          { k with module_bindings = (r, f) :: k.module_bindings }
      | Rule.Export f -> { k with exports = (r, f) :: k.exports }
      | Rule.Attribute (names, f) ->
          {
            k with
            attributes = (r, f) :: k.attributes;
            attr_names =
              (match (k.attr_names, names) with
              | Some acc, Some ns -> Some (List.rev_append ns acc)
              | None, _ | _, None -> None);
          }
      | Rule.Source f ->
          { k with sources = (r, fun _ src -> f src) :: k.sources }
      | Rule.Project _ ->
          (* No per-node dispatch: [collect] runs once per admitted unit in
             [run]'s roster loop, [report] once at assembly. *)
          k)
    rules
    {
      exprs = [];
      by_head;
      patterns = [];
      bindings = [];
      type_decls = [];
      let_groups = [];
      module_bindings = [];
      exports = [];
      attributes = [];
      attr_names = Some [];
      sources = [];
    }

(* [contains_sub s sub ~anchor] is [true] iff [sub] occurs in [s] — the
   demand gates' byte scan. Candidate positions come from
   [String.index_from_opt] on [sub.[anchor]] (memchr, so the whole-file scan
   runs at C speed between hits) — pick the needle's rarest byte. The
   ["[@"]/["litany"] conjunction in [analyze] must stay equivalent to
   [Suppress.spelled]. *)
let contains_sub s sub ~anchor =
  let n = String.length s and m = String.length sub in
  let c = sub.[anchor] in
  let rec eq i j = j = m || (s.[i + j] = sub.[j] && eq i (j + 1)) in
  let rec at i =
    (* [i] is the next candidate position of the anchor byte. *)
    if i >= n then false
    else
      match String.index_from_opt s i c with
      | None -> false
      | Some j ->
          let start = j - anchor in
          (start >= 0 && start + m <= n && eq start 0) || at (j + 1)
  in
  at anchor

(* [inline_regions text] is the byte spans [(start, stop)] of [text]'s
   committed ppx output: each runs from a [[@@deriving_inline] attribute to
   the first end marker after it — [[@@@end]] or one of the spellings
   ppxlib's code matcher also accepts. The code between is what the ppx
   generates, checked in so the source builds without it; the ppx only
   compares it against its own output, so a finding there is a finding
   against the generator. An opener without an end marker spans nothing.
   Lexical, like the generated-unit marker scan: a quoted marker pair in a
   string literal classifies too. *)
let inline_regions text =
  let opener = "[@@deriving_inline"
  and closers =
    [
      "[@@@end]";
      "[@@@deriving.end]";
      "[@@@inline.end]";
      "[@@@ppxlib.inline.end]";
    ]
  in
  let rec find sub i =
    let n = String.length text and m = String.length sub in
    if i + m > n then None
    else
      match String.index_from_opt text i sub.[0] with
      | None -> None
      | Some j ->
          if j + m <= n && String.equal (String.sub text j m) sub then Some j
          else find sub (j + 1)
  in
  let rec from i acc =
    match find opener i with
    | None -> List.rev acc
    | Some start -> (
        let stop =
          List.fold_left
            (fun best c ->
              match find c start with
              | Some j
                when Option.fold ~none:true ~some:(fun (b, _) -> j < b) best ->
                  Some (j, j + String.length c)
              | _ -> best)
            None closers
        in
        match stop with
        | None -> List.rev acc
        | Some (_, stop) -> from stop ((start, stop) :: acc))
  in
  if contains_sub text opener ~anchor:1 then from 0 [] else []

(* {1 Suppression}

   The audit rules are engine-owned: no catalog rule may take their names,
   and no directive can suppress their findings. Directive rule names
   resolve against the run's [catalog] (canonical names and tombstone
   aliases); the per-name status decides whether matching and the
   gated audits are live for it. *)

let audit_allow = "unused-allow"
let audit_rules = [ audit_allow ]
let engine_owned n = String.equal n audit_allow

type rule_status =
  | Runs  (** Selected and locally dispatched: matching and audits live. *)
  | Text  (** Selected text rule: never attribute-suppressible. *)
  | Project
      (** Known project rule, selected or not: project findings answer to
          configuration only in this release, so the directive is inert — but
          named in a per-unit note, never silently swallowed (ALT-PROJ-06). *)
  | Off  (** Known local rule not running per-unit: unselected. *)

type resolution =
  | Engine_owned
  | Unknown of string option  (** The did-you-mean hint, if any. *)
  | Known of { canonical : string; alias : bool; status : rule_status }

type suppress_ctx = { resolve : string -> resolution }

let suppress_ctx ~catalog ~rules =
  let status : (string, rule_status) Hashtbl.t = Hashtbl.create 16 in
  List.iter
    (fun r ->
      let s =
        if Rule.is_project r then Project
        else match Rule.callback r with Rule.Source _ -> Text | _ -> Runs
      in
      Hashtbl.replace status (Rule.name r) s)
    rules;
  (* Catalog rules outside [rules] are known-but-not-run: [Off], their
     audits withheld — except text rules, whose directives can never match
     under any selection (text findings are config-suppressed only). That is a
     syntactic fact, not an absence claim, so they audit from the catalog
     even unselected. *)
  List.iter
    (fun r ->
      let n = Rule.name r in
      if not (Hashtbl.mem status n) then
        Hashtbl.replace status n
          (if Rule.is_project r then Project
           else match Rule.callback r with Rule.Source _ -> Text | _ -> Off))
    catalog;
  (* Written name -> (canonical, alias). Canonical names are registered
     before aliases so a name that is both stays a rule, not an alias. *)
  let names : (string, string * bool) Hashtbl.t = Hashtbl.create 32 in
  let universe = catalog @ rules in
  List.iter
    (fun r ->
      let n = Rule.name r in
      if not (Hashtbl.mem names n) then Hashtbl.add names n (n, false))
    universe;
  List.iter
    (fun r ->
      List.iter
        (fun a ->
          if not (Hashtbl.mem names a) then
            Hashtbl.add names a (Rule.name r, true))
        (Rule.renamed_from r))
    universe;
  let vocabulary =
    List.sort_uniq String.compare
      (Hashtbl.fold (fun n _ acc -> n :: acc) names [])
  in
  let resolve written =
    if engine_owned written then Engine_owned
    else
      match Hashtbl.find_opt names written with
      | Some (canonical, alias) ->
          let s =
            Option.value (Hashtbl.find_opt status canonical) ~default:Off
          in
          Known { canonical; alias; status = s }
      | None -> Unknown (Rule.suggest ~candidates:vocabulary written)
  in
  { resolve }

(* {1 Per-unit analysis} *)

(* The dispatch lane an emission arrived from — the emit contract's checks
   are lane-indexed. [Typed] findings corroborate against the pre-PPX parse;
   [Untyped] (parsed, attribute, and source dispatch over the editable
   source) skip corroboration — those substrates are pre-PPX by
   construction; [Intf] (source rules over the paired interface source)
   answers to the interface file instead: ownership
   is its exact path, consistency its line index, and the path needs no
   rewrite — the rule built the location from the interface source itself. *)
type lane = Typed | Untyped | Intf

type unit_result = {
  kept : (Rule.t * bool * Finding.t) list;
      (** (rule, offset-consistent, finding), emission order — the bool is the
          emit contract's consistency verdict, carried so suppression never
          matches the offsets the contract distrusts. *)
  unit_suppressed : (string * string * Finding.t) list;
      (** (rule, reason, finding), emission order. *)
  unit_audits : (string * Finding.t) list;
      (** (audit rule, finding), attribute order. *)
  unit_notes : string list;  (** Deduplicated, attribute order. *)
  unit_dropped : int;
  unit_degraded : bool;
      (** The parse substrate was demanded and the source does not parse. *)
  unit_failures : (string * string) list;  (** (rule, message), sorted. *)
}

(* {1 Fix proof}

   A piece fix becomes text here, while the callback's context still
   stands: each name is spelled in the typing environment of the innermost
   expression enclosing the place it is written, found from the nearest
   enclosing node that contains that place down through its subtree (a
   pruned search: only expressions containing the place are entered). *)

let node_loc : Ctx.Node.t -> Location.t = function
  | Expression e -> e.exp_loc
  | Pattern p -> p.pat_loc
  | Case c ->
      {
        c.c_lhs.pat_loc with
        Location.loc_end = c.c_rhs.exp_loc.Location.loc_end;
      }
  | Value_binding vb -> vb.vb_loc
  | Binding_op op -> op.bop_loc
  | Structure_item si -> si.str_loc
  | Module_binding mb -> mb.mb_loc
  | Module_expr me -> me.mod_loc
  | Class_expr ce -> ce.cl_loc
  | Class_field cf -> cf.cf_loc

let encloses (l : Location.t) ~start ~stop =
  l.loc_start.pos_cnum <= start && stop <= l.loc_end.pos_cnum

let env_at u ancestors ~start ~stop =
  let best = ref None and depth = ref 0 in
  let default = Tast_iterator.default_iterator in
  let it =
    {
      default with
      Tast_iterator.expr =
        (fun sub (e : Typedtree.expression) ->
          if encloses e.exp_loc ~start ~stop then begin
            incr depth;
            (match !best with
            | Some (d, _) when d >= !depth -> ()
            | _ -> best := Some (!depth, e.exp_env));
            default.expr sub e;
            decr depth
          end);
    }
  in
  (match
     List.find_opt (fun n -> encloses (node_loc n) ~start ~stop) ancestors
   with
  | Some (Expression e) -> it.expr it e
  | Some (Pattern p) -> it.pat it p
  | Some (Case c) -> it.case it c
  | Some (Value_binding vb) -> it.value_binding it vb
  | Some (Binding_op op) -> it.binding_op it op
  | Some (Structure_item si) -> it.structure_item it si
  | Some (Module_binding mb) -> it.module_binding it mb
  | Some (Module_expr me) -> it.module_expr it me
  | Some (Class_expr ce) -> it.class_expr it ce
  | Some (Class_field cf) -> it.class_field it cf
  | None -> it.structure it (Unit.implementation u));
  Option.map snd !best

(* [prove u ancestors fx] is [fx] as text, or [None] when a piece does not
   prove. A name's place is the bytes between its neighbouring [src]
   pieces (the replaced span's ends past the first and last). *)
let prove u ancestors fx =
  match Fix.pieces fx with
  | None -> Some fx
  | Some (loc, pieces) -> (
      let cnum (p : Lexing.position) = p.pos_cnum in
      let ends = function
        | Fix.Src l -> Some (cnum l.loc_start, cnum l.loc_end)
        | Fix.Name _ | Fix.Tok _ -> None
      in
      let pieces = Array.of_list pieces in
      let n = Array.length pieces in
      let place i =
        let rec back j =
          if j < 0 then cnum loc.loc_start
          else match ends pieces.(j) with Some (_, e) -> e | None -> back (j - 1)
        in
        let rec ahead j =
          if j >= n then cnum loc.loc_end
          else match ends pieces.(j) with Some (s, _) -> s | None -> ahead (j + 1)
        in
        (back (i - 1), ahead (i + 1))
      in
      let text i = function
        | Fix.Tok t -> Some t
        | Fix.Src l ->
            if cnum l.loc_start = cnum l.loc_end && not l.loc_ghost then Some ""
            else Unit.slice u l
        | Fix.Name name ->
            let start, stop = place i in
            if stop < start then None
            else
              Option.bind (env_at u ancestors ~start ~stop) (fun env ->
                  Unit.spell u env name)
      in
      let rec render i acc =
        if i >= n then Some (String.concat "" (List.rev acc))
        else
          match text i pieces.(i) with
          | None -> None
          | Some t -> render (i + 1) (t :: acc)
      in
      match render 0 [] with
      | None -> None
      | Some text ->
          let replaced_nothing = cnum loc.loc_start = cnum loc.loc_end in
          if replaced_nothing || Unit.keeps_comments u loc text then
            Some (Fix.proven fx text)
          else None
      | exception Invalid_argument _ -> None)

let analyze ~kinds ~suppress u =
  (* Rule failure isolation: the first exception (or promise violation) of a
     rule on this unit records the failure, stops further dispatch of that
     rule here, and discards its findings on this unit. *)
  let failed : (string, string) Hashtbl.t = Hashtbl.create 4 in
  let fail rule msg =
    let n = Rule.name rule in
    if not (Hashtbl.mem failed n) then Hashtbl.add failed n msg
  in
  let emissions = ref [] in
  (* The context every callback receives: one per unit, moved along the
     typed walk below ([Ctx.frame], [Ctx.item]) and back at the root when
     the export, attribute and source kinds dispatch. *)
  let ctx = Ctx.v u in
  (* A finding's piece fix, proven at the callback's context (see [prove]);
     one that does not prove is dropped and the finding stands. A [Never]
     rule's fix is left for the promise pass below, which fails the rule
     whether or not the fix would prove. *)
  let proven rule ~lane f =
    match Finding.fix f with
    | Some fx when Option.is_some (Fix.pieces fx) && not (breaks_promise rule f)
      ->
        let fix =
          match lane with
          | Intf -> None
          | Typed | Untyped -> prove u (Ctx.ancestors ctx) fx
        in
        Finding.v ?fix ?hint:(Finding.hint f) ~loc:(Finding.loc f)
          (Finding.message f)
    | Some _ | None -> f
  in
  (* Recursive rather than [List.iter] so per node no closure is built, and
     the empty [failed] table — every healthy unit — short-circuits before
     hashing any rule name. A callback that returns findings has each one
     carry its [anchor] ([Head]): the node and the frame it was dispatched
     at, so the emit contract can learn the head of the node the finding
     stands on. Built only then, so a node without a finding pays nothing. *)
  let rec dispatch_all :
      'a.
      lane:lane ->
      anchor:'a Head.anchor ->
      (Rule.t * (Ctx.t -> 'a -> Finding.t list)) list ->
      'a ->
      unit =
   fun ~lane ~anchor rules node ->
    match rules with
    | [] -> ()
    | (rule, cb) :: rest ->
        (if
           Hashtbl.length failed = 0
           || not (Hashtbl.mem failed (Rule.name rule))
         then
           match cb ctx node with
           | [] -> ()
           | fs ->
               let frame = Ctx.frame ctx in
               let head ~start ~stop = anchor node frame ~start ~stop in
               List.iter
                 (fun f ->
                   emissions :=
                     (rule, lane, head, proven rule ~lane f) :: !emissions)
                 fs
           | exception e -> fail rule (Printexc.to_string e));
        dispatch_all ~lane ~anchor rest node
  in
  (* The parse and text lanes have no typed node to anchor at. *)
  let untyped _ _ ~start:_ ~stop:_ = None in
  (* One [Tast_iterator] traversal for every typed kind; skipped entirely
     when no typed rule is selected. The declaration-side kinds
     ([type_decl]/[let_group]/[module_binding]) ride this same pass behind
     non-empty-kind gates — no second traversal exists. Structure-level
     groups dispatch from the [structure] hook (each structure's own
     [str_items]), not [structure_item]: a [let module] or [type … in]
     embeds a bare [structure_item] in expression position
     ([Texp_struct_item]), and reading [str_items] keeps such items off
     the structure-level dispatch without a context flag. [Tstr_recmodule]
     in expression position stays excluded exactly as at structure
     level. *)
  if
    kinds.exprs <> [] || kinds.patterns <> [] || kinds.bindings <> []
    || kinds.type_decls <> [] || kinds.let_groups <> []
    || kinds.module_bindings <> []
  then begin
    let default = Tast_iterator.default_iterator in
    (* [Module_binding.position]'s Toplevel/Nested split: structural, O(1)
       — [at_root] is [true] only while the walk is among the root
       structure's own items; flipped off on entering any module
       expression (functor bodies included) or class body, restored on
       the way out. *)
    let at_root = ref true in
    let nested walk sub node =
      let saved = !at_root in
      at_root := false;
      walk sub node;
      at_root := saved
    in
    let decl_kinds =
      kinds.type_decls <> [] || kinds.let_groups <> []
      || kinds.module_bindings <> []
    in
    (* The ancestor stack: each hook below conses its node onto the
       context's frame before walking the node's children and puts the
       frame back after — one block per node, nothing else. A node's own
       callbacks run before the cons, so they see their enclosing nodes,
       not themselves. *)
    let up () = Ctx.frame ctx in
    let back frame = Ctx.set_frame ctx frame in
    (* [structure_level frame] is [true] iff only structure items, module
       bindings and module expressions lie between the root and [frame]:
       a value binding of such an item is an [item] ([Ctx.item]). *)
    let rec structure_level : Ctx.frame -> bool = function
      | Ctx.Root -> true
      | Ctx.Structure_item (_, f)
      | Ctx.Module_binding (_, f)
      | Ctx.Module_expr (_, f) ->
          structure_level f
      | _ -> false
    in
    let iterator =
      {
        default with
        Tast_iterator.expr =
          (fun sub e ->
            dispatch_all ~lane:Typed ~anchor:Head.expression
              kinds.by_head.(First.index e)
              e;
            (if kinds.let_groups <> [] then
               match e.exp_desc with
               | Typedtree.Texp_let (rf, vbs, _) ->
                   dispatch_all ~lane:Typed ~anchor:Head.let_expression
                     kinds.let_groups (e.exp_loc, rf, vbs)
               | _ -> ());
            (if kinds.module_bindings <> [] then
               match e.exp_desc with
               | Typedtree.Texp_struct_item
                   ({ str_desc = Typedtree.Tstr_module mb; _ }, _) ->
                   dispatch_all ~lane:Typed ~anchor:Head.module_binding
                     kinds.module_bindings
                     (Rule.Module_binding.v ~id:mb.Typedtree.mb_id
                        ~name_loc:mb.Typedtree.mb_name.Location.loc
                        ~loc:e.exp_loc ~position:Rule.Module_binding.Local)
               | _ -> ());
            (if kinds.type_decls <> [] then
               (* An expression-local [type … in e] group dispatches as
                  an ordinary [type_decl] group. *)
               match e.exp_desc with
               | Typedtree.Texp_struct_item
                   ({ str_desc = Typedtree.Tstr_type (_, ds); _ }, _) ->
                   dispatch_all ~lane:Typed ~anchor:Head.type_declarations
                     kinds.type_decls ds
               | _ -> ());
            let f = up () in
            back (Ctx.Expression (e, f));
            default.expr sub e;
            back f);
        pat =
          (fun (type k) sub (p : k Typedtree.general_pattern) ->
            (match Typedtree.classify_pattern p with
            | Typedtree.Value ->
                dispatch_all ~lane:Typed ~anchor:Head.pattern kinds.patterns p
            | Typedtree.Computation -> ());
            let f = up () in
            back (Ctx.Pattern (p, f));
            default.pat sub p;
            back f);
        case =
          (fun (type k) sub (c : k Typedtree.case) ->
            let f = up () in
            back (Ctx.Case (c, f));
            default.case sub c;
            back f);
        value_binding =
          (fun sub vb ->
            let f = up () and item = Ctx.item ctx in
            (match f with
            | Ctx.Structure_item ({ str_desc = Typedtree.Tstr_value _; _ }, f')
              when Option.is_none item && structure_level f' ->
                Ctx.set_item ctx (Some vb)
            | _ -> ());
            dispatch_all ~lane:Typed ~anchor:Head.value_binding kinds.bindings
              vb;
            back (Ctx.Value_binding (vb, f));
            default.value_binding sub vb;
            back f;
            Ctx.set_item ctx item);
        binding_op =
          (fun sub op ->
            let f = up () in
            back (Ctx.Binding_op (op, f));
            default.binding_op sub op;
            back f);
        structure =
          (fun sub s ->
            (if decl_kinds then
               let toplevel = !at_root in
               List.iter
                 (fun (item : Typedtree.structure_item) ->
                   match item.str_desc with
                   | Typedtree.Tstr_type (_, ds) when kinds.type_decls <> [] ->
                       dispatch_all ~lane:Typed ~anchor:Head.type_declarations
                         kinds.type_decls ds
                   | Typedtree.Tstr_value (rf, vbs) when kinds.let_groups <> []
                     ->
                       dispatch_all ~lane:Typed ~anchor:Head.let_item
                         kinds.let_groups (item.str_loc, rf, vbs)
                   | Typedtree.Tstr_module mb when kinds.module_bindings <> []
                     ->
                       (* [Tstr_recmodule] is deliberately not dispatched:
                          self- and cross-references are its point. *)
                       dispatch_all ~lane:Typed ~anchor:Head.module_binding
                         kinds.module_bindings
                         (Rule.Module_binding.v ~id:mb.Typedtree.mb_id
                            ~name_loc:mb.Typedtree.mb_name.Location.loc
                            ~loc:mb.Typedtree.mb_loc
                            ~position:
                              (if toplevel then Rule.Module_binding.Toplevel
                               else Rule.Module_binding.Nested))
                   | _ -> ())
                 s.Typedtree.str_items);
            default.structure sub s);
        structure_item =
          (fun sub item ->
            let f = up () in
            back (Ctx.Structure_item (item, f));
            default.structure_item sub item;
            back f);
        module_binding =
          (fun sub mb ->
            let f = up () in
            back (Ctx.Module_binding (mb, f));
            default.module_binding sub mb;
            back f);
        module_expr =
          (fun sub me ->
            let f = up () in
            back (Ctx.Module_expr (me, f));
            nested default.module_expr sub me;
            back f);
        class_expr =
          (fun sub ce ->
            let f = up () in
            back (Ctx.Class_expr (ce, f));
            nested default.class_expr sub ce;
            back f);
        class_field =
          (fun sub cf ->
            let f = up () in
            back (Ctx.Class_field (cf, f));
            default.class_field sub cf;
            back f);
      }
    in
    iterator.structure iterator (Unit.implementation u)
  end;
  (* The export index walk: one dispatch per row of [Unit.exports],
     in signature order, after the typed traversal. Gated on the kind so a
     run without export rules never demands the index (and never pays an
     interface decode); findings answer to the Typed lane's full emit
     contract — export rules anchor in the editable source like every
     typed rule. *)
  if kinds.exports <> [] then
    List.iter
      (fun x -> dispatch_all ~lane:Typed ~anchor:Head.export kinds.exports x)
      (Unit.exports u);
  (* The parse substrate is demand-gated: touched only when an attribute
     rule is selected, or a typed finding needs corroborating. A demand
     that finds no parse marks the unit degraded. When every attribute
     rule declares its names ([Rule.attribute ?names]) the demand
     narrows to sources that can hold one — an explicitly written
     attribute spells ["[@"] and its name literally, so the byte scan is
     exact for written attributes; no scan hit means no demand, no
     dispatch, and no degradation note. *)
  let parse_demand_failed = ref false in
  let demand_parse () =
    match Unit.parsetree u with
    | Some tree -> Some tree
    | None ->
        parse_demand_failed := true;
        None
  in
  (* One ["[@"] scan feeds both demand gates: the attribute rules' name
     gate here and the suppression scan below. *)
  let text = Source.contents (Unit.source u) in
  let has_attr = contains_sub text "[@" ~anchor:1 in
  let parse_wanted =
    kinds.attributes <> []
    &&
    match kinds.attr_names with
    | None -> true
    | Some names ->
        has_attr && List.exists (fun nm -> contains_sub text nm ~anchor:0) names
  in
  if parse_wanted then
    begin match demand_parse () with
    | None -> ()
    | Some tree ->
        let default = Ast_iterator.default_iterator in
        let iterator =
          {
            default with
            Ast_iterator.attribute =
              (fun sub a ->
                dispatch_all ~lane:Untyped ~anchor:untyped kinds.attributes a;
                default.attribute sub a);
          }
        in
        iterator.structure iterator tree
    end;
  dispatch_all ~lane:Untyped ~anchor:untyped kinds.sources (Unit.source u);
  (* The interface text lane: source rules run
     over the unit's paired interface source too, so a companion [.mli] is
     text-linted exactly as an interface-only unit's would be. Findings
     anchor in the interface file; nothing else — the parse, the typedtree,
     attribute suppression — derives from it. *)
  (match Unit.interface_source u with
  | Some isrc -> dispatch_all ~lane:Intf ~anchor:untyped kinds.sources isrc
  | None -> ());
  let emissions = List.rev !emissions in
  (* Promise pass first: a violation anywhere fails the rule on the whole
     unit, discarding its other findings here too. *)
  List.iter
    (fun (rule, _, _, f) ->
      if (not (Hashtbl.mem failed (Rule.name rule))) && breaks_promise rule f
      then fail rule "returned a fix but its meta promises Never")
    emissions;
  (* The emit contract. *)
  let src = Unit.source u in
  let upath = Unit.path u in
  let unit_base = Filename.basename upath in
  let anchor_base = Filename.basename (Unit.Witness.anchor (Unit.witness u)) in
  (* Ownership (b): compiler-recorded names are compared as strings against
     the unit's own names — the editable source or the witness anchor (the
     file the compiler actually read) — by basename, exactly as admission
     compares recorded source names; they are never resolved as paths. *)
  let owned_name fname =
    let b = Filename.basename fname in
    String.equal b unit_base || String.equal b anchor_base
  in
  let owned (l : Location.t) =
    owned_name l.loc_start.pos_fname && owned_name l.loc_end.pos_fname
  in
  let consistent (l : Location.t) =
    Source.consistent src l.loc_start
    && Source.consistent src l.loc_end
    && l.loc_start.pos_cnum <= l.loc_end.pos_cnum
  in
  let rewrite_pos (p : Lexing.position) = { p with pos_fname = upath } in
  let rewrite_loc (l : Location.t) =
    {
      l with
      loc_start = rewrite_pos l.loc_start;
      loc_end = rewrite_pos l.loc_end;
    }
  in
  let heads =
    lazy
      (match demand_parse () with
      | None -> None
      | Some tree -> Some (Head.table tree))
  in
  (* Corroboration (d) gates typed findings only: parse and text substrates
     are pre-PPX by construction, so nothing there can be PPX-fabricated. A
     typed finding stands on a node the user wrote when the parse has, at its
     span, a node whose head types to that node's ([Head]); a finding whose
     span is no node of what its callback was given, or of what encloses it,
     stands on nothing. Offset-inconsistent findings skip it — their offsets
     are exactly what cannot be trusted — and are kept line-anchored per
     (c). *)
  let corroborated ~typed cons head (l : Location.t) =
    (not typed) || (not cons)
    ||
    match Lazy.force heads with
    | None -> true (* waived: the unit is marked degraded *)
    | Some tbl -> (
        let start = l.loc_start.pos_cnum and stop = l.loc_end.pos_cnum in
        match head ~start ~stop with
        | None -> false
        | Some h -> Head.corresponds tbl ~start ~stop h)
  in
  (* The interface lane's own checks: ownership is the interface source's
     exact path — the rule built the location from [Source.location]
     on it, so basename comparison would be looser than the truth — and
     consistency is its line index. *)
  let intf_owned, intf_consistent =
    match Unit.interface_source u with
    | None -> ((fun (_ : Location.t) -> false), fun (_ : Location.t) -> false)
    | Some isrc ->
        let ipath = Source.path isrc in
        ( (fun (l : Location.t) ->
            String.equal l.loc_start.pos_fname ipath
            && String.equal l.loc_end.pos_fname ipath),
          fun (l : Location.t) ->
            Source.consistent isrc l.loc_start
            && Source.consistent isrc l.loc_end
            && l.loc_start.pos_cnum <= l.loc_end.pos_cnum )
  in
  (* Committed ppx output (e): a finding starting inside a
     [[@@deriving_inline] … [@@@end]] region of the file it anchors in is
     dropped — that code is the generator's, regenerated on promotion. Only
     consistent offsets are tested: they are the bytes the scan read. *)
  let unit_regions = lazy (inline_regions text)
  and intf_regions =
    lazy
      (match Unit.interface_source u with
      | None -> []
      | Some isrc -> inline_regions (Source.contents isrc))
  in
  let inline_generated ~lane cons (l : Location.t) =
    cons
    &&
    let regions =
      Lazy.force (match lane with Intf -> intf_regions | _ -> unit_regions)
    in
    let p = l.loc_start.pos_cnum in
    List.exists (fun (start, stop) -> start <= p && p < stop) regions
  in
  let seen = Hashtbl.create 32 in
  let kept = ref [] in
  let dropped = ref 0 in
  List.iter
    (fun (rule, lane, head, f) ->
      if not (Hashtbl.mem failed (Rule.name rule)) then begin
        let typed = lane = Typed in
        let loc = Finding.loc f in
        let cons =
          match lane with Intf -> intf_consistent loc | _ -> consistent loc
        in
        let owned_here =
          match lane with Intf -> intf_owned loc | _ -> owned loc
        in
        (* The drop conditions, in contract order — [||] preserves the
           short-circuit, so [corroborated] is unreached for ghost or
           unowned findings. ([consistent] is a pure, guarded lookup, safe
           on any position.) *)
        if
          loc.Location.loc_ghost || (not owned_here)
          || (not (corroborated ~typed cons head loc))
          || inline_generated ~lane cons loc
        then incr dropped
        else begin
          let fix =
            match Finding.fix f with
            | None -> None
            | Some fx ->
                (* Line-anchored findings lose their fixes, as do typed
                   findings whose corroboration was waived — their spans
                   count preprocessed bytes and must never reach an
                   applier; preprocessed units earn no [Safe]. The
                   interface lane skips the preprocessed downgrade: the
                   interface source is read directly, never through a
                   preprocessor, so its offsets are its own bytes. *)
                if (not cons) || (typed && Option.is_none (Lazy.force heads))
                then None
                else if
                  lane <> Intf && Unit.preprocessed u
                  && Fix.applicability fx = Fix.Safe
                then Some (Fix.downgrade fx)
                else Some fx
          in
          (* No rewrite on the interface lane: the location's path is the
             adapter-supplied interface path already. *)
          let loc' = match lane with Intf -> loc | _ -> rewrite_loc loc in
          let f' =
            Finding.v ?fix ?hint:(Finding.hint f) ~loc:loc' (Finding.message f)
          in
          let key = (Rule.name rule, Finding.loc f', Finding.message f') in
          if not (Hashtbl.mem seen key) then begin
            Hashtbl.add seen key ();
            kept := (rule, cons, f') :: !kept
          end
        end
      end)
    emissions;
  let kept = List.rev !kept in
  (* Suppression: filter the kept findings through the unit's attribute
     directives, then audit the directives. The policy is demanded only when
     the source can spell a directive — the byte scan is exact for written
     attributes — and shares the unit's cached parse; a positive scan on a
     non-parsing source marks the unit degraded through [demand_parse],
     exactly as a parsed-rule demand does. *)
  let policy =
    (* Equivalent to [Suppress.spelled text], sharing the ["[@"] scan
       with the attribute gate above — keep the conjunction in step with the
       definitional needles there. *)
    if not (has_attr && contains_sub text "litany" ~anchor:5) then None
    else
      match demand_parse () with
      | None -> None
      | Some tree ->
          Some (Suppress.of_structure ~source_length:(Source.length src) tree)
  in
  let kept, unit_suppressed, unit_audits, unit_notes =
    match policy with
    | None -> (kept, [], [], [])
    | Some p ->
        let module D = Suppress.Directive in
        (* The consumption ledger: (directive, rule name, finding) per hidden
           finding, reversed emission order. The audit loop's "was [d] used?"
           and the report's [suppressed] channel are both projections of it;
           identity rides on [D.span], unique per attribute. *)
        let hidden = ref [] in
        let kept =
          List.filter
            (fun (rule, cons, f) ->
              let loc = Finding.loc f in
              let start = loc.Location.loc_start.pos_cnum
              and stop = loc.Location.loc_end.pos_cnum in
              (* An offset-inconsistent finding renders by its line and must
                 match by nothing: its offsets count preprocessed bytes —
                 exactly what the emit contract distrusts — so it is
                 unmatchable like a negative span; a covering directive then
                 audits as unused, visibly, instead of silently claiming a
                 finding it may not cover. *)
              if (not cons) || start < 0 || stop < start then true
              else
                let rname = Rule.name rule in
                (* A source rule resolves to [Text] and a project rule to
                   [Project], never [Runs], so [matches] refuses every
                   directive naming one — their findings are suppressed by
                   config only, encoded once in [rule_status]. *)
                let matches written =
                  match suppress.resolve written with
                  | Known { canonical; status = Runs; _ } ->
                      String.equal canonical rname
                  | Engine_owned | Unknown _ | Known _ -> false
                in
                let fspan = Span.v ~start ~stop in
                match Suppress.covering p ~rule:matches fspan with
                | None -> true
                | Some d ->
                    hidden := (d, rname, f) :: !hidden;
                    false)
            kept
        in
        let consumed d =
          List.exists
            (fun (d', _, _) -> Span.equal (D.span d') (D.span d))
            !hidden
        in
        let audits = ref [] and notes = ref [] in
        let audit_at ?fix name span msg =
          match Source.location src span with
          | None -> () (* a policy span is always in bounds *)
          | Some loc -> audits := (name, Finding.v ?fix ~loc msg) :: !audits
        in
        (* The deletion fix on [unused-allow]: remove the
           stale attribute (widened over adjacent blanks — whole line when it
           owns one). Directive spans come from the pre-PPX parse of the
           editable source, so the coordinates are editable-source bytes even
           in preprocessed units. Unsafe: an allow that matches nothing may
           name a rule that regressed, and [--fix] alone must not erase the
           acceptance with it. *)
        let deletion_fix d =
          Fix.v Fix.Unsafe ~title:"delete the unused allow"
            [ { Fix.span = D.deletion ~source:text d; text = "" } ]
        in
        List.iter
          (fun d ->
            match suppress.resolve (D.rule d) with
            | Engine_owned ->
                audit_at audit_allow (D.span d)
                  (Printf.sprintf "%S is engine-owned and cannot be suppressed"
                     (D.rule d))
            | Unknown hint ->
                let hint =
                  match hint with
                  | Some c -> Printf.sprintf " (did you mean %S?)" c
                  | None -> ""
                in
                audit_at audit_allow (D.span d)
                  (Printf.sprintf "unknown rule %S%s" (D.rule d) hint)
            | Known { canonical; alias; status } -> (
                if alias then
                  notes :=
                    Printf.sprintf
                      "suppression attribute names %S; the rule is now %S \
                       \xe2\x80\x94 update the attribute"
                      (D.rule d) canonical
                    :: !notes;
                match status with
                | Text ->
                    audit_at audit_allow (D.span d)
                      (Printf.sprintf
                         "text rule %S is not attribute-suppressible" canonical)
                | Project when String.equal canonical "dead-code" ->
                    (* Not inert: the dead-code collector reads an allow for
                       [dead-code] on a declaration as a root of its
                       reachability (RFC 0002, section 8). *)
                    ()
                | Project ->
                    (* ALT-PROJ-06 minimum: the directive is inert — project
                       findings never answer to attributes in this release —
                       and its audit is withheld (the rule did not run
                       per-unit), but the silence is named, never swallowed. *)
                    notes :=
                      Printf.sprintf
                        "directive names project rule %S; project findings \
                         answer to configuration only in this release"
                        canonical
                      :: !notes
                | Off -> () (* the rule did not run here: audit withheld *)
                | Runs ->
                    if Hashtbl.mem failed canonical || consumed d then ()
                    else
                      audit_at ~fix:(deletion_fix d) audit_allow (D.span d)
                        (Printf.sprintf "allow %S matched no finding"
                           canonical)))
          (Suppress.directives p);
        List.iter
          (fun m ->
            audit_at audit_allow
              (Suppress.Malformed.span m)
              (Suppress.Malformed.message m))
          (Suppress.malformed p);
        let dedup xs =
          List.rev
            (List.fold_left
               (fun acc x -> if List.mem x acc then acc else x :: acc)
               [] xs)
        in
        let claimed = List.rev !hidden in
        ( kept,
          List.map
            (fun (d, rname, f) -> (rname, D.reason d, f))
            claimed,
          List.rev !audits,
          dedup (List.rev !notes) )
  in
  (* The paired interface: no directive there matches a finding, but a
     malformed or retired [litany.] attribute is reported where it is
     written, anchored in the interface source. The cmti is decoded only
     when the interface source can spell one. *)
  let intf_audits =
    match Unit.interface_source u with
    | Some isrc when Suppress.spelled (Source.contents isrc) -> (
        match Unit.interface u with
        | None -> []
        | Some sg ->
            List.filter_map
              (fun m ->
                Option.map
                  (fun loc ->
                    (audit_allow, Finding.v ~loc (Suppress.Malformed.message m)))
                  (Source.location isrc (Suppress.Malformed.span m)))
              (Suppress.interface_malformed sg))
    | _ -> []
  in
  {
    kept;
    unit_suppressed;
    unit_audits = unit_audits @ intf_audits;
    unit_notes;
    unit_dropped = !dropped;
    unit_degraded = !parse_demand_failed;
    unit_failures =
      List.sort compare (Hashtbl.fold (fun r m acc -> (r, m) :: acc) failed []);
  }

(* {1 Per-unit payloads}

   One admitted unit's whole contribution to a report, as data: the
   [Report.contribution] row [run]'s assembly consumes for the unit,
   whichever way it was produced — fresh analysis, a cache hit, or a worker
   shard's wire. Assembly stores only this record, so a replayed unit is
   byte-identical to a recomputed one by construction, which is the entire
   warm-vs-cold and [-j N]-vs-[-j 1] determinism argument.

   The encoding is Marshal behind a version line. Marshal is safe for both
   consumers by their own contracts: a cache key includes the binary digest
   (a different binary never loads another binary's entries), and a worker
   shard is a fork of the very same binary image. A payload that fails to
   decode is a miss, never an error.

   v3: the contribution ledger — the payload is the report's per-unit row,
   promoted unchanged into assembly, with [unit_name] (the ambiguity
   tabulation must work on replay), claim-typed degradations, kind-typed
   suppressions, and project facts as per-fact Marshal frames (bytes at the
   seam). v4: the row records the unit's load path and the interface
   lookups it performed, so a cached row can be re-checked against the
   interfaces on disk before it replays. v5: findings carry a hint, and
   fixes are proven text. v6: suppressions lose their kind (one
   attribute). The cache key's binary digest already invalidates across the
   schema change; the version line is the same defense for any other byte
   source. *)

let payload_magic = "litany-unit-payload-v6\n"

let encode_payload (c : Report.contribution) =
  payload_magic ^ Marshal.to_string c []

let decode_payload bytes =
  let m = String.length payload_magic in
  if
    String.length bytes < m
    || not (String.equal (String.sub bytes 0 m) payload_magic)
  then None
  else
    match (Marshal.from_string bytes m : Report.contribution) with
    | c -> Some c
    | exception (Failure _ | Invalid_argument _ | End_of_file) ->
        (* What [Marshal] raises on truncated or malformed input; both
           sources are already framed (digest-verified cache entries, a
           same-image pipe), so this is defense, not a lane. *)
        None

(* Cacheable = replayable in any later run: a rule failure must stay live
   (recomputing keeps the exception honest), and a unit whose resolution
   needed an unreadable cmi must recompute so its degradation note tracks
   the still-broken state instead of a snapshot of it. Worker wires carry
   every payload regardless — same run, so replay is exact. *)
let storable (c : Report.contribution) =
  c.failures = []
  && List.for_all
       (function Report.Offsets -> true | Report.Resolution _ -> false)
       c.degradations

module Unit_cache = struct
  type t = {
    load : Roster.Entry.t -> string option;
    store : Roster.Entry.t -> string -> unit;
  }

  (* The driver-side frame check: bytes a [load] returns that fail this
     prefix test can never replay, so a driver counting cache statistics
     should count them a miss before the engine quietly recomputes. *)
  let plausible_payload bytes =
    let m = String.length payload_magic in
    String.length bytes >= m
    && String.equal (String.sub bytes 0 m) payload_magic

  let reads bytes =
    Option.map
      (fun (c : Report.contribution) -> (c.load_path, c.reads))
      (decode_payload bytes)
end

(* {1 The run} *)

let asked ?keep rules =
  let names = List.map Rule.name rules in
  match keep with
  | None -> fun _ -> true
  | Some keep -> fun path -> List.exists (fun rule -> keep ~path ~rule) names

let run ?keep ?unit_cache ?capture ?progress ?(first_sets = true) ~rules
    ~catalog ~roster ~load () =
  (match duplicate_name rules with
  | Some n -> invalid_arg ("Engine.run: duplicate rule name " ^ n)
  | None -> ());
  List.iter
    (fun r ->
      let owned n =
        if engine_owned n then
          invalid_arg ("Engine.run: rule name " ^ n ^ " is engine-owned")
      in
      owned (Rule.name r);
      List.iter owned (Rule.renamed_from r))
    (catalog @ rules);
  (* Per-path report selection: config's outer ring. Selection of
     reports, never of analysis — the unit was analyzed, its facts stand,
     and a deselected finding simply never enters the report (not counted
     dropped: dropped is the emit contract's channel). Audit findings
     answer to it like any other report — (ignore all) on a path silences
     the auditors there too. Applied in the report's derived views, so a
     stored payload is selection-neutral. *)
  let keep_given = keep in
  let keep =
    match keep with Some f -> f | None -> fun ~path:_ ~rule:_ -> true
  in
  let kinds = index_kinds ~first_sets rules in
  let suppress = suppress_ctx ~catalog ~rules in
  (* The one severity channel: render-time severity derives from the
     emitting rule's group, nothing per-finding. Names are unique in
     [rules] (refused above), so the severity a replayed row derives is the
     severity the direct path derived; a name outside the selected set
     answers [None] and its findings are dropped defensively in the view. *)
  let severity_tbl : (string, Rule.Severity.t) Hashtbl.t = Hashtbl.create 16 in
  List.iter
    (fun r ->
      Hashtbl.replace severity_tbl (Rule.name r)
        (Rule.Severity.of_group (Rule.group r)))
    rules;
  let severity_of name = Hashtbl.find_opt severity_tbl name in
  let rule_by_name = Hashtbl.create 16 in
  List.iter (fun r -> Hashtbl.replace rule_by_name (Rule.name r) r) rules;
  (* The project rules of the selected set, in [rules] order: (name, the two
     phases). [collect] runs per admitted unit in the roster loop below;
     [report] runs once at assembly, gated per rule by [Report.block_of]. *)
  let projects =
    List.filter_map
      (fun r ->
        match Rule.callback r with
        | Rule.Project { collect; report } -> Some (Rule.name r, collect, report)
        | _ -> None)
      rules
  in
  (* [collect] per admitted unit, isolated per rule like any callback: a
     raise fails that rule on that unit — and, because its universal claim
     now has a hole, blocks that rule's [report] ([Collect_failed]). Each
     fact is one Marshal frame, sealed inside [collect] by
     [Rule.project]'s constructor, so an unmarshalable fact — a
     closure, a custom block — is the same deterministic per-rule failure
     on every run, cache on or off, serial or sharded. *)
  let collect_project u =
    let failures = ref [] in
    let facts =
      List.filter_map
        (fun (name, collect, _) ->
          match collect u with
          | [] -> None
          | fs -> Some (name, fs)
          | exception e ->
              failures := (name, Printexc.to_string e) :: !failures;
              None)
        projects
    in
    (facts, List.sort compare !failures)
  in
  let rows = ref [] in
  let failures = ref [] in
  let withheld = ref [] in
  (* The one assembly path: every admitted unit's contribution enters the
     report through this function, whether freshly analyzed or replayed
     from payload bytes — replay is recompute by construction. *)
  let absorb path (c : Report.contribution) =
    rows := (path, Report.Unit c) :: !rows;
    List.iter
      (fun (rule, message) ->
        failures := { Report.rule; unit_path = path; message } :: !failures)
      c.failures
  in
  (* One entry's whole pass, so the per-entry [progress] tick below fires
     once per entry on every path — replayed, analyzed, or skipped. *)
  let pass_unit entry =
    let replayed =
      match unit_cache with
      | None -> None
      | Some c -> (
          match c.Unit_cache.load entry with
          | None -> None
          | Some bytes -> (
              match decode_payload bytes with
              | Some p -> Some (p, bytes)
              | None -> None))
    in
    match replayed with
    | Some (c, bytes) ->
        absorb c.path c;
        Option.iter (fun cap -> cap entry bytes) capture
    | None -> (
        match load entry with
        | Error (path, sk) -> rows := (path, Report.Skip sk) :: !rows
        | Ok u ->
            let c =
              match Unit.generated u with
              | Some _ as generated ->
                  (* The generated-unit gate: the unit admits, but no
                       finding may anchor in a file the user cannot
                       edit. Its facts stay in the universe — project-rule
                       [collect] runs on it — so the fact universe remains
                       complete; the classifying marker is recorded on the
                       row, so the reclassification is named in the report,
                       never an anonymous count. *)
                  let facts, cfailures = collect_project u in
                  {
                    Report.path = Unit.path u;
                    unit_name = Unit.name u;
                    generated;
                    kept = [];
                    audits = [];
                    suppressed = [];
                    notes = [];
                    dropped = 0;
                    degradations = [];
                    failures = cfailures;
                    facts;
                    load_path = Naming.Resolver.load_path (Unit.resolver u);
                    reads = Naming.Resolver.reads (Unit.resolver u);
                  }
              | None ->
                  let r = analyze ~kinds ~suppress u in
                  let facts, cfailures = collect_project u in
                  {
                    Report.path = Unit.path u;
                    unit_name = Unit.name u;
                    generated = None;
                    kept =
                      List.map (fun (rule, _, f) -> (Rule.name rule, f)) r.kept;
                    audits = r.unit_audits;
                    suppressed = r.unit_suppressed;
                    notes = r.unit_notes;
                    dropped = r.unit_dropped;
                    degradations =
                      (if r.unit_degraded then [ Report.Offsets ] else [])
                      @ List.map
                          (fun (cmi, reason) ->
                            Report.Resolution { cmi; reason })
                          (Naming.Scope.read_failures (Unit.scope u));
                    failures = List.sort compare (r.unit_failures @ cfailures);
                    facts;
                    load_path = Naming.Resolver.load_path (Unit.resolver u);
                    reads = Naming.Resolver.reads (Unit.resolver u);
                  }
            in
            absorb c.path c;
            (* Encode once, on demand: a plain run pays no Marshal of the
                 row itself. *)
            let bytes = lazy (encode_payload c) in
            (match unit_cache with
            | Some uc when storable c ->
                uc.Unit_cache.store entry (Lazy.force bytes)
            | Some _ | None -> ());
            Option.iter (fun cap -> cap entry (Lazy.force bytes)) capture)
  in
  (* An interface-only module with a fresh cmti records no row: it is not a
     unit yet, so neither judged nor skipped ([Unit.interface_only]). *)
  let pass entry =
    match
      Unit.interface_only
        ~compile_dir:(Roster.compile_dir roster)
        ~vouched:(Roster.vouched roster) entry
    with
    | Some (Ok _) -> ()
    | Some (Error (path, sk)) -> rows := (path, Report.Skip sk) :: !rows
    | None -> pass_unit entry
  in
  List.iter
    (fun entry ->
      pass entry;
      Option.iter (fun tick -> tick ()) progress)
    (Roster.entries roster);
  (* Kind-gated rules over a kind-less roster are structurally silent on
     every unit; silence must be enumerated, never left to read as a
     clean corpus. One withheld row per
     selected kind-gated rule, in selection order, when no roster entry
     carries a stanza kind — the artifact walk and metadata-less unit
     files. The summary's [roster:] lines and [--explain-withheld] both
     render the channel. *)
  (match Roster.entries roster with
  | [] -> ()
  | entries when List.for_all (fun e -> Roster.Entry.kind e = None) entries ->
      List.iter
        (fun r ->
          if Rule.kind_gated r then
            withheld :=
              ( Rule.name r,
                "kind-gated; no unit in this lane carries a stanza kind" )
              :: !withheld)
        rules
  | _ -> ());
  let rows = List.rev !rows in
  let capable = Roster.project_capable roster in
  let project_names = List.map (fun (name, _, _) -> name) projects in
  (* The report phase: once, in the parent of whatever sharding produced the
     facts, over each rule's deterministic concatenation — roster order of
     units, emission order within a unit, whichever channel the facts
     arrived through. The gate is [Report.block_of], the same derivation
     every consumer page reads: a skip blocks every rule (the universal
     claim), an ambiguous unit name blocks every rule (the engine tabulates
     admitted names itself), a failed [collect] blocks that rule alone (its
     universe has a hole and the failure is already visible).
     Project findings answer to a reduced emit contract: the units are
     dropped by now, so no corroboration and no attribute suppression
     apply; ghost locations drop (counted), [keep] selects by the finding's
     own path in the view, and the fix promise is checked exactly as in
     [analyze]. A raising [report] is a rule failure at ["(workspace)"]. *)
  let project_findings = ref [] in
  let project_dropped = ref 0 in
  List.iter
    (fun (name, _, report) ->
      if Report.block_of ~capable ~rows name = None then begin
        let facts =
          List.concat_map
            (fun (_, row) ->
              match row with
              | Report.Skip _ -> []
              | Report.Unit c ->
                  Option.value (List.assoc_opt name c.facts) ~default:[])
            rows
        in
        let rule = Hashtbl.find rule_by_name name in
        match report facts with
        | fs ->
            if List.exists (breaks_promise rule) fs then
              failures :=
                {
                  Report.rule = name;
                  unit_path = "(workspace)";
                  message = "returned a fix but its meta promises Never";
                }
                :: !failures
            else
              List.iter
                (fun f ->
                  if (Finding.loc f).Location.loc_ghost then
                    incr project_dropped
                  else
                    (* No unit is in hand to prove a piece fix against. *)
                    let f =
                      match Finding.fix f with
                      | Some fx when Option.is_some (Fix.pieces fx) ->
                          Finding.v ?hint:(Finding.hint f) ~loc:(Finding.loc f)
                            (Finding.message f)
                      | Some _ | None -> f
                    in
                    project_findings := (name, f) :: !project_findings)
                fs
        | exception e ->
            failures :=
              {
                Report.rule = name;
                unit_path = "(workspace)";
                message = Printexc.to_string e;
              }
              :: !failures
      end)
    projects;
  let project_findings = List.rev !project_findings in
  {
    Report.rows;
    project_names;
    capable;
    project_findings;
    project_dropped = !project_dropped;
    withheld_rules = List.rev !withheld;
    failures =
      List.sort
        (fun (a : Report.failure) b ->
          match String.compare a.unit_path b.unit_path with
          | 0 -> String.compare a.rule b.rule
          | c -> c)
        !failures;
    rules_selected = List.length rules;
    keep;
    asked = asked ?keep:keep_given rules;
    build_failed = false;
    vouched = Roster.vouched roster;
    scope = Roster.scope roster;
    severity_of;
    view = Report.make_view ~rows ~capable ~project_findings ~keep ~severity_of;
  }
