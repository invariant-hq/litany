(*---------------------------------------------------------------------------
   Copyright (c) 2026 Invariant Systems. All rights reserved.
   SPDX-License-Identifier: ISC
  ---------------------------------------------------------------------------*)

open Litany

let meta =
  Rule.meta ~name:"manual-boolean-operator" ~group:Rule.Style ~since:"1.0"
    ~fix:Rule.Sometimes
    ~summary:"if with one boolean-literal branch spells an operator longhand"
    ~doc:
      {|An `if` with exactly one boolean-literal branch spells a boolean
operator in longhand: `if c then true else e` is `c || e`, `then false
else e` is `not c && e`, `then e else true` is `not c || e`, and `then
e else false` is `c && e`. Every rewrite preserves evaluation order and
effects.

    (* bad *)  if found then true else retry ()
    (* good *) found || retry ()

Fires when the condition is not itself a boolean literal (that is
suspicious-literal-condition's finding), exactly one branch is a
boolean literal by predefined-constructor identity, and the surviving
branch is an operand. A surviving branch that is control flow — an
`if`, a `match` or `try`, a `let` of any kind, a sequence, or an arm
that diverges (`raise`, `failwith`, `invalid_arg`, `exit`,
`assert false`) — does not fire, and neither does an `if` that is itself the
`else` branch of another `if`: both are the else-if ladder
(`if i = n then true else if s.[i] = ' ' then false else scan (i + 1)`),
where the rewrite folds an arm into an operand or respells one rung and
leaves the ladder standing. Two-literal branches are redundant-if-bool's,
and integer 0/1 branches and user-defined `True`/`False` constructors
deliberately do not fire.

The ladder and control-flow exclusions exist because, in real code, 296
of 342 sightings of the wider shape were scanning-loop ladders —
`if i = len then true else if … then false else aux (i + 1)` — where
the operator rewrite is a side-grade that folds match-, let-, and
multi-line arms into `||`/`&&` operands. Style, off by default: this is
a house idiom, not a defect. The fix performs the table's rewrite from
the condition's and surviving branch's source, parenthesizing
non-atomic operands. A negated cell folds the negation into a condition
that already has one: `not x` gives `x`, never `not (not x)`, and
`a <> b` gives `a = b` (`a != b` gives `a == b`), the same function on
every pair, `nan` included. Every cell writes `not`, `&&`, `||`, `=`
or `==` — spellings
that resolve in the fix site's scope, which the rule never checked — so
all fixes are unsafe, applied only under `--fix --unsafe`. The replacement is an infix expression, and an
`if` may legally sit unparenthesized as the right operand of an infix
operator (`a && if c then true else e`), where the bare rewrite would
re-associate — `a && c || e` is `(a && c) || e`, a silent behavior
change; when the `if` is an application's trailing operand the fix
parenthesizes the rewrite (`a && (c || e)`), and an `if` already
parenthesized keeps its parentheses. A standalone `if`, or one that is a
`let` body, takes the bare rewrite.

References: Clippy `ifs_as_logical_ops`; camelot `IfToOr`, `IfToAnd`,
`IfToAndInv`, `IfToOrInv`; zanuda `if_bool`.|}
    ()

let with_else = Pat.(if_ __ __ (some __))
let literal u e = Pat.run Pat.(ebool __) u e Fun.id

(* Any application's unlabeled, evaluated arguments — optional ones
   skipped, so an operator carrying an [?opt] parameter is still an
   application whose trailing operand is found. *)
let application = Pat.(apply_opt drop __)

(* [trailing_operand u target] is [true] iff [target] is the last argument
   of an application somewhere in [u]'s typedtree — the one parent under
   which an unparenthesized [if] is legal yet not trailing-open to the
   end of its construct: the right operand of an infix operator
   ([a && if c then true else e]), where a bare infix rewrite
   re-associates. The parent context the dispatch callback does not carry,
   recovered by a [Tast_iterator] walk of the same tree the engine
   dispatches ([Unit.implementation]), so physical identity decides.
   Pruned to expressions whose span encloses [target]'s — a ghost span
   cannot prune — and run only at the rare fix-emitting nodes. *)
let trailing_operand u (target : Typedtree.expression) =
  let found = ref false in
  let encloses (outer : Location.t) =
    outer.loc_ghost
    || outer.loc_start.pos_cnum <= target.exp_loc.loc_start.pos_cnum
       && target.exp_loc.loc_end.pos_cnum <= outer.loc_end.pos_cnum
  in
  let last_is_target args =
    match List.rev args with last :: _ -> last == target | [] -> false
  in
  let default = Tast_iterator.default_iterator in
  let iterator =
    {
      default with
      Tast_iterator.expr =
        (fun sub (ex : Typedtree.expression) ->
          if (not !found) && encloses ex.exp_loc then begin
            (match Pat.run application u ex last_is_target with
            | Some true -> found := true
            | Some false | None -> ());
            if not !found then default.expr sub ex
          end);
    }
  in
  iterator.structure iterator (Unit.implementation u);
  !found

(* [replacement u e text] is the infix [text] prepared to replace [e]'s
   whole location: the author's pair restored when [e] was delimited
   ([Unit.delimited]), a new pair added when [e] is an application's
   trailing operand, and bare otherwise — a [let] body or a standalone
   [if] is not over-wrapped. *)
let replacement u (e : Typedtree.expression) text =
  if (not (Unit.parenthesized u e)) && trailing_operand u e then
    "(" ^ text ^ ")"
  else Unit.delimited u e text

(* A call that never returns in the surviving branch: [c || failwith
   "broken"] is control flow spelled as an operand. *)
let diverges =
  Pat.(
    apply
      (idents
         [
           "Stdlib.raise";
           "Stdlib.raise_notrace";
           "Stdlib.failwith";
           "Stdlib.invalid_arg";
           "Stdlib.exit";
         ])
      (__ ^:: nil))

(* [compound u b] is [true] when the surviving branch [b] is control flow
   rather than an operand: another [if] (the else-if ladder), a [match]
   or [try], a [let] of any kind, a sequence, or an arm that diverges
   ([raise], [failwith], [invalid_arg], [exit], [assert false] — the
   only [assert] that can be a [bool]). Folding such an arm into
   [||]/[&&] is the side-grade the page describes, so those sightings do
   not fire. *)
let compound u (b : Typedtree.expression) =
  match b.exp_desc with
  | Typedtree.Texp_ifthenelse _ | Typedtree.Texp_match _
  | Typedtree.Texp_try _ | Typedtree.Texp_let _ | Typedtree.Texp_letop _
  | Typedtree.Texp_struct_item _ (* let module / exception / open *)
  | Typedtree.Texp_sequence _ | Typedtree.Texp_assert _ ->
      true
  | _ -> Pat.run diverges u b (fun _ -> ()) <> None

let negated = Pat.(apply (ident "Stdlib.not") (__ ^:: nil))

(* The two inequalities whose negation is another stdlib operator on
   the same operands: [not (a <> b)] is [a = b] and [not (a != b)] is
   [a == b] — the same functions, [nan] included ([<>] and [=] answer
   opposite on every pair). The orderings are not: [not (x < y)] holds
   for a [nan] where [x >= y] does not. *)
let unequal =
  [
    (Pat.(apply (ident "Stdlib.(<>)") (__ ^:: __ ^:: nil)), " = ");
    (Pat.(apply (ident "Stdlib.(!=)") (__ ^:: __ ^:: nil)), " == ");
  ]

(* [negation u c] is the source of [not c] with the negation folded in —
   [x] for [not x], the complementary operator for an inequality — and
   [not c] otherwise. *)
let negation u c =
  match Pat.run negated u c Fun.id with
  | Some x -> Unit.splice u x
  | None -> (
      match
        List.find_map
          (fun (p, eq) -> Pat.run p u c (fun a b -> (a, eq, b)))
          unequal
      with
      | Some (a, eq, b) -> (
          match (Unit.splice u a, Unit.splice u b) with
          | Some a, Some b -> Some (a ^ eq ^ b)
          | None, _ | _, None -> None)
      | None -> Option.map (fun c -> "not " ^ c) (Unit.splice u c))

(* [else_rung u target] is [true] iff [target] is the [else] branch of an
   enclosing [if] — a rung of an else-if ladder, whose operator rewrite
   leaves the ladder standing with one rung spelled differently. Same
   parent-recovery walk as [trailing_operand], run only at the rare
   would-fire nodes. *)
let else_rung u (target : Typedtree.expression) =
  let found = ref false in
  let encloses (outer : Location.t) =
    outer.loc_ghost
    || outer.loc_start.pos_cnum <= target.exp_loc.loc_start.pos_cnum
       && target.exp_loc.loc_end.pos_cnum <= outer.loc_end.pos_cnum
  in
  let default = Tast_iterator.default_iterator in
  let iterator =
    {
      default with
      Tast_iterator.expr =
        (fun sub (ex : Typedtree.expression) ->
          if (not !found) && encloses ex.exp_loc then begin
            (match ex.exp_desc with
            | Typedtree.Texp_ifthenelse (_, _, Some els) when els == target ->
                found := true
            | _ -> ());
            if not !found then default.expr sub ex
          end);
    }
  in
  iterator.structure iterator (Unit.implementation u);
  !found

let rule =
  Rule.expr meta @@ fun ctx e ->
  let u = Ctx.unit ctx in
  match Pat.run with_else u e (fun c t els -> (c, t, els)) with
  | None -> []
  | Some (c, t, els) -> (
      if literal u c <> None then []
      else
        (* Per shape: message, title, surviving branch, rewrite from the
           condition's and branch's slices. Every cell splices `not`,
           `&&`, or `||`, which resolve in the fix site's scope the rule
           never checked, so every fix is Unsafe.
           Two-literal shapes are redundant-if-bool's. *)
        let found =
          match (literal u t, literal u els) with
          | Some true, None ->
              Some
                ( "if c then true else e is longhand for c || e",
                  "combine with ||",
                  els,
                  false,
                  " || " )
          | Some false, None ->
              Some
                ( "if c then false else e is longhand for not c && e",
                  "combine with &&",
                  els,
                  true,
                  " && " )
          | None, Some true ->
              Some
                ( "if c then e else true is longhand for not c || e",
                  "combine with ||",
                  t,
                  true,
                  " || " )
          | None, Some false ->
              Some
                ( "if c then e else false is longhand for c && e",
                  "combine with &&",
                  t,
                  false,
                  " && " )
          | Some _, Some _ | None, None -> None
        in
        match found with
        | None -> []
        | Some (_, _, branch, _, _) when compound u branch || else_rung u e ->
            []
        | Some (m, title, branch, negate, op) ->
            let cond = if negate then negation u c else Unit.splice u c in
            let fix =
              match (cond, Unit.splice u branch) with
              | Some c, Some b ->
                  Some
                    (Fix.unsafe_replace e.exp_loc
                       (replacement u e (c ^ op ^ b))
                       ~title)
              | None, _ | _, None -> None
            in
            [ Finding.v ?fix ~loc:e.exp_loc m ])
