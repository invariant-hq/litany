(*---------------------------------------------------------------------------
   Copyright (c) 2026 Invariant Systems. All rights reserved.
   SPDX-License-Identifier: ISC
  ---------------------------------------------------------------------------*)

open Litany

let meta =
  Rule.meta ~name:"unsafe-partial-stdlib" ~group:Rule.Restriction ~since:"1.0"
    ~fix:Rule.Never ~summary:"reference to a partial stdlib eliminator"
    ~doc:
      {|The stdlib's partial eliminators raise on the case their type admits
but their contract excludes: `List.hd` and `List.tl` raise `Failure` on
`[]`, `List.nth` raises on short lists and negative indices, `Option.get`
raises `Invalid_argument` on `None`, and `Result.get_ok`/`get_error`
raise on the other constructor. The string conversions
`int_of_string`, `float_of_string`, `bool_of_string`, and
`Int32`/`Int64`/`Nativeint`/`Float.of_string` raise on malformed input.
Each has a total spelling — a match, `List.nth_opt`, `Option.value`,
`Result.get_ok'` with its carried message, or the conversion's `_opt`
sibling.

    (* bad *)  Option.get (find_user id)
    (* good *) match find_user id with Some u -> … | None -> …

Why restrict this? Partiality is a legitimate tool — a raise in a
failing test is the test doing its job, and field review measured
exactly that population (261 findings on one real workspace, 246 of
them in test code, the sampled remainder contract-true). A partial
eliminator is a finding only where the house has banned the idiom in
favor of total spellings, so the rule is house policy in the
`restriction` tier — off even under `--select all`, cherry-picked by
exact name, with `[@litany.expect]` as the per-call justification
trail.

Fires once per reference that resolves to a listed `Stdlib` declaration
— saturated calls, partial applications, and first-class uses alike, and
through aliases and `open` — except in units whose roster kind is
`Test`. Shadowed modules, values merely named `hd`,
the `_opt`/`value` siblings, and the `Not_found` retrieval protocol
(`List.find`, `Hashtbl.find`, `Sys.getenv`, …) deliberately do not fire.
Nor do three calls that cannot raise, each proved by the code around
it:

- `List.nth l (List.length l - 1)` in a case after an unguarded `[]`
  case, where the case's pattern is the variable `l` or the scrutinee
  is `l`;
- `Option.get s` in the then-branch of an `if`, the right operand of
  `&&`, or the body of a `when` case whose condition has the conjunct
  `Option.is_some s`, `s <> None` or `None <> s` — `s` an identifier or
  a path of immutable fields over one, as in `guarded-partial-access`;
- a conversion that raises `Failure`, called in the body of a `try` (or
  the scrutinee of a `match`) with an unguarded handler for every
  `Failure` — `Failure _`, `_`, a variable — and no `fun` or `lazy`
  between: the raise is caught on the spot.

Other proofs — a list bound by a cons pattern, an index checked against
the length, a string validated before conversion — need more than the
enclosing expressions and still fire. No fix: each remedy restructures
control flow.

References: OCaml 5.5 stdlib, the `@raise` clauses at `list.mli:78`,
`:83`, `:89-90`, `option.mli:39`, `result.mli:40`, and `stdlib.mli:744-745`
("Same as {!Stdlib.int_of_string_opt}, but raise [Failure
"int_of_string"] instead of returning [None]."). Counterparts, all
opt-in: Clippy `unwrap_used`, `expect_used`, `get_unwrap` and
`indexing_slicing`; HLint's `partial` group; WartRemover
`OptionPartial`; FSharpLint `NoPartialFunctions`. When GHC made its
warning on `head` and `tail` default, the proposal noted that turning
it off is "a sensible thing to do, for example, in a test suite"
(https://github.com/haskell/core-libraries-committee/issues/87).|}
    ()

(* Which guard can prove a reference cannot raise: [Last] for [List.nth],
   [Some_tested] for [Option.get], [Failure_caught] for the conversions
   that raise [Failure]. *)
type proof = Last | Some_tested | Failure_caught | No_proof

(* One pattern and one remedy-naming message per listed declaration;
   reference-level matching is the outdated-str-module mechanism. *)
let table =
  List.map
    (fun (name, proof, message) -> (Pat.ident name, proof, message))
    [
      ("Stdlib.List.hd", No_proof, "List.hd raises on []; match on the list");
      ("Stdlib.List.tl", No_proof, "List.tl raises on []; match on the list");
      ( "Stdlib.List.nth",
        Last,
        "List.nth raises on short lists and negative indices; use List.nth_opt"
      );
      ( "Stdlib.Option.get",
        Some_tested,
        "Option.get raises on None; match or use Option.value" );
      ( "Stdlib.Result.get_ok",
        No_proof,
        "Result.get_ok raises on Error; match or use Result.get_ok'" );
      ( "Stdlib.Result.get_error",
        No_proof,
        "Result.get_error raises on Ok; match on the result" );
      ( "Stdlib.int_of_string",
        Failure_caught,
        "int_of_string raises on malformed input; use int_of_string_opt" );
      ( "Stdlib.float_of_string",
        Failure_caught,
        "float_of_string raises on malformed input; use float_of_string_opt" );
      ( "Stdlib.bool_of_string",
        No_proof,
        "bool_of_string raises on malformed input; use bool_of_string_opt" );
      ( "Stdlib.Int32.of_string",
        Failure_caught,
        "Int32.of_string raises on malformed input; use Int32.of_string_opt" );
      ( "Stdlib.Int64.of_string",
        Failure_caught,
        "Int64.of_string raises on malformed input; use Int64.of_string_opt" );
      ( "Stdlib.Nativeint.of_string",
        Failure_caught,
        "Nativeint.of_string raises on malformed input; use \
         Nativeint.of_string_opt" );
      ( "Stdlib.Float.of_string",
        Failure_caught,
        "Float.of_string raises on malformed input; use Float.of_string_opt" );
    ]

(* {1 Enclosing context}

   [ancestors u target] is the chain of expressions enclosing [target] in
   [u]'s implementation, innermost first, [Deferred] marking a functor or
   class body crossed on the way down — the [Loop_context] method: a walk
   pruned to spans that enclose [target], decided by physical identity.
   Run only at the references a proof could exempt. *)
type frame = Expr of Typedtree.expression | Deferred

let ancestors u (target : Typedtree.expression) =
  let result = ref [] and stack = ref [] and found = ref false in
  let encloses (outer : Location.t) =
    outer.loc_ghost
    || outer.loc_start.pos_cnum <= target.exp_loc.loc_start.pos_cnum
       && target.exp_loc.loc_end.pos_cnum <= outer.loc_end.pos_cnum
  in
  let under frame f =
    let saved = !stack in
    stack := frame :: saved;
    f ();
    stack := saved
  in
  let default = Tast_iterator.default_iterator in
  let iterator =
    {
      default with
      Tast_iterator.expr =
        (fun sub e ->
          if (not !found) && encloses e.exp_loc then
            if e == target then begin
              found := true;
              result := !stack
            end
            else under (Expr e) (fun () -> default.expr sub e));
      module_expr =
        (fun sub m ->
          match m.Typedtree.mod_desc with
          | Typedtree.Tmod_functor _ ->
              under Deferred (fun () -> default.module_expr sub m)
          | _ -> default.module_expr sub m);
      class_expr =
        (fun sub c -> under Deferred (fun () -> default.class_expr sub c));
    }
  in
  iterator.structure iterator (Unit.implementation u);
  !result

(* [(child, parent)] steps outward from [e] through [chain]. *)
let rec steps (e : Typedtree.expression) = function
  | Expr p :: rest -> (e, Some p) :: steps p rest
  | Deferred :: _ -> [ (e, None) ]
  | [] -> []

let applied_to (target : Typedtree.expression) (e : Typedtree.expression) =
  match e.exp_desc with
  | Typedtree.Texp_apply (f, _) -> f == target
  | _ -> false

let conj = Pat.(apply (ident "Stdlib.(&&)") (__ ^:: __ ^:: nil))

let rec conjuncts u e =
  match Pat.run conj u e (fun l r -> (l, r)) with
  | Some (l, r) -> conjuncts u l @ conjuncts u r
  | None -> [ e ]

let if_ = Pat.(if_ __ __ drop)
let match_ = Pat.(match_ __ __)
let fun_cases = Pat.(fun_cases drop __)
let try_ = Pat.(try_ __ __)

(* The guard expressions that hold whenever [child] runs: an [if]'s
   condition over its then-branch, a [&&]'s left operand over its right,
   a case's [when] guard over its right-hand side. *)
let guards_over u (child : Typedtree.expression) (parent : Typedtree.expression)
    =
  let of_cases cases =
    List.filter_map
      (fun (c : _ Typedtree.case) ->
        if c.c_rhs == child then c.c_guard else None)
      cases
  in
  match Pat.run if_ u parent (fun c yes -> (c, yes)) with
  | Some (c, yes) -> if yes == child then [ c ] else []
  | None -> (
      match Pat.run conj u parent (fun l r -> (l, r)) with
      | Some (l, r) -> if r == child then [ l ] else []
      | None -> (
          match Pat.run match_ u parent (fun s cs -> (s, cs)) with
          | Some (_, cases) -> of_cases cases
          | None -> (
              match Pat.run fun_cases u parent Fun.id with
              | Some cases -> of_cases cases
              | None -> (
                  match Pat.run try_ u parent (fun b cs -> (b, cs)) with
                  | Some (_, cases) -> of_cases cases
                  | None -> []))))

(* {2 [Option.get s] under a test that [s] is [Some]} *)

let get = Pat.(apply (ident "Stdlib.Option.get") (__ ^:: nil))
let is_some = Pat.(apply (ident "Stdlib.Option.is_some") (__ ^:: nil))
let not_equal = Pat.(apply (ident "Stdlib.(<>)") (__ ^:: __ ^:: nil))

(* [tests_some u p c] is [true] iff [c] is [Option.is_some s], [s <> None]
   or [None <> s] with [s] the place [p]. *)
let tests_some u p c =
  let is_none x = Pat.run Pat.enone u x () <> None in
  Pat.run is_some u c (fun s -> Place.matches u p s) = Some true
  || Pat.run not_equal u c (fun l r ->
         (is_none r && Place.matches u p l) || (is_none l && Place.matches u p r))
     = Some true

let some_tested u target chain =
  match chain with
  | Expr call :: _ when applied_to target call -> (
      match Pat.run get u call Fun.id with
      | Some s -> (
          match Place.of_expr ~immutable:true u s with
          | Some p ->
              List.exists
                (fun (child, parent) ->
                  match parent with
                  | Some parent ->
                      List.exists
                        (fun g -> List.exists (tests_some u p) (conjuncts u g))
                        (guards_over u child parent)
                  | None -> false)
                (steps target chain)
          | None -> false)
      | None -> false)
  | _ -> false

(* {2 [List.nth l (List.length l - 1)] where [l] is non-empty} *)

let last_index =
  Pat.(
    apply (ident "Stdlib.List.nth")
      (__
      ^:: apply (ident "Stdlib.(-)")
            (apply (ident "Stdlib.List.length") (__ ^:: nil)
            ^:: eint (cst 1)
            ^:: nil)
      ^:: nil))

let local_ident (e : Typedtree.expression) =
  match e.exp_desc with
  | Typedtree.Texp_ident (Path.Pident id, _, _) -> Some id
  | _ -> None

(* [non_empty_after u id scrutinee cases child] is [true] iff [child] is
   the guard or right-hand side of a case after an unguarded [[]] case,
   and that case binds the scrutinee to [id] — its pattern is the
   variable [id] — or the scrutinee is [id] itself. *)
let non_empty_after u id scrutinee cases_pats child =
  let rec go seen_nil = function
    | [] -> false
    | (pat, guard, (rhs : Typedtree.expression)) :: rest ->
        let here =
          rhs == child
          || match guard with Some g -> g == child | None -> false
        in
        if here then
          seen_nil
          && (Pat.run Pat.pvar u pat (fun x -> Ident.same x id) = Some true
             ||
             match scrutinee with
             | Some s -> (
                 match local_ident s with
                 | Some x -> Ident.same x id
                 | None -> false)
             | None -> false)
        else
          go
            (seen_nil
            || (Option.is_none guard && Pat.run Pat.pnil u pat () = Some ()))
            rest
  in
  go false cases_pats

(* A [match]'s value cases, its [exception] cases left out: they never
   see the scrutinee's value. *)
let value_cases u (cases : Typedtree.computation Typedtree.case list) =
  List.filter_map
    (fun (c : _ Typedtree.case) ->
      Option.map
        (fun p -> (p, c.c_guard, c.c_rhs))
        (Pat.run (Pat.pvalue Pat.__) u c.c_lhs Fun.id))
    cases

let last_of_non_empty u target chain =
  match chain with
  | Expr call :: _ when applied_to target call -> (
      match
        Pat.run last_index u call (fun l l' ->
            match (local_ident l, local_ident l') with
            | Some a, Some b when Ident.same a b -> Some a
            | _ -> None)
      with
      | Some (Some id) ->
          List.exists
            (fun (child, parent) ->
              match parent with
              | None -> false
              | Some parent -> (
                  match Pat.run match_ u parent (fun s cs -> (s, cs)) with
                  | Some (s, cases) ->
                      non_empty_after u id (Some s) (value_cases u cases) child
                  | None -> (
                      match Pat.run fun_cases u parent Fun.id with
                      | Some cases ->
                          non_empty_after u id None
                            (List.map
                               (fun (c : _ Typedtree.case) ->
                                 (c.c_lhs, c.c_guard, c.c_rhs))
                               cases)
                            child
                      | None -> false)))
            (steps target chain)
      | Some None | None -> false)
  | _ -> false

(* {2 A conversion called inside a [try] that catches [Failure]} *)

(* The predefined [Failure], or [Stdlib]'s rebinding of it
   ([exception Failure = Failure], the path an ordinary [Failure _]
   pattern resolves to). *)
let is_failure_exn (path : Path.t) =
  match path with
  | Path.Pident id ->
      List.exists
        (fun x -> Ident.same x id && String.equal (Ident.name x) "Failure")
        Predef.all_predef_exns
  | Path.Pdot (Path.Pident m, "Failure") ->
      Ident.persistent m && String.equal (Ident.name m) "Stdlib"
  | _ -> false

(* [catches_failure u p] is [true] iff the handler pattern [p] matches
   every [Failure] exception: a wildcard, a variable, [Failure] of a
   wildcard or variable, or an or-pattern with such a branch. The
   predefined [Failure] is identified by its extension path, never by
   spelling. *)
let rec catches_failure u (p : Typedtree.pattern) =
  let irrefutable q =
    Pat.run Pat.pany u q () = Some () || Pat.run Pat.pvar u q ignore = Some ()
  in
  irrefutable p
  ||
  match p.pat_desc with
  | Typedtree.Tpat_construct (_, cd, [ arg ], _) -> (
      irrefutable arg
      &&
      match cd.cstr_tag with
      | Cstr_extension (path, _) -> is_failure_exn path
      | _ -> false)
  | Typedtree.Tpat_or (a, b, _) -> catches_failure u a || catches_failure u b
  | _ -> false

let catching_case u (c : Typedtree.value Typedtree.case) =
  Option.is_none c.c_guard && catches_failure u c.c_lhs

(* The [exception] cases of a [match], as handler cases. *)
let exception_catches u (cases : Typedtree.computation Typedtree.case list) =
  List.exists
    (fun (c : _ Typedtree.case) ->
      Option.is_none c.c_guard
      && Pat.run (Pat.pexception Pat.__) u c.c_lhs (catches_failure u)
         = Some true)
    cases

let deferred (e : Typedtree.expression) =
  match e.exp_desc with
  | Typedtree.Texp_function _ | Typedtree.Texp_lazy _ | Typedtree.Texp_object _
  | Typedtree.Texp_letop _ ->
      true
  | _ -> false

let failure_caught u target chain =
  match chain with
  | Expr call :: _ when applied_to target call ->
      let rec outward = function
        | (_, None) :: _ | [] -> false
        | (child, Some parent) :: rest -> (
            if deferred parent then false
            else
              match Pat.run try_ u parent (fun body cases -> (body, cases)) with
              | Some (body, cases)
                when body == child && List.exists (catching_case u) cases ->
                  true
              | _ -> (
                  match Pat.run match_ u parent (fun s cases -> (s, cases)) with
                  | Some (s, cases) when s == child && exception_catches u cases
                    ->
                      true
                  | _ -> outward rest))
      in
      outward (steps target chain)
  | _ -> false

let exempt u target proof =
  proof <> No_proof
  &&
  let chain = ancestors u target in
  match proof with
  | Last -> last_of_non_empty u target chain
  | Some_tested -> some_tested u target chain
  | Failure_caught -> failure_caught u target chain
  | No_proof -> false

let rule =
  Rule.expr meta @@ fun ctx e ->
  let u = Ctx.unit ctx in
  match (Unit.kind u, e.exp_desc) with
  | Some Unit.Test, _ -> []
  | _, Typedtree.Texp_ident _ ->
      let rec first = function
        | [] -> []
        | (p, proof, message) :: rest -> (
            match Pat.run p u e () with
            | Some () ->
                if exempt u e proof then []
                else [ Finding.v ~loc:e.exp_loc message ]
            | None -> first rest)
      in
      first table
  | _ -> []
