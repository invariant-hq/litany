(*---------------------------------------------------------------------------
   Copyright (c) 2026 Invariant Systems. All rights reserved.
   SPDX-License-Identifier: ISC
  ---------------------------------------------------------------------------*)

open Litany

let name = "deep-nesting"

let meta =
  Rule.meta ~name ~group:Rule.Style ~stability:Rule.Stability.Nursery
    ~since:"1.0" ~fix:Rule.Never
    ~summary:"function nesting branches deeper than the configured limit"
    ~doc:
      {|A branch inside a branch inside a branch makes the reader hold
every enclosing condition at once. This rule measures how deep each
function nests its branches and reports the functions deeper than a
limit the workspace chooses.

    (rule deep-nesting (limit <n>))

Fires once per item over the limit, at its name, with the depth, the
limit, and the first line of each construct on the deepest path. An
item is a structure-level `let` binding, reached through modules,
functors, `include` and signature constraints; each member of a
`let rec … and …` is an item of its own. The depth is the greatest of
its expressions', where depth grows by one in each branch of an `if`,
in the guard and right-hand side of each case of a `match`, `function`
or `try` with two or more cases, and in the body of a `for` or
`while`.

    (* bad, under (limit 1) *)
    let classify x y =
      if x > 0 then
        if y > 0 then `Both else `First
      else `Neither

    (* good *)
    let classify x y =
      match (x > 0, y > 0) with
      | true, true -> `Both
      | true, false -> `First
      | false, _ -> `Neither

Nothing else adds depth: an `if` that is directly the `else` branch of
another stays at its parent's depth, so an `else if` chain is flat;
function literals, the function's own parameters among them, `let`,
`let*`, sequences, applications, `&&` and `||` add nothing; a `match`
with one case adds nothing, and an or-pattern is one case. Code a ppx
generated (ghost locations) adds nothing, and an inline test is no
item. Hoisting a nested closure to the top level lowers the depth, and
is the intended repair; there is no fix and no hint.

There is no default limit, and the rule is inert until a
`(rule deep-nesting (limit N))` form sets one; a form without `limit`
is a configuration error. No published reference gives a nesting
threshold: pick one from your own code, as the manual's "Size limits"
(doc/manual/rules.md) describes. Over the judged units of two
snapshots of one 1,200-unit workspace, half the measured items nest 1
deep or less, one in a hundred deeper than 3 to 4, and the deepest 5
to 7.

References: Clippy `excessive_nesting`.|}
    ~requires_options:true ()

let is_if (e : Typedtree.expression) =
  match e.exp_desc with Typedtree.Texp_ifthenelse _ -> true | _ -> false

(* [depth vb] is the greatest depth of [vb]'s expressions and the first line
   of each construct on the deepest path, outermost first. One walk: the
   current depth and path are refs, set around each branch. *)
let depth (vb : Typedtree.value_binding) =
  let best = ref 0 and best_path = ref [] in
  let depth = ref 0 and path = ref [] in
  let deeper (at : Location.t) f =
    let d = !depth and p = !path in
    depth := d + 1;
    path := at.loc_start.pos_lnum :: p;
    f ();
    depth := d;
    path := p
  in
  let default = Tast_iterator.default_iterator in
  (* A [match], [function] or [try] with [n] cases: each case one level
     deeper when there are two or more (an or-pattern is one case). *)
  let each sub (at : Location.t) n cs =
    if n >= 2 && not at.loc_ghost then
      List.iter (fun c -> deeper at (fun () -> sub.Tast_iterator.case sub c)) cs
    else List.iter (sub.Tast_iterator.case sub) cs
  in
  let defaults sub params =
    List.iter
      (fun (p : Typedtree.function_param) ->
        match p.fp_kind with
        | Typedtree.Tparam_optional_default (_, d) ->
            sub.Tast_iterator.expr sub d
        | Typedtree.Tparam_pat _ -> ())
      params
  in
  let expr sub (e : Typedtree.expression) =
    if !depth > !best then begin
      best := !depth;
      best_path := !path
    end;
    let at = e.exp_loc in
    match e.exp_desc with
    | Typedtree.Texp_function (params, Tfunction_cases { cases = cs; loc; _ })
      ->
        (* The cases carry the [function] keyword's own location: the node
           is ghost in [let f x = function …], the keyword is not. *)
        defaults sub params;
        each sub loc (List.length cs) cs
    | _ when at.loc_ghost -> default.expr sub e
    | Texp_ifthenelse (c, t, f) -> (
        sub.expr sub c;
        deeper at (fun () -> sub.expr sub t);
        match f with
        | Some f when is_if f && not f.exp_loc.loc_ghost ->
            (* [else if]: the chain stays at this depth. *)
            sub.expr sub f
        | Some f -> deeper at (fun () -> sub.expr sub f)
        | None -> ())
    | Texp_match (scrutinee, cs, effects, _) ->
        sub.expr sub scrutinee;
        let n = List.length cs + List.length effects in
        each sub at n cs;
        each sub at n effects
    | Texp_try (body, cs, effects) ->
        sub.expr sub body;
        let n = List.length cs + List.length effects in
        each sub at n cs;
        each sub at n effects
    | Texp_while (c, body) ->
        sub.expr sub c;
        deeper at (fun () -> sub.expr sub body)
    | Texp_for (_, _, lo, hi, _, body) ->
        sub.expr sub lo;
        sub.expr sub hi;
        deeper at (fun () -> sub.expr sub body)
    | _ -> default.expr sub e
  in
  (* A function literal adds nothing, so the item's own parameters need no
     stripping: [fun x y] and [fun x -> fun y] are walked through. *)
  let it = { default with Tast_iterator.expr } in
  it.expr it vb.vb_expr;
  (!best, List.rev !best_path)

let check limit ctx (vb : Typedtree.value_binding) =
  match limit with
  | None -> []
  | Some limit ->
      if not (Item_size.measured ctx vb) then []
      else
        let d, lines = depth vb in
        if d <= limit then []
        else
          let n, loc = Item_size.name vb in
          [
            Finding.v ~loc
              (Printf.sprintf "%s nests %d deep, over the limit of %d: lines %s"
                 n d limit
                 (String.concat ", " (List.map string_of_int lines)));
          ]

let rule =
  Item_size.with_limit ~name (fun limit -> Rule.binding meta (check limit)) None
