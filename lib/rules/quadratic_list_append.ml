(*---------------------------------------------------------------------------
   Copyright (c) 2026 Invariant Systems. All rights reserved.
   SPDX-License-Identifier: ISC
  ---------------------------------------------------------------------------*)

open Litany

let meta =
  Rule.meta ~name:"quadratic-list-append" ~group:Rule.Perf ~since:"1.0"
    ~fix:Rule.Never
    ~summary:"list append folded with the accumulator on the left"
    ~doc:
      {|`(@)` copies its left operand and shares its right. A fold whose
accumulator sits on the left of `(@)` therefore copies everything
accumulated so far at every step — quadratic in the total length where
`List.concat` and `List.concat_map` are linear.

    (* bad *)  List.fold_left (fun acc x -> acc @ [f x]) [] xs
    (* good *) List.concat_map (fun x -> [f x]) xs

Fires when `List.fold_left`, `Array.fold_left`, or `Seq.fold_left`
resolves to its `Stdlib` declaration with `Stdlib.(@)`/`List.append` —
or a two-parameter lambda appending with its accumulator (first)
parameter on the left — as the first unlabeled argument, at any
saturation up to three; and when `List.fold_right`/`Array.fold_right`
takes a lambda with its accumulator (second) parameter on the left, the
quadratic reversal. `List.fold_right (@) xss []` is **linear** — each
element is copied once; it is `List.concat` itself — and deliberately
does not fire, and neither do element-on-the-left lambdas, consing,
rebound operators, or labeled folds. The recursive spelling
(`rev xs @ [x]`) is a recorded false negative.

The same copy hides in a loop that appends to a mutable accumulator:

    (* bad *)  for i = 0 to n - 1 do tracks := !tracks @ [ track i ] done
    (* good *) cons in the loop and List.rev once after it, or a Queue or
               Dynarray

Also fires on `r := !r @ [e]` and `p.f <- p.f @ [e]` — the same place
(a variable, or a field path over one) on both sides, `Stdlib.(@)` or
`List.append`, a list literal as the right operand — lexically inside a
`for` or `while` body or inside a literal `fun` passed to an iterator
(`List`, `Array`, `Seq`, `String`, `Bytes`, `Dynarray` `iter`/`iteri`,
`List.iter2`, `Array.iter2`, `Seq.iter2`, `Hashtbl.iter` and its functor
instances, `Queue.iter`, `Stack.iter`); a closure defined inside such a
body counts as inside it. The same assignment outside any loop (one
append per registration) and the guarded form under a condition that
tests membership in the accumulated list
(`if not (List.mem a !l) then l := !l @ [a]`, also `List.memq`,
`List.exists`, `List.mem_assoc`, either branch — already linear per
insert, the "intern in first-seen order" helper) deliberately do not
fire; neither do a non-literal right operand, the accumulator on the
right, different places on the two sides, nor labeled iterators. No fix:
the rewrites restructure the expression; the message names them.

References: Ruff `RUF017` (quadratic-list-summation).|}
    ()

let append_names = [ "Stdlib.(@)"; "Stdlib.List.append" ]
let append_operator = Pat.idents append_names

let left_folds =
  Pat.idents
    [
      "Stdlib.List.fold_left"; "Stdlib.Array.fold_left"; "Stdlib.Seq.fold_left";
    ]

let right_folds =
  Pat.idents [ "Stdlib.List.fold_right"; "Stdlib.Array.fold_right" ]

(* The fold's first unlabeled argument, at saturations one to three —
   the quadratic-string-concat-fold shape. *)
let fold_arg folds =
  Pat.(
    apply folds (__ ^:: nil)
    ||| apply folds (__ ^:: drop ^:: nil)
    ||| apply folds (__ ^:: drop ^:: drop ^:: nil))

let left_fold_arg = fold_arg left_folds
let right_fold_arg = fold_arg right_folds

(* A two-parameter lambda whose body appends with a bare variable on the
   left: [fun acc x -> acc @ E]. Which parameter that variable must be is
   the fold direction's accumulator — checked in rule code. *)
let appending_lambda =
  Pat.(
    fun_body
      (param pvar ^:: param pvar ^:: nil)
      (apply (idents append_names) (var ^:: drop ^:: nil)))

let is_append_operator u f = Option.is_some (Pat.run append_operator u f ())

let lambda_accumulates ~acc_first u f =
  match
    Pat.run appending_lambda u f (fun p q left ->
        Path.same left (Path.Pident (if acc_first then p else q)))
  with
  | Some fires -> fires
  | None -> false

(* The loop cell: [r := !r @ [e]] or [p.f <- p.f @ [e]] — one place on
   both sides, a list literal on the right — lexically inside a loop. *)

let assign = Pat.(apply (ident "Stdlib.(:=)") (__ ^:: __ ^:: nil))
let deref = Pat.(apply (ident "Stdlib.(!)") (__ ^:: nil))
let append_parts = Pat.(apply (idents append_names) (__ ^:: __ ^:: nil))
let tail_of = Pat.(econs drop __)

let rec is_list_literal u e =
  Pat.run Pat.enil u e () <> None
  ||
  match Pat.run tail_of u e Fun.id with
  | Some tl -> is_list_literal u tl
  | None -> false

let membership =
  Pat.(
    apply
      (idents
         [
           "Stdlib.List.mem";
           "Stdlib.List.memq";
           "Stdlib.List.exists";
           "Stdlib.List.mem_assoc";
         ])
      (drop ^:: __ ^:: nil))

(* [self_append u e] is [Some is_acc] when [e] appends a list literal to
   a place and stores the result back in it; [is_acc x] recognizes the
   accumulated list ([!r], or [p.f]) elsewhere. *)
let self_append u (e : Typedtree.expression) =
  let appended is_acc rhs =
    match Pat.run append_parts u rhs (fun l r -> (l, r)) with
    | Some (l, r) when is_acc l && is_list_literal u r -> Some is_acc
    | Some _ | None -> None
  in
  match e.exp_desc with
  | Typedtree.Texp_setfield (target, lid, _, rhs) -> (
      match Place.of_expr u target with
      | Some p ->
          appended (Place.matches u (Place.dot p (Longident.last lid.txt))) rhs
      | None -> None)
  | _ -> (
      match Pat.run assign u e (fun r rhs -> (r, rhs)) with
      | Some (r, rhs) -> (
          match Place.of_expr u r with
          | Some p ->
              let is_acc x =
                match Pat.run deref u x Fun.id with
                | Some y -> Place.matches u p y
                | None -> false
              in
              appended is_acc rhs
          | None -> None)
      | None -> None)

(* Inside a loop, and not under a condition that tests membership in the
   accumulated list — the interning helper, linear per insert. *)
let in_loop ctx e is_acc =
  let u = Ctx.unit ctx in
  match Loop_context.of_ctx ctx e with
  | { in_loop = true; conditions; _ } ->
      not
        (List.exists
           (Loop_context.exists (fun c ->
                match Pat.run membership u c Fun.id with
                | Some l -> is_acc l
                | None -> false))
           conditions)
  | { in_loop = false; _ } -> false

let fold_message =
  "(@) copies its left operand, making this fold quadratic; use List.concat, \
   List.concat_map, or :: with List.rev"

let loop_message =
  "(@) copies its left operand, so appending to the accumulator in a loop is \
   quadratic; cons and List.rev once, or use a Queue or Dynarray"

let rule =
  Rule.expr meta @@ fun ctx e ->
  let u = Ctx.unit ctx in
  let quadratic =
    match Pat.run left_fold_arg u e Fun.id with
    | Some f -> is_append_operator u f || lambda_accumulates ~acc_first:true u f
    | None -> (
        match Pat.run right_fold_arg u e Fun.id with
        | Some f -> lambda_accumulates ~acc_first:false u f
        | None -> false)
  in
  if quadratic then [ Finding.v ~loc:e.exp_loc fold_message ]
  else
    match
      match e.exp_desc with
      | Typedtree.Texp_apply _ | Typedtree.Texp_setfield _ -> self_append u e
      | _ -> None
    with
    | Some is_acc when in_loop ctx e is_acc ->
        [ Finding.v ~loc:e.exp_loc loop_message ]
    | Some _ | None -> []
