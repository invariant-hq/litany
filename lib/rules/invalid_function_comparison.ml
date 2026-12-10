(*---------------------------------------------------------------------------
   Copyright (c) 2026 Invariant Systems. All rights reserved.
   SPDX-License-Identifier: ISC
  ---------------------------------------------------------------------------*)

open Litany

let meta =
  Rule.meta ~name:"invalid-function-comparison" ~group:Rule.Correctness
    ~since:"1.0" ~fix:Rule.Never
    ~summary:"structural comparison with a function operand"
    ~doc:
      {|Structural comparison cannot compare closures. `=`, `<>`, `<`, `>`,
`<=`, `>=`, `min`, and `max` raise `Invalid_argument "compare: functional
value"` at run time — even when both operands are the same closure;
`compare` returns `0` on the same closure and raises on distinct ones, so
its only non-raising use is an identity test that `==` states directly.

    (* bad *)  if on_change = default_handler then …
    (* good *) compare a key the handlers carry, or hold the handler in a
               mutable cell and compare the cells with `==`

Fires when `=`, `<>`, `<`, `>`, `<=`, `>=`, `compare`, `min`, or `max`
resolves to its `Stdlib` declaration — or `Repr.equal`,
`Repr.compare`, `Repr.min`, or `Repr.max` to its `Stdlib.Repr` one — is
applied to exactly two unlabeled arguments, and an operand's type is a
function arrow. Shadowed or rebound comparisons, physical equality,
partial applications, operands whose arrow type hides behind an
abbreviation, and the `compare` inside `List.mem`, `List.assoc` and kin
(`List.mem f [f]` is `true`; it raises only once a distinct closure is
compared) deliberately do not fire. No fix: a meaningful comparison needs
domain-specific intent.

References: OCaml 5.5 stdlib, `repr.mli:38`: "Equality between functional
values raises [Invalid_argument]."|}
    ()

let structural =
  Pat.idents
    ([
       "Stdlib.(=)";
       "Stdlib.(<>)";
       "Stdlib.(<)";
       "Stdlib.(>)";
       "Stdlib.(<=)";
       "Stdlib.(>=)";
       "Stdlib.compare";
       "Stdlib.min";
       "Stdlib.max";
     ]
    @ Stdlib_repr.equal @ Stdlib_repr.compare @ Stdlib_repr.min
    @ Stdlib_repr.max)

let comparison = Pat.(apply structural (__ ^:: __ ^:: nil))

let is_function (e : Typedtree.expression) =
  match Types.get_desc e.exp_type with Types.Tarrow _ -> true | _ -> false

let rule =
  Rule.expr ~first:[ Pat.first comparison ] meta @@ fun ctx e ->
  let u = Ctx.unit ctx in
  match Pat.run comparison u e (fun l r -> is_function l || is_function r) with
  | Some true ->
      [
        Finding.v ~loc:e.exp_loc "structural comparison has a function operand";
      ]
  | Some false | None -> []
