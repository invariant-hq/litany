(*---------------------------------------------------------------------------
   Copyright (c) 2026 Invariant Systems. All rights reserved.
   SPDX-License-Identifier: ISC
  ---------------------------------------------------------------------------*)

open Litany

let meta =
  Rule.meta ~name:"suspicious-polymorphic-compare-on-opaque"
    ~group:Rule.Suspicious ~since:"1.0" ~fix:Rule.Never
    ~summary:
      "polymorphic comparison of a Set, Map, Hashtbl, Buffer, Dynarray, or Seq \
       value"
    ~doc:
      {|`Set.Make` and `Map.Make` build balanced trees whose shape depends on
insertion history, and `Hashtbl.t` is a mutable record of bucket arrays:
structural comparison sees those representations, not the values they
encode. Two equal sets can compare unequal, `<` orders trees
meaninglessly, and `=` on tables compares bucket layout — the functors
export `equal` and `compare` precisely because polymorphic comparison
cannot work. `Buffer.t` and `Dynarray.t` carry spare capacity past their
length, which structural equality reads too. A `Seq.t` is a closure:
`=` on one raises `Invalid_argument` even against itself.

    (* bad *)  if s1 = s2 then …
    (* good *) if IntSet.equal s1 s2 then …

Fires when `=`, `<>`, `<`, `>`, `<=`, `>=`, `compare`, `min`, or `max`
resolves to its `Stdlib` declaration — or `Repr.equal`,
`Repr.compare`, `Repr.min`, or `Repr.max` to its `Stdlib.Repr` one —
with an operand, or `List.mem`, `List.assoc`, `List.assoc_opt`, or
`List.mem_assoc` with its compared key, whose type proves an opaque
head: `Hashtbl.t`, `Buffer.t`, `Dynarray.t`, `Seq.t`, a `Set.Make` or
`Map.Make` instance (cross-unit, or bound in the linted unit itself by a
plain alias or functor application), or a `list`, `array`, `option`, or
tuple of one. An operand built only of literals, constructors, tuples
and arrays over scalar leaves (`[]`, `None`, `[||]`, `Some []`) does not
fire: the comparison stops where it ends, before the opaque value. The
proof never guesses: shadowed operators, the modules' own
`equal`/`compare`, abbreviation heads (`type cache = … Hashtbl.t`),
physical equality, and partial or labeled applications deliberately do
not fire. An instance behind an inline signature ascription (its `t` is
a fresh type) is a recorded false negative. Abstract types of other
modules that ship their own `equal` are
`suspicious-polymorphic-compare-on-abstract`'s, in the nursery. No fix:
the remedy is the module's own `equal`/`compare` (`Seq.equal`,
`Buffer.contents`, `Dynarray.equal`) or a key redesign the author must
choose.

References: OCaml 5.5 stdlib, `seq.mli:90`
(`type 'a t = unit -> 'a node`) and `repr.mli:38`: "Equality between
functional values raises [Invalid_argument]." Yaron Minsky, "The perils of polymorphic compare":
"The fact that it ignores the type system means it crosses all
abstraction boundaries."
(https://blog.janestreet.com/the-perils-of-polymorphic-compare/).
Error Prone `Incomparable` and `UndefinedEquals` report the Java
equivalent.|}
    ()

let opaque_message =
  "polymorphic comparison reads an opaque representation, not its contents"

let closure_message =
  "polymorphic comparison of a Seq.t compares closures and raises \
   Invalid_argument; use Seq.equal or Seq.compare"

let rule =
  Rule.expr ~first:Polymorphic_compare.first meta @@ fun ctx e ->
  let u = Ctx.unit ctx in
  match Polymorphic_compare.(find u e (stdlib_head u)) with
  | Some Polymorphic_compare.Opaque ->
      [ Finding.v ~loc:e.exp_loc opaque_message ]
  | Some Polymorphic_compare.Closure ->
      [ Finding.v ~loc:e.exp_loc closure_message ]
  | None -> []
