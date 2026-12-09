(*---------------------------------------------------------------------------
   Copyright (c) 2026 Invariant Systems. All rights reserved.
   SPDX-License-Identifier: ISC
  ---------------------------------------------------------------------------*)

open Litany

let meta =
  Rule.meta ~name:"manual-list-take" ~group:Rule.Perf
    ~stability:Rule.Stability.Nursery ~since:"1.0" ~fix:Rule.Sometimes
    ~summary:"List.filteri on the index alone re-implements List.take or drop"
    ~doc:
      {|`List.filteri (fun i _ -> i < n) l` keeps the first `n` elements of
`l`, which is what `List.take n l` does — except that `filteri` walks the
whole list and calls a closure per element, where `take` stops after `n`.
When the bound is computed inside the closure (`i < List.length l - 1`) it
is recomputed per element and the line is quadratic. One rule covers both
directions: a lower bound (`i >= n`) is `List.drop n l`.

    (* bad *)  List.filteri (fun i _ -> i < n) l
    (* good *) List.take n l

`List.take` and `List.drop` (since OCaml 5.3) return the values
`filteri` computes for every `n`, a negative one included.

Fires on `List.filteri` (resolved to `Stdlib.List.filteri`), applied to its
list or partially (`l |> List.filteri …`), whose function is a literal
two-parameter lambda that ignores the element (`_`, or a variable it never
uses) and whose body compares the index with one bound that does not
mention the index: `i < n` is `take n`, `i <= n` is `take (n + 1)`,
`i >= n` is `drop n`, `i > n` is `drop (n + 1)`, with the operands in
either order (`n > i` is `i < n`). Predicates that use the element,
`i <> k` (removing one element), compound bounds (`i >= a && i < b`, a
slice that needs two calls), a shadowed `filteri` or comparison operator,
and `ListLabels.filteri` deliberately do not fire.

The fix rewrites to `List.take n l` or `List.drop n l`. It writes
`List.take`/`List.drop` (and `+` for a non-literal bound in the `<=`/`>`
cells), so it ships only where those resolve to `Stdlib` at the call,
the bound and list slice cleanly, and no comment is deleted. It is safe when the bound is a literal, or an effect-free
expression (identifiers, immutable fields, `+`, `-`, `*`, `min`, `max`,
`List.length`, `String.length`, `Array.length`) — `filteri` evaluated the
bound once per element, `take` evaluates it once, before the list. It is
unsafe when the bound is any other expression, and in the `<=`/`>` cells
when the bound is not a literal (`n + 1` wraps at `max_int`). On OCaml 5.3
only, `List.take`/`List.drop` raise `Invalid_argument` on a negative count,
so there the fix is safe only when the count is a non-negative literal.

References: OCaml 5.5 stdlib, `list.mli:379-381`: "[take n l] returns the
prefix of [l] of length [n], or a copy of [l] if [n > length l]. This is
the empty list if [n] is negative."; `list.mli:390-391`: "[drop n l]
returns the suffix of [l] after [n] elements, or [[]] if [n > length l].
This is [l] if [n] is negative."; `list.mli:383-384`: "In version 5.3
only, this function raises [Invalid_argument] for negative [n]
values."|}
    ()

let filteri = Pat.(apply (ident "Stdlib.List.filteri") __)

(* The predicate: a literal lambda [fun i e -> a op b], capturing the index
   binder, the element pattern, and the body. *)
let lambda = Pat.(fun_body (param pvar ^:: param __ ^:: nil) __)
let compare = Pat.(apply __ (__ ^:: __ ^:: nil))

type cell = { take : bool; succ : bool }

(* The relation of [index op bound], operands in source order normalized so
   the index is on the left: [i < n] is [take n], [n > i] the same. *)
let cell u op ~index_left =
  let is name = Pat.run (Pat.ident name) u op () <> None in
  let lt, le, ge, gt =
    if index_left then ("Stdlib.(<)", "Stdlib.(<=)", "Stdlib.(>=)", "Stdlib.(>)")
    else ("Stdlib.(>)", "Stdlib.(>=)", "Stdlib.(<=)", "Stdlib.(<)")
  in
  if is lt then Some { take = true; succ = false }
  else if is le then Some { take = true; succ = true }
  else if is ge then Some { take = false; succ = false }
  else if is gt then Some { take = false; succ = true }
  else None

let is_index i (e : Typedtree.expression) =
  match e.exp_desc with
  | Typedtree.Texp_ident (Path.Pident x, _, _) -> Ident.same x i
  | _ -> false

(* The element parameter is ignored: [_], or a variable the body never
   reads. *)
let ignored (p : Typedtree.pattern) body =
  match p.pat_desc with
  | Typedtree.Tpat_any -> true
  | Typedtree.Tpat_var (x, _, _) -> not (Pat.occurs x body)
  | _ -> false

let pure_ops =
  Pat.idents
    [
      "Stdlib.(+)";
      "Stdlib.(-)";
      "Stdlib.(*)";
      "Stdlib.(~-)";
      "Stdlib.min";
      "Stdlib.max";
      "Stdlib.List.length";
      "Stdlib.String.length";
      "Stdlib.Array.length";
    ]

(* [pure u e]: [e] has no effect and cannot raise, so evaluating it once
   instead of once per element (or not at all, on an empty list) changes
   nothing. *)
let rec pure u (e : Typedtree.expression) =
  match e.exp_desc with
  | Typedtree.Texp_constant _ | Typedtree.Texp_ident _ -> true
  | Typedtree.Texp_field _ -> (
      match Pat.run Pat.(efield __) u e (fun lbl r -> (r, lbl)) with
      | Some (r, lbl) -> (not (Pat.Lbl.is_mutable lbl)) && pure u r
      | None -> false)
  | Typedtree.Texp_apply _ -> (
      match Pat.run Pat.(apply pure_ops __) u e Fun.id with
      | Some args -> List.for_all (pure u) args
      | None -> false)
  | _ -> false

(* On OCaml 5.3 [List.take]/[List.drop] raise on a negative count; litany
   reads only artifacts of the compiler it runs on, so the running version
   is the linted code's stdlib. *)
let raises_on_negative = String.starts_with ~prefix:"5.3." Sys.ocaml_version

let fix u (e : Typedtree.expression) { take; succ } bound list =
  let fn = if take then "List.take" else "List.drop" in
  let literal = Pat.run Pat.(eint __) u bound Fun.id in
  (* The count as written: a literal is computed ([n + 1] folded, a
     negative one parenthesized), anything else spliced. *)
  let count =
    match literal with
    | Some k when succ && k = max_int -> None
    | Some k ->
        let k = if succ then k + 1 else k in
        Some (if k < 0 then "(" ^ string_of_int k ^ ")" else string_of_int k)
    | None ->
        Option.map
          (fun s -> if succ then "(" ^ s ^ " + 1)" else s)
          (Unit.splice u bound)
  in
  let list_text =
    match list with
    | None -> Some ""
    | Some l -> Option.map (fun s -> " " ^ s) (Unit.splice u l)
  in
  match (count, list_text) with
  | Some count, Some list_text
    when Unit.resolves u ~at:e fn ("Stdlib." ^ fn)
         && (literal <> None || (not succ)
            || Unit.resolves u ~at:e "+" "Stdlib.(+)") ->
      let text = Unit.delimited u e (fn ^ " " ^ count ^ list_text) in
      let nonnegative_literal =
        match literal with
        | Some k -> (if succ then k + 1 else k) >= 0
        | None -> false
      in
      let safe =
        (literal <> None || (pure u bound && not succ))
        && ((not raises_on_negative) || nonnegative_literal)
      in
      if Unit.keeps_comments u e.exp_loc text then
        let title = "use " ^ fn in
        Some
          (if safe then Fix.safe_replace e.exp_loc text ~title
           else Fix.unsafe_replace e.exp_loc text ~title)
      else None
  | _ -> None

let rule =
  Rule.expr meta @@ fun u e ->
  match e.exp_desc with
  | Typedtree.Texp_apply _ -> (
      let shape =
        match Pat.run filteri u e Fun.id with
        | Some [ f ] -> Some (f, None)
        | Some [ f; l ] -> Some (f, Some l)
        | Some _ | None -> None
      in
      match shape with
      | None -> []
      | Some (f, list) -> (
          match Pat.run lambda u f (fun i p body -> (i, p, body)) with
          | Some (i, p, body) when ignored p body -> (
              let found =
                match Pat.run compare u body (fun op a b -> (op, a, b)) with
                | Some (op, a, b) when is_index i a && not (Pat.occurs i b) ->
                    Option.map (fun c -> (c, b)) (cell u op ~index_left:true)
                | Some (op, a, b) when is_index i b && not (Pat.occurs i a) ->
                    Option.map (fun c -> (c, a)) (cell u op ~index_left:false)
                | Some _ | None -> None
              in
              match found with
              | None -> []
              | Some (c, bound) ->
                  let fix = fix u e c bound list in
                  let msg =
                    if c.take then "List.filteri on the index is List.take"
                    else "List.filteri on the index is List.drop"
                  in
                  [ Finding.v ?fix ~loc:e.exp_loc msg ])
          | Some _ | None -> []))
  | _ -> []
