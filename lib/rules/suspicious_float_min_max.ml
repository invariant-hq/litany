(*---------------------------------------------------------------------------
   Copyright (c) 2026 Invariant Systems. All rights reserved.
   SPDX-License-Identifier: ISC
  ---------------------------------------------------------------------------*)

open Litany

let meta =
  Rule.meta ~name:"suspicious-float-min-max" ~group:Rule.Suspicious
    ~stability:Rule.Stability.Nursery ~since:"1.0" ~fix:Rule.Sometimes
    ~summary:"polymorphic min or max passed as a float function"
    ~doc:
      {|`Stdlib.max` is `if x >= y then x else y`, and its result is
unspecified when an argument is `nan`. Passed to a fold over floats, it
drops a `nan` accumulator at the next element: a `nan` survives only when
it comes last, so a maximum error or a minimum score computed this way
silently ignores the one value that says something went wrong.
`Float.max` and `Float.min` return `nan` when either argument is `nan`.

    (* bad *)  Array.fold_left max 0. errors     (* [|1.; nan; 2.|] gives 2. *)
    (* good *) Array.fold_left Float.max 0. errors

Fires on an identifier resolving to `Stdlib.min` or `Stdlib.max` — or
`Repr.min` or `Repr.max` to its `Stdlib.Repr` one — passed
as an argument of an application whose arguments are all unlabeled, when
its type at that use takes `float` (the instantiated type, not the
declared `'a`). Direct calls (the literal-first clamp `max 0. x`
already returns a `nan` `x`; `max x 0.`, which does not, is a recorded
false negative), uses at `int` or any other type, a type abbreviation over
`float` (not expanded), a polymorphic helper instantiated at `float`
only by its caller, a shadowed `min`/`max`, `Float.min`/`Float.max`
themselves, labeled arguments (`ListLabels.fold_left ~f:max`), and a
lambda wrapper (`fun acc x -> max acc x`) deliberately do not fire.

The fix rewrites the identifier to `Float.max` or `Float.min`, when
`Float` resolves to the stdlib's at the site. It is Unsafe: it changes
the result on `nan`, which is the point, and on signed zeros, where
`Stdlib.min 0. (-0.)` is `0.` (the first argument wins a tie) and
`Float.min 0. (-0.)` is `-0.`. Where `nan` should be skipped rather than
propagated, write `Float.max_num`/`Float.min_num` by hand.

References: OCaml 5.5 stdlib, `repr.mli:61-69` (`Stdlib.min` and
`Stdlib.max` are its aliases): "The result is unspecified if one of the
arguments contains the float value {!Stdlib.nan}." `float.mli:450-459`:
"It returns [nan] when [x] or [y] is [nan]. Moreover [min (-0.) (+0.) =
-0.]". Run on 5.5.2, `Array.fold_left max 0. [|1.; nan; 2.|]` is `2.`
and `Array.fold_left min infinity [|3.; nan; 1.|]` is `1.`.|}
    ()

let maximum = Pat.idents ("Stdlib.max" :: Stdlib_repr.max)
let minimum = Pat.idents ("Stdlib.min" :: Stdlib_repr.min)
let call = Pat.(apply drop __)

(* The instantiated type at the use: [min]/[max] at [float] has type
   [float -> float -> float] here, whatever its declaration says. Since
   OCaml 5.5 an arrow's argument type is a [Tpoly] node, trivial here
   (the [suspicious-transposable-arguments] precedent). *)
let at_float (e : Typedtree.expression) =
  match Types.get_desc e.exp_type with
  | Types.Tarrow (_, a, _, _) -> (
      let a =
        match Types.get_desc a with Types.Tpoly (body, _) -> body | _ -> a
      in
      match Types.get_desc a with
      | Types.Tconstr (p, [], _) -> Path.same p Predef.path_float
      | _ -> false)
  | _ -> false

let finding u (arg : Typedtree.expression) name =
  let fix =
    let spelling = "Float." ^ name in
    if Unit.resolves u ~at:arg spelling ("Stdlib." ^ spelling) then
      Some
        (Fix.unsafe_replace arg.exp_loc spelling
           ~title:("use " ^ spelling ^ " (returns nan on a nan argument)"))
    else None
  in
  Finding.v ?fix ~loc:arg.exp_loc
    (name
   ^ " on floats is unspecified on nan (a fold drops a nan unless it comes \
      last); Float." ^ name ^ " returns nan")

let check u (arg : Typedtree.expression) =
  match arg.exp_desc with
  | Typedtree.Texp_ident _ when at_float arg ->
      if Pat.run maximum u arg () <> None then [ finding u arg "max" ]
      else if Pat.run minimum u arg () <> None then [ finding u arg "min" ]
      else []
  | _ -> []

let rule =
  Rule.expr meta @@ fun ctx e ->
  let u = Ctx.unit ctx in
  match e.exp_desc with
  | Typedtree.Texp_apply _ -> (
      match Pat.run call u e Fun.id with
      | Some args -> List.concat_map (check u) args
      | None -> [])
  | _ -> []
