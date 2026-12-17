(*---------------------------------------------------------------------------
   Copyright (c) 2026 Invariant Systems. All rights reserved.
   SPDX-License-Identifier: ISC
  ---------------------------------------------------------------------------*)

open Litany

let meta =
  Rule.meta ~name:"manual-option-map" ~group:Rule.Style ~since:"1.0"
    ~fix:Rule.Sometimes
    ~summary:"two-case match that unwraps, transforms, and rewraps an option"
    ~doc:
      {|`match o with Some x -> Some E | None -> None` is `Option.map
(fun x -> E) o` written longhand: both forms evaluate the scrutinee once
and `E` only in the `Some` case, so the rewrite is exact.

    (* bad *)  match o with Some x -> Some (x + 1) | None -> None
    (* good *) Option.map (fun x -> x + 1) o

Fires on exactly two guard-less cases — `Some` with a bare-variable
payload rebuilding `Some`, and `None` rebuilding `None`, in either
order, by predefined-constructor identity — in both the `match` and the
`function` form. The degenerate rebuild `Some x -> Some x` is the
scrutinee itself and gets its own message. Guards, wildcard arms, deeper
payload patterns, aliases, `exception` arms, user-defined `Some`/`None`
constructors, and `Some` arms that do not rebuild `Some` (`Option.bind`
territory) deliberately do not fire. The fix rewrites the match form to
`Option.map (fun x -> E) o` — the tighter `Option.map f o` when `E` is
exactly `f x` for an identifier `f` other than `x` and no operator, and
the scrutinee alone for the degenerate rebuild — where the sources slice cleanly and no
comment, type annotation or attribute of the arms would be deleted;
`Option.map` is spelled as it resolves at the match, `Stdlib.Option.map`
under a local or opened `Option` module. A coerced payload (`Some (x :> t)`) is a
transformation, not the degenerate rebuild. The `function` form has no
scrutinee to name and ships none.

The type checker reads `fun x -> E` before it knows the type of `x`, so
the rewrite with `Option.map` is safe only when `E` is made of variables,
constants, tuples, constructors and fields that are the last of their name,
calls with all their arguments in order, `if` and `fun`. With anything else
in `E`, such as a `match` or a `let`, or where the match defines a
polymorphic value, the fix is unsafe.

References: OCaml 5.5 stdlib, `option.mli:48`: "[map f o] is [None] if [o]
is [None] and [Some (f v)] if [o] is [Some v]." Clippy `manual_map`; for
the degenerate rebuild, Clippy `needless_match`.|}
    ()

let map_message =
  "this match unwraps, transforms, and rewraps the option; use Option.map"

let identity_message =
  "this match rebuilds the option unchanged; it is the scrutinee itself"

(* Both case orders capture in the same role order — payload pattern,
   payload ident, rebuilt expression — so one alternation serves each
   form. The payload pattern rides along for its source name
   ([bound_var]); the [match_]/[fun_cases] views refuse effect-carrying
   matches, guards refuse via [none], and aliased or deeper payloads
   refuse by the view contracts. *)
let match_form =
  Pat.(
    match_ __
      (case (pvalue (psome (as__ pvar))) none (esome __)
       ^:: case (pvalue pnone) none enone
       ^:: nil
      ||| case (pvalue pnone) none enone
          ^:: case (pvalue (psome (as__ pvar))) none (esome __)
          ^:: nil))

(* The function form captures its first case's pattern: when the merged
   `let f x = function …` sugar leaves the function expression ghost, the
   finding anchors there instead. *)
let function_form =
  Pat.(
    fun_cases drop
      (case (as__ (psome pvar)) none (esome __)
       ^:: case pnone none enone ^:: nil
      ||| case (as__ pnone) none enone
          ^:: case (psome pvar) none (esome __)
          ^:: nil))

let coerced (e : Typedtree.expression) =
  List.exists
    (function Typedtree.Texp_coerce _, _, _ -> true | _ -> false)
    e.exp_extra

(* [E] is the bound variable itself, uncoerced: the identity rebuild. A
   coerced payload ([Some (x :> wide)]) rebuilds at another type, so it
   is a transformation, not the scrutinee. *)
let is_var u x ee =
  (not (coerced ee))
  &&
  match Pat.run Pat.var u ee Fun.id with
  | Some p -> Path.same p (Path.Pident x)
  | None -> false

(* [E] is exactly [f x] for an identifier [f] other than [x] itself: the
   tighter [Option.map f o] rewrite ([f] is a bare identifier, so the
   only way it could use [x] is being [x]). An operator's slice is not
   always its name: the [-] of [-x] is [( ~- )]. A label left out of the
   call, or a type or an attribute written in it, needs the lambda. *)
let tight_shape = Pat.(apply (as__ var) (var ^:: nil))
let bare (e : Typedtree.expression) = e.exp_extra = [] && e.exp_attributes = []

let bare_call (e : Typedtree.expression) =
  bare e
  &&
  match e.exp_desc with
  | Texp_apply (_, [ (Nolabel, Arg a) ]) -> bare a
  | _ -> false

let tight u x ee =
  match Pat.run tight_shape u ee (fun fe fp ap -> (fe, fp, ap)) with
  | Some (fe, fp, ap)
    when bare_call ee
         && Path.same ap (Path.Pident x)
         && (not (Path.same fp (Path.Pident x)))
         && not (Operator_name.is_operator (Path.last fp)) ->
      Some (Unit.operand u fe)
  | _ -> None

let option_map = Fix.value "Stdlib.Option.map"

(* Every fix replaces the whole match: the engine proves its pieces —
   [Option.map] spelled as it resolves at the match, no comment, type or
   attribute of the arms deleted. *)
let build_fix ctx (e : Typedtree.expression) ~scrut ~pat ~x ~ee ~identity =
  let u = Ctx.unit ctx in
  let o = Unit.operand u scrut in
  if identity then Some (Fix.safe e.exp_loc o ~title:"use the scrutinee")
  else
    let map = Fix.name option_map and space = Fix.tok " " in
    let rewrite =
      match tight u x ee with
      | Some f -> Some ((map :: space :: f) @ (space :: o))
      | None -> (
          match Pat.bound_var pat with
          | Some (name, _) ->
              Some
                ([
                   map;
                   Fix.tok " (fun ";
                   Fix.src name.Location.loc;
                   Fix.tok " -> ";
                 ]
                @ Unit.operand u ee @ (Fix.tok ") " :: o))
          | None -> None)
    in
    Option.map
      (fun pieces ->
        Plain_expr.rewrite e (Unit.delimit u e pieces)
          ~title:"rewrite with Option.map"
          ~safe:
            (Plain_expr.is u ~bound:(x, pat.Typedtree.pat_type) ee
            && not (Plain_expr.generalised ctx e)))
      rewrite

let rule =
  Rule.expr ~first:[ Pat.first match_form; Pat.first function_form ] meta
  @@ fun ctx e ->
  let u = Ctx.unit ctx in
  match Pat.run match_form u e (fun s p x ee -> (s, p, x, ee)) with
  | Some (scrut, pat, x, ee) ->
      let identity = is_var u x ee in
      let message = if identity then identity_message else map_message in
      let fix = build_fix ctx e ~scrut ~pat ~x ~ee ~identity in
      [ Finding.v ?fix ~loc:e.exp_loc message ]
  | None -> (
      match Pat.run function_form u e (fun p x ee -> (p, x, ee)) with
      | Some ((first : Typedtree.pattern), x, ee) ->
          let message =
            if is_var u x ee then identity_message else map_message
          in
          let loc =
            if e.exp_loc.Location.loc_ghost then first.pat_loc else e.exp_loc
          in
          [ Finding.v ~loc message ]
      | None -> [])
