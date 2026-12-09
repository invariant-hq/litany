(*---------------------------------------------------------------------------
   Copyright (c) 2026 Invariant Systems. All rights reserved.
   SPDX-License-Identifier: ISC
  ---------------------------------------------------------------------------*)

open Litany

let meta =
  Rule.meta ~name:"suspicious-physical-equality" ~group:Rule.Suspicious
    ~stability:Rule.Stability.Nursery ~since:"1.0" ~fix:Rule.Never
    ~summary:"physical comparison of immutable boxed values"
    ~doc:
      {|`==` and `!=` compare identity, not contents. On immutable boxed
values — strings, floats, boxed integers, tuples — whether two equal
values share one allocation is up to the compiler and the program's
allocation history, so the answer can change with an unrelated edit or a
different optimisation level.

    (* bad *)  "a" ^ "b" == "ab"
    (* good *) "a" ^ "b" = "ab"

Fires only when the operator resolves to `Stdlib.(==)` or `Stdlib.(!=)`
— or, from OCaml 5.4, `Repr.phys_equal` to its `Stdlib.Repr` one — and
at least one operand's type is proved immutable and boxed: a tuple,
`string`, `float`, `int32`, `int64`, or `nativeint`. Mutable values
(`bytes`, arrays, `floatarray`, records with mutable fields) deliberately
do not fire — on them identity is defined: it holds "if and only if
physical modification of [e1] also affects [e2]" — and neither do
functions, where `==` is the only comparison that does not raise. The
identity fast path before a structural test, `a == b || equal a b` and
`a != b && not (equal a b)` (any two-argument test of the same
operands), does not fire. Operands whose immediacy is unknown — type
variables, abbreviations, user-defined types — deliberately do not fire,
and neither do shadowed operators or partial applications. Physical
identity can be intentional, so there is no automatic fix.

Nursery: two findings in 656 units of three projects (2026-12), both
deliberate identity tests on strings (a snapshot comparison, a cache
check); none actionable.

References: OCaml 5.5 stdlib, `repr.mli:23-28`: on mutable types
`phys_equal e1 e2` "is true if and only if physical modification of [e1]
also affects [e2]. On non-mutable types, the behavior of [phys_equal] is
implementation-dependent". Error Prone's `ReferenceEquality`,
`BoxedPrimitiveEquality` and `OptionalEquality` report the Java
equivalent.|}
    ()

let positive = Pat.idents ("Stdlib.(==)" :: Stdlib_repr.phys_equal)
let negative = Pat.ident "Stdlib.(!=)"

(* Each operator family keeps its own pattern: the fast path it guards
   differs ([||] for [==], [&&] with [not] for [!=]). *)
let identical = Pat.(apply positive (__ ^:: __ ^:: nil))
let distinct = Pat.(apply negative (__ ^:: __ ^:: nil))

(* Predefined immutable types with a proven boxed representation.
   Everything else — abbreviations included, which are deliberately not
   expanded — reads unknown and stays clean, deliberate conservatism.
   Mutable predefs ([bytes], [array], [floatarray]) are left out: identity
   is their defined semantics. *)
let boxed_paths =
  Predef.[ path_string; path_float; path_nativeint; path_int32; path_int64 ]

let immutable_boxed (e : Typedtree.expression) =
  match Types.get_desc e.exp_type with
  | Types.Ttuple _ -> true
  | Types.Tconstr (p, _, _) -> List.exists (Path.same p) boxed_paths
  | _ -> false

(* Two operands spell the same access: one identifier path, or the same
   field of the same access. Enough for the fast-path idiom, which repeats
   its operands verbatim. *)
let field = Pat.(efield __)

let rec same u (a : Typedtree.expression) (b : Typedtree.expression) =
  match (Pat.run Pat.var u a Fun.id, Pat.run Pat.var u b Fun.id) with
  | Some p, Some q -> Path.same p q
  | _ -> (
      let field e = Pat.run field u e (fun l s -> (l, s)) in
      match (field a, field b) with
      | Some (l, s), Some (m, t) ->
          String.equal (Pat.Lbl.name l) (Pat.Lbl.name m) && same u s t
      | _ -> false)

let or_ = Pat.(apply (ident "Stdlib.(||)") (__ ^:: __ ^:: nil))
let and_ = Pat.(apply (ident "Stdlib.(&&)") (__ ^:: __ ^:: nil))
let not_ = Pat.(apply (ident "Stdlib.not") (__ ^:: nil))
let test_of = Pat.(apply drop __)

(* [test u l r e] is [true] iff [e] applies any function whose last two
   arguments are [l] and [r], in either order — the structural test the
   fast path guards. *)
let test u l r e =
  match Pat.run test_of u e Fun.id with
  | Some args -> (
      match List.rev args with
      | y :: x :: _ ->
          (same u x l && same u y r) || (same u x r && same u y l)
      | _ -> false)
  | None -> false

(* [fast_path u target l r] is [true] iff [target] — a physical comparison
   of [l] and [r] — is the left operand of [target || test l r] (or, for
   [!=], of [target && not (test l r)]) somewhere in [u]: the parent the
   dispatch callback does not carry, recovered by a [Tast_iterator] walk
   pruned to expressions enclosing [target] and decided by physical
   identity (the redundant-option-comparison [link_operand] model). Run
   only at physical comparisons that would otherwise fire. *)
let fast_path u ~positive (target : Typedtree.expression) l r =
  let found = ref false in
  let encloses (outer : Location.t) =
    outer.loc_ghost
    || outer.loc_start.pos_cnum <= target.exp_loc.loc_start.pos_cnum
       && target.exp_loc.loc_end.pos_cnum <= outer.loc_end.pos_cnum
  in
  let guards (ex : Typedtree.expression) =
    if positive then
      match Pat.run or_ u ex (fun a b -> (a, b)) with
      | Some (a, b) -> a == target && test u l r b
      | None -> false
    else
      match Pat.run and_ u ex (fun a b -> (a, b)) with
      | Some (a, b) -> (
          a == target
          && match Pat.run not_ u b Fun.id with
             | Some b' -> test u l r b'
             | None -> false)
      | None -> false
  in
  let default = Tast_iterator.default_iterator in
  let iterator =
    {
      default with
      Tast_iterator.expr =
        (fun sub (ex : Typedtree.expression) ->
          if (not !found) && encloses ex.exp_loc then begin
            if guards ex then found := true;
            if not !found then default.expr sub ex
          end);
    }
  in
  iterator.structure iterator (Unit.implementation u);
  !found

let rule =
  Rule.expr meta @@ fun u e ->
  let pair l r = (l, r) in
  let operands =
    match Pat.run identical u e pair with
    | Some (l, r) -> Some (true, l, r)
    | None -> Option.map (fun (l, r) -> (false, l, r)) (Pat.run distinct u e pair)
  in
  match operands with
  | Some (positive, l, r)
    when (immutable_boxed l || immutable_boxed r)
         && not (fast_path u ~positive e l r) ->
      [
        Finding.v ~loc:e.exp_loc
          "physical comparison of an immutable boxed value: whether equal \
           values share an allocation is up to the compiler";
      ]
  | Some _ | None -> []
