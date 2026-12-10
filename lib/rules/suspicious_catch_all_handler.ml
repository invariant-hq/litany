(*---------------------------------------------------------------------------
   Copyright (c) 2026 Invariant Systems. All rights reserved.
   SPDX-License-Identifier: ISC
  ---------------------------------------------------------------------------*)

open Litany

let meta =
  Rule.meta ~name:"suspicious-catch-all-handler" ~group:Rule.Restriction
    ~since:"1.0" ~fix:Rule.Never
    ~summary:"catch-all exception handler swallows every exception"
    ~doc:
      {|`try … with _ -> …` handles every exception — `Out_of_memory`,
`Stack_overflow`, `Assert_failure`, and the one the author never
anticipated — indistinguishably from the one it meant to catch, hiding
real failures. A named binder the handler never reads (`with e -> …`)
swallows exactly the same set.

    (* bad *)  try f () with _ -> default
    (* bad *)  try f () with e -> default
    (* good *) try f () with Not_found -> default

Why restrict this? Most catch-alls are deliberate: teardown that must
not fail, a forked child about to `_exit`, a retry loop, a toplevel
runner that reports and goes on, an option-izer, a compiler fallback.
Of 21 sites read on five corpora (2026-12), about 5 were worth
changing. "Name the exception you handle" is a policy a workspace
adopts, so the rule sits in the `restriction` tier, cherry-picked by
exact name.

Fires once per catch-all, guard-less handler case — a wildcard, or a
variable the case's body never uses — in `try` handlers and in `match`
`exception` arms, anchored at the pattern. The compiler's unused-variable
warning (27) would report the second spelling, but it is off in the
compiler's default set, which dune's dev profile uses from
`(lang dune 3.21)`: in such a project nothing else reports it.

Deliberately does not fire on:
- a handler that does not return: its body (after any statements) is
  `assert false`, or a call to a function whose declared result is a type
  variable none of its parameters mentions — `raise`, `failwith`,
  `invalid_arg`, `exit`, `Unix._exit`, `Printexc.raise_with_backtrace`
  (`Obj.magic`, `input_value`, and the `Marshal.from_*` readers have that
  type too, return, and still fire);
- a teardown guard: `try c with _ -> ()` where `c` is one application of
  type `unit` (`try Unix.close fd with _ -> ()`);
- a guarded cleanup that is a statement of a handler which then re-raises
  its own exception (`raise e`, `raise_notrace e`, or
  `Printexc.raise_with_backtrace e bt`) — the protected-cleanup form of
  `suspicious-lost-backtrace`'s remedy;
- a binder the body uses (`with e -> log e; raise e`), an aliased
  wildcard (`_ as e`), guarded cases, wildcards inside deeper patterns
  (`Failure _`), or-patterns, and wildcard value cases.

No fix: only the author knows which exception was meant. The deliberate
`with _ -> None` option-izer is one `[@litany.allow]` with its reason.

References: OCaml 5.5 `stdlib.mli:64-66`, on `Invalid_argument`: "As a
general rule, this exception should not be caught, it denotes a
programming error and the code should be modified not to trigger it."
Ruff `BLE001`; Scapegoat `CatchThrowable`; Elvis
`no_catch_expressions`; merlint E105 "Catch-all exception handler".|}
    ()

let wildcard_message = "wildcard handler swallows every exception"

let unused_message =
  "handler binds the exception and never uses it: it swallows every exception"

(* The two hosts, each surfacing its case list; effect-handler cases
   neither block a [try] nor surface from it, and a [match] carrying
   effect cases is refused outright (the view contracts). *)
let try_handlers = Pat.(try_ __ __)
let match_arms = Pat.(match_ drop __)

(* A catch-all case is guard-less and binds nothing it reads: a wildcard,
   or a variable whose use the caller decides. [as__] captures the
   pattern node the finding anchors at. *)
type catch_all = Wildcard | Binder of Ident.t

let handler_any = Pat.(case (as__ pany) none __)
let handler_var = Pat.(case (as__ pvar) none __)
let arm_any = Pat.(case (pexception (as__ pany)) none __)
let arm_var = Pat.(case (pexception (as__ pvar)) none __)

(* {1 Statement spines} *)

(* The statement spine of a handler body: sequences (the left leg is a
   statement) and lets (the bound expressions are). [let () = e in …]
   typechecks as a one-case match, and a guard-less single value case
   cannot select: it is a let in compiled form and belongs to the spine
   too. *)
let seq_step = Pat.(seq_ __ __)
let let_match = Pat.(match_ __ (case (pvalue drop) none __ ^:: nil))

let spine_step u (e : Typedtree.expression) =
  match Pat.run seq_step u e (fun s rest -> ([ s ], rest)) with
  | Some _ as step -> step
  | None -> (
      match e.exp_desc with
      | Typedtree.Texp_let (_, vbs, body) ->
          Some
            ( List.map (fun (vb : Typedtree.value_binding) -> vb.vb_expr) vbs,
              body )
      | _ -> Pat.run let_match u e (fun s rest -> ([ s ], rest)))

(* [spine u e] is [e]'s statements and its residue. *)
let spine u e =
  let rec go stmts e =
    match spine_step u e with
    | Some (s, e') -> go (List.rev_append s stmts) e'
    | None -> (stmts, e)
  in
  go [] e

let is_unit (e : Typedtree.expression) =
  match Types.get_desc e.exp_type with
  | Types.Tconstr (p, [], _) -> Path.same p Predef.path_unit
  | _ -> false

(* {1 Divergence} *)

(* [mentions v ty] is [true] when the type variable [v] may occur in
   [ty]: exact through arrows, constructors, and [Tpoly] wrappers (5.5
   wraps every arrow parameter in one), conservatively [true] on every
   other node (tuples, objects, variants, packages), so an unknown shape
   never reads as divergence. *)
let rec mentions v ty =
  match Types.get_desc ty with
  | Types.Tvar _ -> Types.eq_type v ty
  | Types.Tarrow (_, a, r, _) -> mentions v a || mentions v r
  | Types.Tconstr (_, args, _) -> List.exists (mentions v) args
  | Types.Tpoly (t, []) -> mentions v t
  | Types.Tnil -> false
  | _ -> true

(* A declared type [p1 -> … -> pn -> 'a] with ['a] in no [pi]: the
   function cannot build a value of an arbitrary type, so it does not
   return — unless it is a cast or a reader, refused below. *)
let never_returns (vd : Types.value_description) =
  let rec codomain params ty =
    match Types.get_desc ty with
    | Types.Tarrow (_, a, r, _) -> codomain (a :: params) r
    | _ -> (params, ty)
  in
  match codomain [] vd.Types.val_type with
  | [], _ -> false
  | params, res -> (
      match Types.get_desc res with
      | Types.Tvar _ -> not (List.exists (mentions res) params)
      | _ -> false)

(* Casts and readers whose result type is free too, yet which return. *)
let casts =
  Pat.idents
    [
      "Stdlib.Obj.magic";
      "Stdlib.Obj.obj";
      "Stdlib.input_value";
      "Stdlib.Marshal.from_channel";
      "Stdlib.Marshal.from_bytes";
      "Stdlib.Marshal.from_string";
    ]

let callee = Pat.(apply __ drop)

let diverges u rhs =
  let _, residue = spine u rhs in
  match residue.exp_desc with
  | Typedtree.Texp_assert _ ->
      (* [assert false] alone has a free type; [assert c] is [unit] (and
         so, conservatively, is an [assert false] typed [unit]). *)
      not (is_unit residue)
  | _ -> (
      match Pat.run callee u residue Fun.id with
      | Some ({ exp_desc = Typedtree.Texp_ident (_, _, vd); _ } as f) ->
          never_returns vd && Option.is_none (Pat.run casts u f ())
      | Some _ | None -> false)

(* {1 Teardown guards} *)

(* [try c with _ -> ()] with [c] one application of type [unit]. *)
let teardown_guard (body : Typedtree.expression) (rhs : Typedtree.expression)
    =
  (match body.exp_desc with Typedtree.Texp_apply _ -> true | _ -> false)
  && is_unit body
  &&
  match rhs.exp_desc with
  | Typedtree.Texp_construct (_, _, []) -> is_unit rhs
  | _ -> false

(* {1 Guarded cleanups under a re-raise} *)

let reraise =
  Pat.(
    apply (idents [ "Stdlib.raise"; "Stdlib.raise_notrace" ]) (var ^:: nil)
    ||| apply
          (ident "Stdlib.Printexc.raise_with_backtrace")
          (var ^:: drop ^:: nil))

let reraising_handler = Pat.(case pvar none __)
let reraising_arm = Pat.(case (pexception pvar) none __)
let any_try = Pat.(try_ drop __)

(* [under_reraise u target] is [true] iff [target] is a statement of a
   handler case binding its exception to [e] whose body ends by
   re-raising [e] — the parent the dispatch callback does not carry,
   recovered by a [Tast_iterator] walk pruned to expressions enclosing
   [target] and decided by physical identity (the
   redundant-option-comparison [link_operand] model). Run only for
   catch-all cases no cheaper exemption cleared. *)
let under_reraise u (target : Typedtree.expression) =
  let found = ref false in
  let encloses (outer : Location.t) =
    outer.loc_ghost
    || outer.loc_start.pos_cnum <= target.exp_loc.loc_start.pos_cnum
       && target.exp_loc.loc_end.pos_cnum <= outer.loc_end.pos_cnum
  in
  let held (id, rhs) =
    let stmts, residue = spine u rhs in
    List.exists (fun s -> s == target) stmts
    &&
    match Pat.run reraise u residue Fun.id with
    | Some p -> Path.same p (Path.Pident id)
    | None -> false
  in
  let cases p cs =
    List.exists
      (fun c ->
        match Pat.run p u c (fun id rhs -> (id, rhs)) with
        | Some h -> held h
        | None -> false)
      cs
  in
  let reraises (ex : Typedtree.expression) =
    match Pat.run any_try u ex Fun.id with
    | Some cs -> cases reraising_handler cs
    | None -> (
        match Pat.run match_arms u ex Fun.id with
        | Some cs -> cases reraising_arm cs
        | None -> false)
  in
  let default = Tast_iterator.default_iterator in
  let iterator =
    {
      default with
      Tast_iterator.expr =
        (fun sub (ex : Typedtree.expression) ->
          if (not !found) && encloses ex.exp_loc then begin
            if reraises ex then found := true;
            if not !found then default.expr sub ex
          end);
    }
  in
  iterator.structure iterator (Unit.implementation u);
  !found

let rule =
  Rule.expr meta @@ fun ctx e ->
  let u = Ctx.unit ctx in
  (* [classify] reads one case: [Some (pattern, kind, rhs)] for a
     catch-all, [None] otherwise. *)
  let classify any var c =
    match Pat.run any u c (fun pat rhs -> (pat, Wildcard, rhs)) with
    | Some _ as hit -> hit
    | None -> (
        match Pat.run var u c (fun pat id rhs -> (pat, Binder id, rhs)) with
        | Some (_, Binder id, rhs) as hit when not (Pat.occurs id rhs) -> hit
        | Some _ | None -> None)
  in
  let exempt ~body rhs =
    diverges u rhs
    || (match body with Some b -> teardown_guard b rhs | None -> false)
    || under_reraise u e
  in
  let per_case ~body any var cs =
    List.filter_map
      (fun c ->
        match classify any var c with
        | Some ((pat : Typedtree.pattern), kind, rhs) when not (exempt ~body rhs)
          ->
            let message =
              match kind with
              | Wildcard -> wildcard_message
              | Binder _ -> unused_message
            in
            Some (Finding.v ~loc:pat.pat_loc message)
        | Some _ | None -> None)
      cs
  in
  (* Constructor-head gate: only the two host forms can match, so every
     other node misses for the cost of one match
     instead of two backtracking [Pat.run]s. The views still decide the
     details (a [match] carrying effect cases stays refused). Keep in
     step with the views' outermost combinators. *)
  match e.exp_desc with
  | Typedtree.Texp_try _ -> (
      match Pat.run try_handlers u e (fun b cs -> (b, cs)) with
      | Some (b, cs) -> per_case ~body:(Some b) handler_any handler_var cs
      | None -> [])
  | Typedtree.Texp_match _ -> (
      match Pat.run match_arms u e Fun.id with
      | Some cs -> per_case ~body:None arm_any arm_var cs
      | None -> [])
  | _ -> []
