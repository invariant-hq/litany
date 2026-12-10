(*---------------------------------------------------------------------------
   Copyright (c) 2026 Invariant Systems. All rights reserved.
   SPDX-License-Identifier: ISC
  ---------------------------------------------------------------------------*)

open Litany

let meta =
  Rule.meta ~name:"redundant-boolean-operator" ~group:Rule.Style ~since:"1.0"
    ~fix:Rule.Never ~summary:"boolean operator with a constant operand"
    ~doc:
      {|A `&&` or `||` with its neutral literal as an operand computes
nothing the other operand does not already say: `x && true` is `x`,
`true && x` is `x`, `false || x` is `x`, `x || false` is `x`.

    (* bad *)  enabled && true
    (* good *) enabled

Fires when `&&` or `||` resolves to its `Stdlib` declaration, is applied
to exactly two unlabeled arguments, and exactly one operand is the
operator's neutral literal — `true` for `&&`, `false` for `||` — on
either side. Dropping the operator then preserves both the value and
what runs, whatever the other operand does. The absorbing literal
(`e && false`, `false && e`, `e || true`, `true || e`) makes the whole
operation a constant: that is suspicious-literal-condition's finding,
not a redundancy, and never fires here. Shadowed operators and
two-constant operations deliberately do not fire. No fix.

References: camelot `RedundantAnd` and `RedundantOr`.|}
    ()

let conjunction = Pat.(apply (ident "Stdlib.(&&)") (__ ^:: __ ^:: nil))
let disjunction = Pat.(apply (ident "Stdlib.(||)") (__ ^:: __ ^:: nil))

(* The value of a literally written [true]/[false] at the predefined
   [bool] — [None] otherwise ([Pat.ebool]'s predefined-constructor
   identity; rules never destructure [constructor_description]
   themselves). *)
let bool_literal u e = Pat.run Pat.(ebool __) u e Fun.id

(* [neutral] is the operator's neutral element: [true] for [&&], [false]
   for [||]. Exactly one operand is a literal, and it is the neutral one:
   on either side, dropping it keeps the value and what runs. The
   absorbing literal is suspicious-literal-condition's. *)
let redundant u ~neutral l r =
  match (bool_literal u l, bool_literal u r) with
  | Some c, None | None, Some c -> Bool.equal c neutral
  | Some _, Some _ | None, None -> false

let rule =
  Rule.expr ~first:[ Pat.first conjunction; Pat.first disjunction ] meta
  @@ fun ctx e ->
  let u = Ctx.unit ctx in
  let fires =
    match Pat.run conjunction u e (redundant u ~neutral:true) with
    | Some true -> true
    | Some false | None -> (
        match Pat.run disjunction u e (redundant u ~neutral:false) with
        | Some true -> true
        | Some false | None -> false)
  in
  if fires then
    [
      Finding.v ~loc:e.exp_loc
        "boolean operator has a redundant constant operand";
    ]
  else []
