(*---------------------------------------------------------------------------
   Copyright (c) 2026 Invariant Systems. All rights reserved.
   SPDX-License-Identifier: ISC
  ---------------------------------------------------------------------------*)

open Litany

let meta =
  Rule.meta ~name:"manual-result-map" ~group:Rule.Style ~since:"1.0"
    ~fix:Rule.Sometimes
    ~summary:
      "two-case match that transforms one result arm and rebuilds the other"
    ~doc:
      {|`match r with Ok x -> Ok E | Error e -> Error e` is `Result.map
(fun x -> E) r`: the error arm provably rebuilds the same payload at
the same type, so the rewrite is exact. The mirrored shape — identity `Ok` arm,
transforming `Error` arm — is `Result.map_error` and is matched too,
with its own message.

    (* bad *)  match r with Ok x -> Ok (parse x) | Error e -> Error e
    (* good *) Result.map (fun x -> parse x) r

Fires on exactly two guard-less cases — `Ok` and `Error` with
bare-variable payloads, in either order, identified by the constructors'
result-type head being the global `Stdlib.result` path — in both the
`match` and the `function` form, when exactly one arm transforms and the
other is an identity rebuild; when both arms are identity rebuilds the
match is the scrutinee itself and says so. Guards, deeper payload
patterns, wildcard payloads, arms that do not rebuild their constructor
(`Result.bind` territory), both arms transforming, and user variants
spelling `Ok`/`Error` deliberately do not fire; a coerced payload
(`Error e -> Error (e :> wide)`) rebuilds at another type and is a
transformation, not an identity. The fix rewrites the
match form to `Result.map (fun x -> E) r` / `Result.map_error (fun e ->
E) r` (the scrutinee alone for the double identity) where the sources
slice cleanly and no comment, type annotation or attribute of the arms
would be deleted; the function is spelled as it resolves at the match,
`Stdlib.Result.map` under a local or opened `Result` module. The
`function` form has no scrutinee to
name and ships none. The fix is safe for the same `E` as
`manual-option-map`'s.

References: OCaml 5.5 stdlib, `result.mli:66`: "[map f r] is [Ok (f v)] if
[r] is [Ok v] and [r] if [r] is [Error _]."; `result.mli:75-76`:
"[map_error f r] is [Error (f e)] if [r] is [Error e] and [r] if [r] is
[Ok _]." Clippy `manual_map`.|}
    ()

let map_message =
  "this match transforms the payload and rebuilds the error; use Result.map"

let map_error_message =
  "this match transforms the error and rebuilds the payload; use \
   Result.map_error"

let identity_message =
  "this match rebuilds the result unchanged; it is the scrutinee itself"

(* The two case orders capture the arms' roles at different positions, so
   each order is its own pattern and the continuations restore one role
   order: scrutinee, Ok payload pattern/ident/rebuild, Error payload
   pattern/ident/rebuild. The payload patterns ride along for their
   source names ([bound_var]). *)
let ok_first =
  Pat.(
    match_ __
      (case (pvalue (pok (as__ pvar))) none (eok __)
      ^:: case (pvalue (perror (as__ pvar))) none (eerror __)
      ^:: nil))

let error_first =
  Pat.(
    match_ __
      (case (pvalue (perror (as__ pvar))) none (eerror __)
      ^:: case (pvalue (pok (as__ pvar))) none (eok __)
      ^:: nil))

(* The function forms additionally capture their first case's pattern:
   merged [let f x = function ...] sugar leaves the function expression
   ghost, and the finding then anchors at the first case's pattern. *)
let fn_ok_first =
  Pat.(
    fun_cases drop
      (case (as__ (pok (as__ pvar))) none (eok __)
      ^:: case (perror (as__ pvar)) none (eerror __)
      ^:: nil))

let fn_error_first =
  Pat.(
    fun_cases drop
      (case (as__ (perror (as__ pvar))) none (eerror __)
      ^:: case (pok (as__ pvar)) none (eok __)
      ^:: nil))

let coerced (e : Typedtree.expression) =
  List.exists
    (function Typedtree.Texp_coerce _, _, _ -> true | _ -> false)
    e.exp_extra

(* The arm rebuilds its payload unchanged: the bound variable itself,
   uncoerced. [Error e -> Error (e :> wide)] rebuilds at a wider type —
   a transformation ([Result.map] would keep the narrow error type), not
   the same payload. *)
let is_var u x ee =
  (not (coerced ee))
  &&
  match Pat.run Pat.var u ee Fun.id with
  | Some p -> Path.same p (Path.Pident x)
  | None -> false

(* One arm's lambda rewrite. The body is written raw ([Unit.written]): a
   lambda body is terminal, so it needs no delimiting, and wrapping it
   would only add noise — or a second pair around a body the author
   already parenthesized. The scrutinee is an operand. *)
let lambda_fix ctx (m : Typedtree.expression) ~fn ~pat ~x ~ee ~scrut =
  let u = Ctx.unit ctx in
  match Pat.bound_var pat with
  | Some (name, _) ->
      let pieces =
        [
          Fix.name (snd fn);
          Fix.tok " (fun ";
          Fix.src name.Location.loc;
          Fix.tok " -> ";
          Unit.written u ee;
          Fix.tok ") ";
        ]
        @ Unit.operand u scrut
      in
      Some
        (Plain_expr.rewrite m (Unit.delimit u m pieces)
           ~title:("rewrite with " ^ fst fn)
           ~safe:
             (Plain_expr.is u ~bound:(x, pat.Typedtree.pat_type) ee
             && not (Plain_expr.generalised ctx m)))
  | None -> None

let result_map = ("Result.map", Fix.value "Stdlib.Result.map")
let result_map_error = ("Result.map_error", Fix.value "Stdlib.Result.map_error")

(* [matched] is the match expression and its scrutinee in the match form;
   the function form has neither, and ships no fix. *)
let findings ctx ~loc ~matched ~ok_pat ~x ~e_ok ~err_pat ~er ~e_err =
  let u = Ctx.unit ctx in
  match (is_var u x e_ok, is_var u er e_err) with
  | true, true ->
      let fix =
        Option.map
          (fun ((m : Typedtree.expression), s) ->
            Fix.safe m.exp_loc (Unit.operand u s) ~title:"use the scrutinee")
          matched
      in
      [ Finding.v ?fix ~loc identity_message ]
  | false, true ->
      let fix =
        Option.bind matched (fun (m, s) ->
            lambda_fix ctx m ~fn:result_map ~pat:ok_pat ~x ~ee:e_ok ~scrut:s)
      in
      [ Finding.v ?fix ~loc map_message ]
  | true, false ->
      let fix =
        Option.bind matched (fun (m, s) ->
            lambda_fix ctx m ~fn:result_map_error ~pat:err_pat ~x:er ~ee:e_err
              ~scrut:s)
      in
      [ Finding.v ?fix ~loc map_error_message ]
  | false, false -> []

let rule =
  Rule.expr
    ~first:
      [
        Pat.first ok_first;
        Pat.first error_first;
        Pat.first fn_ok_first;
        Pat.first fn_error_first;
      ]
    meta
  @@ fun ctx e ->
  let u = Ctx.unit ctx in
  let match_hit =
    match
      Pat.run ok_first u e (fun s op x eo ep er ee ->
          (s, op, x, eo, ep, er, ee))
    with
    | Some _ as h -> h
    | None ->
        Pat.run error_first u e (fun s ep er ee op x eo ->
            (s, op, x, eo, ep, er, ee))
  in
  match match_hit with
  | Some (scrut, ok_pat, x, e_ok, err_pat, er, e_err) ->
      findings ctx ~loc:e.exp_loc
        ~matched:(Some (e, scrut))
        ~ok_pat ~x ~e_ok ~err_pat ~er ~e_err
  | None -> (
      let fn_hit =
        match
          Pat.run fn_ok_first u e (fun f op x eo ep er ee ->
              (f, op, x, eo, ep, er, ee))
        with
        | Some _ as h -> h
        | None ->
            Pat.run fn_error_first u e (fun f ep er ee op x eo ->
                (f, op, x, eo, ep, er, ee))
      in
      match fn_hit with
      | Some ((first : Typedtree.pattern), ok_pat, x, e_ok, err_pat, er, e_err)
        ->
          let loc =
            if e.exp_loc.Location.loc_ghost then first.pat_loc else e.exp_loc
          in
          findings ctx ~loc ~matched:None ~ok_pat ~x ~e_ok ~err_pat ~er ~e_err
      | None -> [])
