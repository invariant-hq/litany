(*---------------------------------------------------------------------------
   Copyright (c) 2026 Invariant Systems. All rights reserved.
   SPDX-License-Identifier: ISC
  ---------------------------------------------------------------------------*)

open Litany

let name = "long-function"

let meta =
  Rule.meta ~name ~group:Rule.Style ~stability:Rule.Stability.Nursery
    ~since:"1.0" ~fix:Rule.Never
    ~summary:"function holding more lines of code than the configured limit"
    ~doc:
      {|A function too long to read in one sitting is too long to review in
one diff. This rule counts its lines of code and reports the functions
over a limit the workspace chooses.

    (rule long-function (limit <n>))

Fires once per item over the limit, at its name, with the count and
the limit. An item is a structure-level `let` binding, reached through
modules, functors, `include` and signature constraints; each member of
a `let rec … and …` is an item of its own, and everything inside an
item, local functions and `let module` included, counts toward it.
The count is the lines from the binding's first line to its last that
hold a character neither blank nor inside a comment, read from the
source you edit: a preprocessed unit is counted from its own source,
not from the compiler's input.

    (* bad, under (limit 3) *)
    let total xs =
      let positive = List.filter (fun x -> x > 0) xs in
      let squares = List.map (fun x -> x * x) positive in
      List.fold_left ( + ) 0 squares

    (* good *)
    let squares xs = List.map (fun x -> x * x) xs
    let total xs = List.fold_left ( + ) 0 (squares (List.filter (( < ) 0) xs))

Not measured: data, an item with no parameter and no `if`, `match`,
`try`, loop or function literal however long its table; and code a ppx
generated (ghost locations) — an inline test is no item, and a
generated `if`, `match`, `try` or loop inside an item makes it no less
data, though a function literal counts wherever it comes from. No fix
and no hint: where to split a function is a judgment.

There is no default limit, and the rule is inert until a
`(rule long-function (limit N))` form sets one; a form without `limit`
is a configuration error. Pick the limit from your own code: the
manual's "Size limits" (doc/manual/rules.md) gives the method. Over the
judged units of two snapshots of one 1,200-unit workspace, half the
measured items hold 5 lines of code or fewer, one in a hundred more
than 75 to 87, and the 1.2% to 1.5% of items over 70 hold 20% to 24%
of the code.

References: Clippy `too_many_lines`; the OCaml programming guidelines'
"one screenful".|}
    ~requires_options:true ()

(* [branches e] holds when [e] is or holds a function literal, or holds a
   non-ghost [if], [match], [try] or loop: an item without one is data. A
   function literal counts even where its location is ghost, as a local
   [let g y = …]'s is: data is what the user wrote. *)
let branches (e : Typedtree.expression) =
  let exception Found in
  let default = Tast_iterator.default_iterator in
  let expr sub (e : Typedtree.expression) =
    (match e.exp_desc with
    | Typedtree.Texp_function _ -> raise_notrace Found
    | (Texp_ifthenelse _ | Texp_match _ | Texp_try _ | Texp_while _ | Texp_for _)
      when not e.exp_loc.loc_ghost ->
        raise_notrace Found
    | _ -> ());
    default.expr sub e
  in
  let it = { default with Tast_iterator.expr } in
  match it.expr it e with () -> false | exception Found -> true

let check limit ctx (vb : Typedtree.value_binding) =
  match limit with
  | None -> []
  | Some limit ->
      if not (Item_size.measured ctx vb) then []
      else
        let lines =
          Source.code_lines
            (Unit.source (Ctx.unit ctx))
            ~first:vb.vb_loc.loc_start.pos_lnum ~last:vb.vb_loc.loc_end.pos_lnum
        in
        if lines <= limit || not (branches vb.vb_expr) then []
        else
          let n, loc = Item_size.name vb in
          [
            Finding.v ~loc
              (Printf.sprintf "%s holds %d %s of code, over the limit of %d" n
                 lines
                 (if lines = 1 then "line" else "lines")
                 limit);
          ]

let rule =
  Item_size.with_limit ~name (fun limit -> Rule.binding meta (check limit)) None
