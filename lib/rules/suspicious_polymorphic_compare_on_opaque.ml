(*---------------------------------------------------------------------------
   Copyright (c) 2026 Invariant Systems. All rights reserved.
   SPDX-License-Identifier: ISC
  ---------------------------------------------------------------------------*)

open Litany

let meta =
  Rule.meta ~name:"suspicious-polymorphic-compare-on-opaque"
    ~group:Rule.Suspicious ~since:"1.0" ~fix:Rule.Never
    ~summary:"polymorphic comparison of a Set, Map, Hashtbl, Buffer, Dynarray, or Seq value"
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
resolves to its `Stdlib` declaration — or, from OCaml 5.4, `Repr.equal`,
`Repr.compare`, `Repr.min`, or `Repr.max` to its `Stdlib.Repr` one —
with an operand, or `List.mem`, `List.assoc`, `List.assoc_opt`, or
`List.mem_assoc` with its compared key, whose type proves an opaque
head: `Hashtbl.t`, `Buffer.t`, `Dynarray.t`, `Seq.t`, a `Set.Make` or
`Map.Make` instance (cross-unit, or bound in the linted unit itself by a
plain alias or functor application), or a `list`, `array`, or `option`
of one. The proof never guesses: shadowed operators, the modules' own
`equal`/`compare`, abbreviation heads (`type cache = … Hashtbl.t`),
physical equality, and partial or labeled applications deliberately do
not fire. An instance behind an inline signature ascription (its `t` is
a fresh type) and tuple components are recorded false negatives. No fix:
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

(* What an operand's type proves: an opaque representation, or a closure
   ([Seq.t]). Declared before the hoisted patterns, whose weak
   continuation types its first use fixes. *)
type proof = Opaque | Closure

let comparison =
  Pat.(
    apply
      (idents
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
        @ Stdlib_repr.max))
      (__ ^:: __ ^:: nil))

let membership =
  Pat.(
    apply
      (idents
         [
           "Stdlib.List.mem";
           "Stdlib.List.assoc";
           "Stdlib.List.assoc_opt";
           "Stdlib.List.mem_assoc";
         ])
      (__ ^:: drop ^:: nil))

(* The opaque heads, by declaration identity through the head unit's cmi:
   all instances of a functor application share the functor body's
   interface UIDs, so one canonical name covers every [Set.Make]/[Map.Make]
   instance — cross-unit ones, and those the linted unit binds by a plain
   alias or functor application (the matches_type local-alias hop). An
   inline-signature ascription mints fresh identities and stays clean. *)
let opaque_head =
  Pat.(
    typ "Stdlib.Hashtbl.t" ||| typ "Stdlib.Set.Make.t"
    ||| typ "Stdlib.Map.Make.t" ||| typ "Stdlib.Buffer.t"
    ||| typ "Stdlib.Dynarray.t")

(* A sequence is a closure under an abbreviation: comparing it raises
   rather than misreading, so it carries its own message. *)
let seq_head = Pat.typ "Stdlib.Seq.t"

(* Predefined containers the polymorphic primitives walk into. *)
let container_paths = Predef.[ path_list; path_array; path_option ]

(* The proof walks visible structure only: no abbreviation expansion, no
   variable guessing — unknown heads stay clean. Tuple components await a
   version-stable Ttuple seam (the invalid-hashtable-key precedent). *)
let rec proves_opaque u ty =
  match Pat.run opaque_head u ty () with
  | Some () -> Some Opaque
  | None -> (
      match Pat.run seq_head u ty () with
      | Some () -> Some Closure
      | None -> (
          match Types.get_desc ty with
          | Types.Tconstr (p, args, _)
            when List.exists (Path.same p) container_paths ->
              List.find_map (proves_opaque u) args
          | _ -> None))

let opaque_message =
  "polymorphic comparison reads an opaque representation, not its contents"

let closure_message =
  "polymorphic comparison of a Seq.t compares closures and raises \
   Invalid_argument; use Seq.equal or Seq.compare"

let rule =
  Rule.expr meta @@ fun u e ->
  let proves (operand : Typedtree.expression) =
    proves_opaque u operand.exp_type
  in
  let proof =
    match
      Pat.run comparison u e (fun l r ->
          match proves l with Some _ as p -> p | None -> proves r)
    with
    | Some p -> p
    | None -> Option.join (Pat.run membership u e proves)
  in
  match proof with
  | Some Opaque -> [ Finding.v ~loc:e.exp_loc opaque_message ]
  | Some Closure -> [ Finding.v ~loc:e.exp_loc closure_message ]
  | None -> []
