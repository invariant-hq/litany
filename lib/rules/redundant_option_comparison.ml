(*---------------------------------------------------------------------------
   Copyright (c) 2026 Invariant Systems. All rights reserved.
   SPDX-License-Identifier: ISC
  ---------------------------------------------------------------------------*)

open Litany

let meta =
  Rule.meta ~name:"redundant-option-comparison" ~group:Rule.Pedantic
    ~since:"1.0" ~fix:Rule.Sometimes
    ~summary:"comparison with None spells an Option predicate"
    ~doc:
      {|`o = None` and `o <> None` are `Option.is_none o` and
`Option.is_some o` spelled through the polymorphic comparison. The
named predicates state the intent and survive a payload type turning
uncomparable. That is a preference, not a defect: the comparison is a
constant-time tag test either way, and `x = None` is common, idiomatic
OCaml — hence Pedantic. Adopt it where a codebase wants the predicate
spelling; `!r = None` reads at least as well as `Option.is_none !r`.

    (* bad *)  if o = None then default else run o
    (* good *) if Option.is_none o then default else run o

Fires when `=` or `<>` resolves to its `Stdlib` declaration with
exactly one operand the predefined `None` constructor, in either
position. Comparisons against `Some e` are out of scope entirely —
payload equality may deep-traverse and raise, and is a meaningful
program. `None = None` (a two-constant expression), orderings,
`compare`, physical equality, user-defined `None` lookalikes, and
shadowed operators deliberately do not fire. The fix rewrites the whole
comparison to the predicate applied to the other operand — structural
comparison against the immediate `None` decides on the tag without
traversing the payload, so the rewrite is behavior-identical, even for
payloads whose comparison would raise — with `Option.is_none` and
`Option.is_some` spelled as they resolve to the standard library's at
the comparison (`Stdlib.Option.is_none` under a local or opened `Option`
module). Where the rewrite would delete a comment, the finding ships
without a fix.

The reporting unit is the boolean chain, not the comparison: when two
or more such comparisons are direct operands of one `Stdlib` `&&`/`||`
chain (`s.arch <> None && s.layers <> None && s.rope <> None`), the
chain is one finding — anchored at
the whole chain, its fix rewriting every comparison at once — not one
per operand. A chain carrying exactly
one such comparison reports it as the standalone form does; a
comparison below anything other than a chain connective (an argument, a
`not`) keeps its own finding, and a rebound connective is no chain at
all. In preprocessed units the collapse is off and every comparison
reports individually.

References: Clippy `partialeq_to_none`.|}
    ()

let eq = Pat.(apply (ident "Stdlib.(=)") (__ ^:: __ ^:: nil))
let ne = Pat.(apply (ident "Stdlib.(<>)") (__ ^:: __ ^:: nil))

(* The predefined [None] constructor expression by option identity
   ([Pat.enone]) — a
   same-spelling constructor of another type ([type t = None | Some of
   int]) has a different head type and stays clean. *)
let is_none u e = Pat.run Pat.enone u e () <> None

(* Exactly one [None] operand: [None = None] is a two-constant
   expression, a different smell (the redundant-boolean-comparison
   precedent), and zero leave nothing to rewrite. *)
let split u l r =
  match (is_none u l, is_none u r) with
  | true, false -> Some r
  | false, true -> Some l
  | true, true | false, false -> None

let is_none = ("Option.is_none", Fix.value "Stdlib.Option.is_none")
let is_some = ("Option.is_some", Fix.value "Stdlib.Option.is_some")

(* [comparison u e] is [Some (other, predicate)] when [e] is a
   None-comparison: the non-None operand, and the predicate the rewrite
   applies to it. *)
let comparison u e =
  match Pat.run eq u e (split u) with
  | Some (Some x) -> Some (x, is_none)
  | Some None | None -> (
      match Pat.run ne u e (split u) with
      | Some (Some x) -> Some (x, is_some)
      | Some None | None -> None)

(* A chain link: one [Stdlib.(&&)]/[Stdlib.(||)] application, exact
   arity. A rebound connective resolves elsewhere and is no chain,
   exactly as a rebound [=] is no comparison. *)
let link =
  Pat.(apply (idents [ "Stdlib.(&&)"; "Stdlib.(||)" ]) (__ ^:: __ ^:: nil))

let operands u e = Pat.run link u e (fun l r -> (l, r))

(* [members u e acc] prepends, in reverse source order, the
   None-comparison operands of the chain rooted at [e] — both connectives,
   both sides, nested links flattened. Any other operand is opaque: a
   comparison below it is not a member and keeps its own finding. *)
let rec members u e acc =
  match operands u e with
  | Some (l, r) -> members u r (members u l acc)
  | None -> (
      match comparison u e with
      | Some (x, predicate) -> ((e : Typedtree.expression), x, predicate) :: acc
      | None -> acc)

(* [link_operand ctx target] is [true] iff [target], the dispatched node,
   is a direct operand of a chain link — its parent ([Ctx.ancestors]) is
   one, decided by physical identity. A segment count would not do: the
   rule needs the parent itself. *)
let link_operand ctx (target : Typedtree.expression) =
  match Ctx.ancestors ctx with
  | Ctx.Node.Expression parent :: _ -> (
      match operands (Ctx.unit ctx) parent with
      | Some (l, r) -> l == target || r == target
      | None -> false)
  | _ -> false

(* [rewrite u m x predicate] is the replacement of the comparison [m]:
   the predicate, spelled by the engine at [m], applied to the operand. *)
let rewrite u (m : Typedtree.expression) x (_, predicate) =
  Unit.delimit u m (Fix.name predicate :: Fix.tok " " :: Unit.operand u x)

let single u (e : Typedtree.expression) x predicate =
  let fix =
    Fix.safe e.exp_loc (rewrite u e x predicate) ~title:("use " ^ fst predicate)
  in
  Finding.v ~fix ~loc:e.exp_loc
    ("comparison with None is longhand for " ^ fst predicate)

(* One finding for a chain of two or more members, anchored at the whole
   chain. The fix rewrites every member in one replacement of the chain,
   the bytes between members kept verbatim, so it ships only when every
   member proves — a partial rewrite would leave a mixed chain while
   claiming Safe. *)
let chain u (e : Typedtree.expression) ms =
  let src = Unit.source u in
  let cnum (p : Lexing.position) = p.Lexing.pos_cnum in
  let between start stop =
    if start < 0 || stop < start then None
    else Option.map Fix.src (Source.location src (Span.v ~start ~stop))
  in
  let rec pieces cursor acc = function
    | [] ->
        Option.map
          (fun gap -> List.concat (List.rev ([ gap ] :: acc)))
          (between cursor (cnum e.exp_loc.Location.loc_end))
    | ((m : Typedtree.expression), x, predicate) :: rest -> (
        match between cursor (cnum m.exp_loc.Location.loc_start) with
        | None -> None
        | Some gap ->
            pieces
              (cnum m.exp_loc.Location.loc_end)
              (rewrite u m x predicate :: [ gap ] :: acc)
              rest)
  in
  let fix =
    Option.map
      (fun ps -> Fix.safe e.exp_loc ps ~title:"use Option predicates")
      (pieces (cnum e.exp_loc.Location.loc_start) [] ms)
  in
  Finding.v ?fix ~loc:e.exp_loc
    (string_of_int (List.length ms)
    ^ " comparisons with None are longhand for Option predicates")

let rule =
  Rule.expr ~first:[ Pat.first eq; Pat.first ne; Pat.first link ] meta
  @@ fun ctx e ->
  let u = Ctx.unit ctx in
  match comparison u e with
  | Some (x, predicate) ->
      if (not (Unit.preprocessed u)) && link_operand ctx e then
        (* A chain member: the maximal link reports the chain. *)
        []
      else [ single u e x predicate ]
  | None -> (
      if Unit.preprocessed u then []
      else
        match operands u e with
        | None -> []
        | Some _ -> (
            match List.rev (members u e []) with
            | [] -> []
            | _ :: _ when link_operand ctx e ->
                (* An inner link: the maximal one reports. *)
                []
            | [ (m, x, predicate) ] -> [ single u m x predicate ]
            | ms -> [ chain u e ms ]))
