(*---------------------------------------------------------------------------
   Copyright (c) 2026 Invariant Systems. All rights reserved.
   SPDX-License-Identifier: ISC
  ---------------------------------------------------------------------------*)

open Litany

let meta =
  Rule.meta ~name:"suspicious-polymorphic-compare-on-abstract"
    ~group:Rule.Suspicious ~stability:Rule.Stability.Nursery ~since:"1.0"
    ~fix:Rule.Never
    ~summary:
      "polymorphic comparison of another module's abstract type that has its \
       own equal or compare"
    ~doc:
      {|A module that keeps its type abstract and exports `equal` or
`compare` is saying how its values compare. Polymorphic comparison
ignores that and walks the hidden representation: memo fields, a NaN
cached in one of them, nodes shared across a graph, a back pointer. The
answer can be wrong, exponential, or never come. Four shipped bugs in
the raven code base had this shape: `=` on two option-wrapped graph nodes that
walked both nodes' whole child graphs, exponential under sharing (raven
`558148bff3`); `=` on shapes of symbolic dimensions that found a node
unequal to itself through a NaN memo field (raven `862452231c`); and
`compare` and `=` on buffers that followed a device and submission cycle
until `Out_of_memory` (raven `f06b4f828e`, `e9d4dd9cf0`).

    (* call : node -> Ops.t option, Ops.t abstract with Ops.equal *)
    (* bad *)  if call a = call b then …
    (* good *) if Option.equal Ops.equal (call a) (call b) then …

Fires when `=`, `<>`, `<`, `>`, `<=`, `>=`, `compare`, `min`, or `max`
resolves to its `Stdlib` declaration — or `Repr.equal`,
`Repr.compare`, `Repr.min`, or `Repr.max` to its `Stdlib.Repr` one —
with an operand, or `List.mem`, `List.assoc`, `List.assoc_opt`, or
`List.mem_assoc` with its compared key, whose type is, or holds in a
`list`, `array`, `option`, or tuple, a type that the interface the use
site sees (read from the defining unit's cmi) declares abstract — no
manifest, not `[@@immediate]` — beside a value `equal` returning `bool`
or `compare` returning `int`. A variant or record of the same module
with a field of that type counts too (`type sint = Int of int | Sym of
t`). The message names the function to use (`Ops.equal`).

Does not fire on: an operand built only of literals, constructors,
tuples and arrays over scalar leaves (`[]`, `None`, `[||]`, `Int n`),
where the comparison stops before any abstract value; types the linted
unit declares or seals itself, whose representation its author sees; a
field typed in another module (`Path.t`'s `Pident of Ident.t` would make
every path comparison an `Ident` finding); an `equal` that does not
return `bool` (an element-wise tensor `equal`); manifest and immediate
types; abbreviation heads; the stdlib containers, which are
`suspicious-polymorphic-compare-on-opaque`'s.

Nursery, because the types cannot say whether the representation is
plain data. When it is — an identifier, an arbitrary-precision integer
that documents polymorphic equality as correct — `=` is right and the
finding is noise. The advice can also be wrong: the compiler's
`Ident.equal` compares names only, while `=` on identifiers compares
their stamps too. No fix: the remedy is the module's own function, or
`List.equal`/`Option.equal` over it, and the author must check it means
the same.

References: OCaml 5.5 stdlib, `stdlib.mli:154`: "Comparison between
cyclic structures may not terminate." Yaron Minsky, "The perils of
polymorphic compare": "The fact that it ignores the type system means it
crosses all abstraction boundaries."
(https://blog.janestreet.com/the-perils-of-polymorphic-compare/).
OCaml 5.5 compiler-libs, `ident.mli:22`: "[equal] compares identifiers
by name".|}
    ()

(* The stdlib containers are the opaque rule's: one finding per
   comparison. *)
let head u ty =
  match Polymorphic_compare.stdlib_head u ty with
  | Some _ -> None
  | None -> Pat.run Pat.abstract_typ u ty (fun a f -> (a, f))

(* Dune's library mangling ([Lib__Ops], the [Lib__] alias module) is
   dropped from the spelling, which is the module's name in its library. *)
let spelled p =
  let component c =
    match String.rindex_opt c '_' with
    | Some i when i > 0 && c.[i - 1] = '_' ->
        String.sub c (i + 1) (String.length c - i - 1)
    | _ -> c
  in
  String.split_on_char '.' (Path.name p)
  |> List.map component
  |> List.filter (fun c -> c <> "")
  |> String.concat "."

let message a f =
  let a = spelled a in
  let m =
    match String.rindex_opt a '.' with Some i -> String.sub a 0 i | None -> a
  in
  Printf.sprintf
    "polymorphic comparison reads the representation of the abstract type \
     %s; use %s.%s"
    a m f

let rule =
  Rule.expr ~first:Polymorphic_compare.first meta @@ fun ctx e ->
  let u = Ctx.unit ctx in
  match Polymorphic_compare.find u e (head u) with
  | Some (a, f) -> [ Finding.v ~loc:e.exp_loc (message a f) ]
  | None -> []
