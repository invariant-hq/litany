(*---------------------------------------------------------------------------
   Copyright (c) 2026 Invariant Systems. All rights reserved.
   SPDX-License-Identifier: ISC
  ---------------------------------------------------------------------------*)

open Litany

let meta =
  Rule.meta ~name:"suspicious-literal-condition" ~group:Rule.Suspicious
    ~since:"1.0" ~fix:Rule.Never
    ~summary:
      "if over a literal condition, or && / || made constant by a literal"
    ~doc:
      {|A literal `true`/`false` condition makes one branch dead and the
`if` a lie — almost always a debugging leftover or an unfinished edit.
The same holds one level down: a literal `false` operand of `&&`, or a
literal `true` operand of `||`, absorbs the operation — `ready || true`
is `true` whatever `ready` is, so the condition it feeds is a constant
written to look like a test.

    (* bad *)  if false then log_debug state
    (* bad *)  if ready || true then start ()
    (* good *) delete the branch, or name the flag it was meant to test

Fires on `if` whose condition is the boolean literal itself, and on any
application of `Stdlib.(&&)` with a literal `false` operand or
`Stdlib.(||)` with a literal `true` operand, on either side and to
exactly two unlabeled arguments — both by predefined-constructor
identity. The operator case fires wherever the operation sits (an `if`
or `while` condition, a guard, a `let`): its value is constant there
too, and the other operand's effects, if any, still run only when the
literal is on the right. The neutral literal (`x && true`,
`false || x`) is redundant-boolean-operator's finding, never this
rule's. Named flags (`let debug = true … if debug`) deliberately do not
fire — there is no constant propagation — and neither do runtime
conditions, `while true` (the idiomatic infinite loop, structurally not
an `if`), two-literal operations without an absorbing operand
(`true && true`), shadowed operators, or two-case matches on a boolean
(redundant-match-bool's business). No automatic fix.

References: ESLint `no-constant-condition` is the same check.|}
    ()

let if_true = Pat.(if_ (ebool (cst true)) drop drop)
let if_false = Pat.(if_ (ebool (cst false)) drop drop)

(* The absorbing cells: [&&] with a literal [false] operand, [||] with a
   literal [true] one, on either side. The neutral cells are
   redundant-boolean-operator's. *)
let conjunction = Pat.(apply (ident "Stdlib.(&&)") (__ ^:: __ ^:: nil))
let disjunction = Pat.(apply (ident "Stdlib.(||)") (__ ^:: __ ^:: nil))
let is_literal u b e = Pat.run Pat.(ebool (cst b)) u e () <> None

let absorbed u ~absorbing l r =
  is_literal u absorbing l || is_literal u absorbing r

let rule =
  Rule.expr
    ~first:
      [
        Pat.first if_true;
        Pat.first if_false;
        Pat.first conjunction;
        Pat.first disjunction;
      ]
    meta
  @@ fun ctx e ->
  let u = Ctx.unit ctx in
  match Pat.run if_true u e () with
  | Some () -> [ Finding.v ~loc:e.exp_loc "condition is literally true" ]
  | None -> (
      match Pat.run if_false u e () with
      | Some () -> [ Finding.v ~loc:e.exp_loc "condition is literally false" ]
      | None -> (
          match Pat.run conjunction u e (absorbed u ~absorbing:false) with
          | Some true ->
              [
                Finding.v ~loc:e.exp_loc
                  "&& with a literal false operand is always false";
              ]
          | Some false | None -> (
              match Pat.run disjunction u e (absorbed u ~absorbing:true) with
              | Some true ->
                  [
                    Finding.v ~loc:e.exp_loc
                      "|| with a literal true operand is always true";
                  ]
              | Some false | None -> [])))
