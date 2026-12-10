(*---------------------------------------------------------------------------
   Copyright (c) 2026 Invariant Systems. All rights reserved.
   SPDX-License-Identifier: ISC
  ---------------------------------------------------------------------------*)

open Litany

let meta =
  Rule.meta ~name:"redundant-not-not" ~group:Rule.Style ~since:"1.0"
    ~fix:Rule.Sometimes ~summary:"double boolean negation"
    ~doc:
      {|`not (not e)` is `e`: `not` is total and effect-free, and `e` is
evaluated exactly once in both forms, so the double negation is pure
noise — usually sediment from mechanical edits.

    (* bad *)  not (not ready)
    (* good *) ready

Fires when both applications resolve to `Stdlib.not` or
`Stdlib.Bool.not`, in any combination; `not @@ not x` collapses to
direct applications in the typedtree and fires too. A stack of
negations reports once, at its outermost `not`, and its fix keeps the
stack's parity: `not (not (not (not x)))` becomes `x`, and
`not (not (not x))` becomes its innermost `not x`. Single negations,
shadowed or rebound
`not`, `lnot` (integer complement), and functions that merely rhyme
deliberately do not fire. The fix replaces the whole application with
the operand, parenthesized unless atomic; it ships only when the
operand's source slices cleanly and no comment sits between the
negations.

References: staticcheck `SA4013`; Ruff `SIM208`; ESLint
`no-extra-boolean-cast`; Credo `DoubleBooleanNegation` (opt-in).|}
    ()

let message = "double negation is redundant"
let nots = Pat.idents [ "Stdlib.not"; "Stdlib.Bool.not" ]
let negation = Pat.(apply nots (__ ^:: nil))
let operand u e = Pat.run negation u e Fun.id

(* [chain u e] is the negations stacked from [e] down, outermost first,
   and the operand under the last one. *)
let chain u e =
  let rec go acc e =
    match operand u e with
    | Some x -> go (e :: acc) x
    | None -> (List.rev acc, e)
  in
  go [] e

(* [negated u target] is [true] iff [target] is the operand of a negation
   somewhere in [u]'s typedtree — the parent context the dispatch
   callback does not carry, recovered by a [Tast_iterator] walk of the
   tree the engine dispatches, so physical identity decides. Pruned to
   expressions whose span encloses [target]'s, and run only at the rare
   double negations. *)
let negated u (target : Typedtree.expression) =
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
            (match operand u ex with
            | Some x when x == target -> found := true
            | Some _ | None -> ());
            if not !found then default.expr sub ex
          end);
    }
  in
  iterator.structure iterator (Unit.implementation u);
  !found

(* One finding per stack of negations, at its outermost one; the fix
   keeps the stack's parity. An even stack is its operand; an odd one is
   its innermost negation, spliced as the author wrote it — the [not]
   kept is one the match resolved, never a new spelling. *)
let rule =
  Rule.expr meta @@ fun ctx e ->
  let u = Ctx.unit ctx in
  match chain u e with
  | (_ :: _ :: _ as stack), x when not (negated u e) ->
      let kept =
        if List.length stack mod 2 = 0 then x
        else List.nth stack (List.length stack - 1)
      in
      let fix =
        Option.bind (Unit.splice u kept) (fun src ->
            if Unit.keeps_comments u e.exp_loc src then
              Some
                (Fix.safe_replace e.exp_loc src
                   ~title:"drop the double negation")
            else None)
      in
      [ Finding.v ?fix ~loc:e.exp_loc message ]
  | _ -> []
