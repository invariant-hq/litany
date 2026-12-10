(*---------------------------------------------------------------------------
   Copyright (c) 2026 Invariant Systems. All rights reserved.
   SPDX-License-Identifier: ISC
  ---------------------------------------------------------------------------*)

open Litany

let meta =
  Rule.meta ~name:"quadratic-string-concat-fold" ~group:Rule.Perf ~since:"1.0"
    ~fix:Rule.Never ~summary:"string concatenation folded through (^)"
    ~doc:
      {|Folding `(^)` over a collection copies the whole accumulator for every
element: joining n segments allocates quadratically where `String.concat`
allocates the result once.

    (* bad *)  List.fold_left ( ^ ) ""
    (* good *) String.concat ""

Fires when `List.fold_left`, `List.fold_right`, `Array.fold_left`,
`Array.fold_right`, or `Seq.fold_left` resolves to its `Stdlib`
declaration with `Stdlib.(^)` as the first of one or two unlabeled
arguments — at any saturation, the partially applied `fold ( ^ )` and
`fold ( ^ ) ""` and the fully saturated three-argument call alike. A
rebound `(^)`, the eta-expanded `fun acc s -> acc ^ s`, labeled folds
(`ListLabels.fold_left ~f:( ^ )`), other operators, and Buffer
accumulation deliberately do not fire. No fix.

A loop that concatenates onto a mutable accumulator is the same fold
spelled imperatively, and copies the same way:

    (* bad *)  List.iter (fun p -> s := !s ^ p) parts
    (* good *) let b = Buffer.create 64 in List.iter (Buffer.add_string b) parts

Also fires on `s := !s ^ x` and `p.f <- p.f ^ x` — the same place (a
variable, or a field path over one) as the left operand of `Stdlib.(^)`
— lexically inside a `for` or `while` body or inside a literal `fun`
passed to an iterator (the `iter`/`iteri` of `List`, `Array`, `Seq`,
`String`, `Bytes`, `Dynarray`, and `Hashtbl.iter`, `Queue.iter`,
`Stack.iter`, the `iter2`s); this is the shape
`quadratic-string-concat-chain` cannot see, since each iteration
concatenates only once. The same assignment outside any loop, the
accumulator on the right (`s := x ^ !s`), different places on the two
sides, and a rebound `(^)` deliberately do not fire. No fix.

References: OCaml 5.5 `buffer.mli:19-21`: "It provides accumulative
concatenation of strings in linear time (instead of quadratic time
when strings are concatenated pairwise)." zanuda `string_concat_fold`
is the same check.|}
    ()

let folds =
  Pat.idents
    [
      "Stdlib.List.fold_left";
      "Stdlib.List.fold_right";
      "Stdlib.Array.fold_left";
      "Stdlib.Array.fold_right";
      "Stdlib.Seq.fold_left";
    ]

let concat_operator = Pat.ident "Stdlib.(^)"

let folded_concat =
  Pat.(
    apply folds (concat_operator ^:: nil)
    ||| apply folds (concat_operator ^:: drop ^:: nil)
    ||| apply folds (concat_operator ^:: drop ^:: drop ^:: nil))

(* The loop cell: [s := !s ^ x] or [p.f <- p.f ^ x] — the accumulator
   the left operand of (^) — lexically inside a loop. *)

let assign = Pat.(apply (ident "Stdlib.(:=)") (__ ^:: __ ^:: nil))
let deref = Pat.(apply (ident "Stdlib.(!)") (__ ^:: nil))
let left_operand = Pat.(apply (ident "Stdlib.(^)") (__ ^:: drop ^:: nil))

let self_concat u (e : Typedtree.expression) =
  let concatenated is_acc rhs =
    match Pat.run left_operand u rhs Fun.id with
    | Some l -> is_acc l
    | None -> false
  in
  match e.exp_desc with
  | Typedtree.Texp_setfield (target, lid, _, rhs) -> (
      match Place.of_expr u target with
      | Some p ->
          concatenated
            (Place.matches u (Place.dot p (Longident.last lid.txt)))
            rhs
      | None -> false)
  | _ -> (
      match Pat.run assign u e (fun r rhs -> (r, rhs)) with
      | Some (r, rhs) -> (
          match Place.of_expr u r with
          | Some p ->
              concatenated
                (fun x ->
                  match Pat.run deref u x Fun.id with
                  | Some y -> Place.matches u p y
                  | None -> false)
                rhs
          | None -> false)
      | None -> false)

let in_loop u e =
  match Loop_context.of_expr u e with
  | Some { in_loop; _ } -> in_loop
  | None -> false

let rule =
  Rule.expr meta @@ fun ctx e ->
  let u = Ctx.unit ctx in
  match Pat.run folded_concat u e () with
  | Some () ->
      [
        Finding.v ~loc:e.exp_loc
          "folding (^) copies the accumulator per element; use String.concat";
      ]
  | None ->
      if self_concat u e && in_loop u e then
        [
          Finding.v ~loc:e.exp_loc
            "(^) copies the accumulated string at every iteration; use a \
             Buffer or String.concat";
        ]
      else []
