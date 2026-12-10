(*---------------------------------------------------------------------------
   Copyright (c) 2026 Invariant Systems. All rights reserved.
   SPDX-License-Identifier: ISC
  ---------------------------------------------------------------------------*)

open Litany

let meta =
  Rule.meta ~name:"unsafe-obj-repr" ~group:Rule.Restriction ~since:"1.0"
    ~fix:Rule.Never ~summary:"use of an Obj representation primitive"
    ~doc:
      {|`Obj.repr` and `Obj.obj` are `Obj.magic` split into two halves, and
`Obj.field`, `Obj.set_field`, `Obj.tag`, `Obj.size` and their peers read
and write the runtime representation of a value below the type system:
the checker accepts any use, and a mistake is memory corruption at run
time, not a compile error. `obj.mli` opens with the warning: "Operations
on internal representations of values. Not for the casual user."

    (* bad *)  let tag_of (v : t) = Obj.tag (Obj.repr v)
    (* good *) a match on the variant, or a documented unsafe module
               boundary reviewed on its own

Why restrict this? Like `Obj.magic`, every real use is a deliberate
kernel — a serializer, a hash-consing table, a generic printer — that was
justified where it was written, so "no `Obj`" is a house ban a workspace
adopts, not a universal improvement. And a ban that only names
`Obj.magic` misses most of what it means to inventory: the same cast is
spelled `Obj.repr`/`Obj.obj` more often than `Obj.magic`. So this rule
is `restriction`-tier policy beside `unsafe-obj-magic`: off even under
`--select all`, cherry-picked by exact name, with the reviewed boundary
carrying its `[@litany.allow]` justification.

Fires at every identifier expression whose resolved identity is one of
`Stdlib.Obj`'s `repr`, `obj`, `field`, `set_field`, `tag`, `size`,
`is_block`, `is_int`, `double_field`, `set_double_field`, `raw_field`,
`set_raw_field`, `new_block`, `dup`, `with_tag`, or `add_offset` —
direct calls, opened uses, and first-class references alike, at the
identifier itself. Two uses of `Obj.repr` read and cast nothing and
do not fire: an operand of `==` or `!=` (`Obj.repr a == Obj.repr b`, an
identity test across types) and the argument of `Obj.reachable_words`
(a size measurement); `Obj.repr` alone only upcasts to `Obj.t`, and the
danger is in reading that value back. `Obj.magic` (its own rule,
`unsafe-obj-magic`), `Obj.reachable_words`, the tag constants, the
`Obj.Extension_constructor` and `Obj.Ephemeron` submodules, shadowed
same-spelling definitions, and
unresolved identities deliberately do not fire. There is no automatic
fix.

References: OCaml 5.5 stdlib, `obj.mli:16-18`: "Operations on internal
representations of values. Not for the casual user."; `obj.mli:43-45`,
when using flambda: "[set_field] MUST NOT be called on immutable
blocks."|}
    ()

let members =
  [
    "repr";
    "obj";
    "field";
    "set_field";
    "tag";
    "size";
    "is_block";
    "is_int";
    "double_field";
    "set_double_field";
    "raw_field";
    "set_raw_field";
    "new_block";
    "dup";
    "with_tag";
    "add_offset";
  ]

(* One pattern per member, so the message names the member resolved —
   [Obj.tag] even when the author spelled it through an alias. *)
let table = List.map (fun n -> (Pat.ident ("Stdlib.Obj." ^ n), n)) members

(* The two inert uses of [Obj.repr]: an operand of [==]/[!=] (an identity
   test across types) and the argument of [Obj.reachable_words] (a size
   measurement). Both read no field and cast nothing back. *)
let identity =
  Pat.(apply (idents [ "Stdlib.(==)"; "Stdlib.(!=)" ]) (__ ^:: __ ^:: nil))

let measure = Pat.(apply (ident "Stdlib.Obj.reachable_words") (__ ^:: nil))

(* [inert_repr u target] is [true] iff the [Obj.repr] reference [target]
   is applied directly as one of those operands: a walk of the unit pruned
   to expressions enclosing [target], decided by physical identity. Runs
   only at [Obj.repr] references. *)
let inert_repr u (target : Typedtree.expression) =
  let applies (x : Typedtree.expression) =
    match x.exp_desc with
    | Typedtree.Texp_apply (f, _) -> f == target
    | _ -> false
  in
  let encloses (l : Location.t) =
    l.loc_ghost
    || l.loc_start.pos_cnum <= target.exp_loc.loc_start.pos_cnum
       && target.exp_loc.loc_end.pos_cnum <= l.loc_end.pos_cnum
  in
  let found = ref false in
  let default = Tast_iterator.default_iterator in
  let iterator =
    {
      default with
      Tast_iterator.expr =
        (fun sub x ->
          if (not !found) && encloses x.exp_loc then
            if
              Pat.run identity u x (fun a b -> applies a || applies b)
              = Some true
              || Pat.run measure u x applies = Some true
            then found := true
            else default.expr sub x);
    }
  in
  iterator.structure iterator (Unit.implementation u);
  !found

(* A path always ends in the declared value's name (a renaming [let] mints
   a new identity), so the last component is a sound, string-cheap
   prefilter before the identity test. *)
let rule =
  Rule.expr meta @@ fun ctx e ->
  let u = Ctx.unit ctx in
  match e.exp_desc with
  | Typedtree.Texp_ident (p, _, _) when List.mem (Path.last p) members -> (
      match List.find_opt (fun (p, _) -> Pat.run p u e () <> None) table with
      | Some (_, "repr") when inert_repr u e -> []
      | Some (_, n) ->
          [
            Finding.v ~loc:e.exp_loc
              ("Obj." ^ n
             ^ " works on the runtime representation, below the type system");
          ]
      | None -> [])
  | _ -> []
