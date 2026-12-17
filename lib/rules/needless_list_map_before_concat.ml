(*---------------------------------------------------------------------------
   Copyright (c) 2026 Invariant Systems. All rights reserved.
   SPDX-License-Identifier: ISC
  ---------------------------------------------------------------------------*)

open Litany

let meta =
  Rule.meta ~name:"needless-list-map-before-concat" ~group:Rule.Perf
    ~since:"1.0" ~fix:Rule.Sometimes
    ~summary:"List.map feeding concatenation builds an intermediate list"
    ~doc:
      {|`List.concat (List.map f xs)` builds a complete intermediate list of
lists only for the concatenation to traverse and discard it;
`List.concat_map f xs` fuses the two passes. It is also tail-recursive,
where `List.concat` takes stack for each list it joins.

    (* bad *)  List.concat (List.map f xs)
    (* good *) List.concat_map f xs

Fires only when the concatenation (`List.concat` or `List.flatten`) and
`List.map` resolve to their `Stdlib` declarations and the two-argument
map application feeds the concatenation directly — including
`List.map f xs |> List.concat`, which the compiler collapses into that
shape. Shadowed or let-rebound names, `List.concat_map` itself, partial
applications (`xs |> List.map f |> List.concat` leaves one), and
anything between the map and the concatenation deliberately do not fire.
All 27 sightings reviewed in real code were exactly the bad shape.

The fix rewrites to `List.concat_map f xs`. It is safe: both forms
evaluate `xs`, then `f`, apply `f` once per element, front to back, and
return the same list. `List.concat_map` is spelled as it resolves at the
call, `Stdlib.List.concat_map` under a local `List`. The finding ships no
fix where the rewrite would delete a comment, or a type annotation or
attribute written on `List.concat`, `List.map` or the map's result.

References: OCaml 5.5 stdlib, `list.mli:215-216`: "[concat_map f l] gives
the same result as {!concat}[ (]{!map}[ f l)]. Tail-recursive.";
`list.mli:121-125`, on `concat`: "Not tail-recursive (length of the
argument + length of the longest sub-list)." HLint
README: "you should always replace a combination of `concat` and `map`
with `concatMap`"; Clippy `map_flatten`; elm-review-simplify.|}
    ()

let shape =
  Pat.(
    apply
      (as__ (idents [ "Stdlib.List.concat"; "Stdlib.List.flatten" ]))
      (as__ (apply (as__ (ident "Stdlib.List.map")) (__ ^:: __ ^:: nil))
      ^:: nil))

let concat_map = Fix.value "Stdlib.List.concat_map"

(* No annotation or attribute, which the rewrite would drop with the node. *)
let plain (e : Typedtree.expression) = e.exp_extra = [] && e.exp_attributes = []

let fix u (e : Typedtree.expression) ~dropped ~f ~xs =
  if List.for_all plain dropped then
    let space = Fix.tok " " in
    let pieces =
      (Fix.name concat_map :: space :: Unit.operand u f)
      @ (space :: Unit.operand u xs)
    in
    Some
      (Fix.safe e.exp_loc (Unit.delimit u e pieces) ~title:"use List.concat_map")
  else None

let rule =
  Rule.expr ~first:[ Pat.first shape ] meta @@ fun ctx e ->
  let u = Ctx.unit ctx in
  match
    Pat.run shape u e (fun concat mapped map f xs ->
        fix u e ~dropped:[ concat; mapped; map ] ~f ~xs)
  with
  | None -> []
  | Some fix ->
      [
        Finding.v ?fix ~loc:e.exp_loc
          "List.map immediately before list concatenation creates an \
           intermediate list";
      ]
