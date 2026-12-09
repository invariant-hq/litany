(*---------------------------------------------------------------------------
   Copyright (c) 2026 Invariant Systems. All rights reserved.
   SPDX-License-Identifier: ISC
  ---------------------------------------------------------------------------*)

open Litany

let meta =
  Rule.meta ~name:"suspicious-physical-equality" ~group:Rule.Correctness
    ~since:"1.0" ~fix:Rule.Never
    ~summary:"physical comparison with a value built in place"
    ~doc:
      {|`==` and `!=` compare identity, not contents. A tuple, record,
constructor application, closure, or `^` concatenation written as an
operand allocates a new block when it runs, and a new block is
physically equal to nothing else: `==` is false and `!=` true, whatever
the contents.

    (* bad *)  (r, m) != (r', m') && overlaps r m r' m'
    (* good *) (r, m) <> (r', m') && overlaps r m r' m'

Fires when `==` or `!=` resolves to its `Stdlib` declaration — or, from
OCaml 5.4, `Repr.phys_equal` to its `Stdlib.Repr` one — is applied to
two arguments and either operand is, as written, a `fun`/`function`, a
`Stdlib.(^)` application, or a tuple, record (`{ r with … }` included),
constructor application, or polymorphic variant with at least one
component that is not a constant (a record with a mutable field always
counts). Native code shares constants: an
immutable block whose components are all literals or constant
constructors (`(1, 2)`, `Some "a"`, `[1]`) is one static copy, and
`(1, 2) == (1, 2)` is `true` under `ocamlopt` and `false` under
`ocamlc` (probed on 5.5.2) — so such operands, literals, and constant
constructors deliberately do not fire, nor do constructors of an
`[@@unboxed]` type (no block), variables, labelled tuples, shadowed
operators, and partial applications. Array literals are a recorded
false negative (`[||]` is a shared atom, and the payload churns across
the supported compilers). Only optimisation can change the answer:
when inlining turns every component into a constant, `ocamlopt` may
share the block (probed with `-inline 1000`), which makes the result
depend on the optimisation level instead — still not a comparison of
contents. No fix: whether `=` or a real identity test was meant is the
author's call.

Was nursery (`suspicious`, any immutable boxed operand): 29 findings on
the five review corpora (2026-12), 28 of them deliberate sentinels,
caches, and fast paths.
Narrowed to the always-wrong shape it reports one, raven
`nx/test/io/test_npy.ml:399` (`(r, m) != (r', m')`, always true).

References: OCaml 5.5 stdlib, `repr.mli:23-28`: on mutable types
`phys_equal e1 e2` "is true if and only if physical modification of [e1]
also affects [e2]. On non-mutable types, the behavior of [phys_equal] is
implementation-dependent". Error Prone's `ReferenceEquality` and
`BoxedPrimitiveEquality` report the Java equivalent.|}
    ()

let identical = Pat.idents ("Stdlib.(==)" :: Stdlib_repr.phys_equal)
let distinct = Pat.ident "Stdlib.(!=)"
let comparison op = Pat.(apply op (__ ^:: __ ^:: nil))
let identical = comparison identical
let distinct = comparison distinct
let concat = Pat.(apply (ident "Stdlib.(^)") (drop ^:: drop ^:: nil))
let tuple = Pat.(etuple __)
let record = Pat.(erecord __)

(* [constant u e] is [true] iff [e] is a value native code may share with
   an equal one: a literal, a constant constructor, or an immutable block
   of such values, which [ocamlopt] emits once as a static constant. *)
let rec constant u (e : Typedtree.expression) =
  match e.exp_desc with
  | Typedtree.Texp_constant _ -> true
  | Typedtree.Texp_construct (_, _, args) -> List.for_all (constant u) args
  | Typedtree.Texp_variant (_, arg) -> Option.for_all (constant u) arg
  | _ -> (
      match Pat.run tuple u e Fun.id with
      | Some es -> List.for_all (constant u) es
      | None -> (
          match Pat.run record u e (fun fields ext -> (fields, ext)) with
          | Some (fields, None) ->
              List.for_all
                (fun f ->
                  (not (Pat.Lbl.is_mutable (Pat.Field.label f)))
                  && Option.for_all (constant u) (Pat.Field.definition f))
                fields
          | Some (_, Some _) | None -> false))

(* An [[@@unboxed]] constructor is its argument: no block. The tag is read
   by type-directed disambiguation, so neither the field nor the
   constructor names the description's module home (it moved from [Types]
   to [Data_types] at 5.4). *)
let unboxed_cstr e =
  match e with
  | Typedtree.Texp_construct (_, cd, _) -> (
      match cd.cstr_tag with Cstr_unboxed -> true | _ -> false)
  | _ -> false

(* [fresh u e] is [true] iff [e] allocates a block no other value can be
   physically equal to. *)
let fresh u (e : Typedtree.expression) =
  match e.exp_desc with
  | Typedtree.Texp_function _ -> true
  | Typedtree.Texp_record { representation = Types.Record_unboxed _; _ } ->
      false
  | Typedtree.Texp_construct (_, _, _ :: _) as d ->
      (not (unboxed_cstr d)) && not (constant u e)
  | Typedtree.Texp_variant (_, Some _) | Typedtree.Texp_record _ ->
      not (constant u e)
  | _ ->
      (Option.is_some (Pat.run tuple u e Fun.id) && not (constant u e))
      || Option.is_some (Pat.run concat u e ())

let message ~equal =
  Printf.sprintf
    "physical comparison with a value built in place is always %s; compare \
     with %s"
    (if equal then "false" else "true")
    (if equal then "=" else "<>")

let rule =
  Rule.expr meta @@ fun u e ->
  let pair l r = (l, r) in
  let operands =
    match Pat.run identical u e pair with
    | Some (l, r) -> Some (true, l, r)
    | None -> Option.map (fun (l, r) -> (false, l, r)) (Pat.run distinct u e pair)
  in
  match operands with
  | Some (equal, l, r) when fresh u l || fresh u r ->
      [ Finding.v ~loc:e.exp_loc (message ~equal) ]
  | Some _ | None -> []
